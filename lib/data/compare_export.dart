import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/hl_text.dart';
import '../core/theme.dart';
import '../core/log.dart';

/// One translation's text inside an exported verse card.
class ExportBlock {
  final String title, text;
  final bool rtl;

  /// تمييز الكلمات في التصدير: فهرس الكلمة إلى لون الخلفية الجاهز.
  final Map<int, Color>? hlBg;
  const ExportBlock(this.title, this.text, this.rtl, {this.hlBg});
}

/// One exported verse card: heading + one block per translation.
class ExportSection {
  final String heading;
  final List<ExportBlock> blocks;
  const ExportSection(this.heading, this.blocks);
}

class _Row {
  final List<TextPainter> a; // [title, body] per block (flattened pairs) or [heading]
  final List<double> h;
  final double height;
  final bool heading;

  /// مدى التمييز لكل فقرة في هذه الصف، بمفتاح موضعه في [a]. نفس المدى
  /// الذي ترسمه الشاشة، فيرسمه التصدير بـ[ paintHlBoxes ] نفسه.
  final Map<int, List<({int start, int end, Color color})>> marks;
  _Row(this.a, this.h, this.height, this.heading, {this.marks = const {}});
}

/// The page's compare export menu (PNG / PDF / research text, one-column or two-column
/// layout). Rendering is done with a canvas so it needs no extra package; the PDF embeds
/// the rendered pages as Flate-compressed images (Arabic shaping stays correct).
/// كاتب PNG بالتدفق: صفوف RGBA تُضغط تباعًا إلى مقاطع IDAT.
class _PngStream {
  final int w, h;
  final _bb = BytesBuilder(copy: false);
  late final Sink<List<int>> _z;
  static final _crcT = () {
    final t = List<int>.filled(256, 0);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      t[n] = c;
    }
    return t;
  }();
  _PngStream(this.w, this.h) {
    _bb.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
    final ih = ByteData(13)..setUint32(0, w)..setUint32(4, h);
    ih.setUint8(8, 8);
    ih.setUint8(9, 6);
    _chunk('IHDR', ih.buffer.asUint8List());
    _z = ZLibEncoder(level: 6).startChunkedConversion(_IdatSink((d) => _chunk('IDAT', d)));
  }
  void _chunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    _bb.add(len.buffer.asUint8List());
    final tb = type.codeUnits;
    _bb.add(tb);
    _bb.add(data);
    var c = 0xFFFFFFFF;
    for (final b in tb) {
      c = _crcT[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    for (final b in data) {
      c = _crcT[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    final crc = ByteData(4)..setUint32(0, c ^ 0xFFFFFFFF);
    _bb.add(crc.buffer.asUint8List());
  }

  void addRows(Uint8List rgba, int rows) {
    final stride = w * 4;
    final line = Uint8List(1 + stride);
    for (var r = 0; r < rows; r++) {
      line.setRange(1, 1 + stride, rgba, r * stride);
      _z.add(Uint8List.fromList(line));
    }
  }

  Uint8List finish() {
    _z.close();
    _chunk('IEND', const []);
    return _bb.takeBytes();
  }
}

class _IdatSink implements Sink<List<int>> {
  final void Function(List<int>) f;
  _IdatSink(this.f);
  @override
  void add(List<int> d) => f(List<int>.of(d));
  @override
  void close() {}
}

class CompareExport {
  /// معاينة مصغرة لآخر تصدير png (لنافذة النتيجة).
  static Uint8List? lastPreview;

  static const _w = 1200.0, _margin = 48.0, _gap = 18.0, _pad = 22.0;
  static const _pageH = 1697.0; // A4 ratio at 1200 px wide

  /// The page's asfar20.researchExport text shape.
  static String research(String reference, List<ExportSection> sections) {
    final b = StringBuffer('مقارنة نصوص\nالمرجع: $reference\n\n');
    for (final s in sections) {
      for (final k in s.blocks) {
        b.writeln('[${k.title}]');
        b.writeln(k.text);
        b.writeln();
      }
    }
    return b.toString().trimRight();
  }

  static TextPainter _tp(String t, double size, Color c, bool rtl, double w, {bool bold = false, double height = 1.7}) {
    final p = TextPainter(
      text: TextSpan(text: t, style: TextStyle(fontSize: size, height: height, color: c, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    );
    p.layout(minWidth: w, maxWidth: w);
    return p;
  }

  /// نص الفقرة في التصدير مع تمييز الكلمات؛ الكلمات المتجاورة بنفس اللون تندمج في مدى واحد.
  static (TextPainter, List<({int start, int end, Color color})>) _bodyPainter(ExportBlock blk, double w, AsfarScheme scheme) {
    if (blk.hlBg == null || blk.hlBg!.isEmpty) return (_tp(blk.text, 30, scheme.text, blk.rtl, w), const []);
    final style = TextStyle(fontSize: 30, height: 1.7, color: scheme.text);
    final ws = blk.text.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    final pieces = <String>[];
    final runs = <({int start, int end, Color color})>[];
    var at = 0;
    var k = 0;
    while (k < ws.length) {
      final c = blk.hlBg![k];
      final word = ws[k];
      if (c != null) {
        // الكلمات المتجاورة بنفس اللون مدى واحد، كما في mergeRuns على الشاشة.
        final start = at;
        var j = k + 1;
        while (j < ws.length && blk.hlBg![j] == c) {
          j++;
        }
        final text = ws.sublist(k, j).join(' ');
        runs.add((start: start, end: start + text.length, color: c));
        pieces.add(text);
        at += text.length;
        k = j;
      } else {
        pieces.add(word);
        at += word.length;
        k++;
      }
      if (k < ws.length) {
        pieces.add(' ');
        at += 1;
      }
    }
    final p = TextPainter(
      text: TextSpan(text: pieces.join(), style: style),
      textDirection: blk.rtl ? TextDirection.rtl : TextDirection.ltr,
    );
    p.layout(minWidth: w, maxWidth: w);
    return (p, runs);
  }

  static List<_Row> _rows(List<ExportSection> secs, bool twoCols, AsfarScheme scheme) {
    final rows = <_Row>[];
    final full = _w - _margin * 2;
    final colW = twoCols ? (full - _gap) / 2 : full;
    for (final s in secs) {
      final hp = _tp(s.heading, 34, scheme.accent, true, full, bold: true, height: 1.4);
      rows.add(_Row([hp], [hp.height], hp.height + 16, true));
      for (var i = 0; i < s.blocks.length; i += twoCols ? 2 : 1) {
        final ps = <TextPainter>[], hs = <double>[];
        final marks = <int, List<({int start, int end, Color color})>>{};
        var rowH = 0.0;
        for (var k = i; k < math.min(s.blocks.length, i + (twoCols ? 2 : 1)); k++) {
          final blk = s.blocks[k];
          final t = _tp(blk.title, 24, scheme.accent, blk.rtl, colW - _pad * 2, bold: true, height: 1.4);
          final body = _bodyPainter(blk, colW - _pad * 2, scheme);
          final bodyAt = ps.length + 1;
          ps..add(t)..add(body.$1);
          if (body.$2.isNotEmpty) marks[bodyAt] = body.$2;
          final h = _pad + t.height + 8 + body.$1.height + _pad;
          hs.add(h);
          rowH = math.max(rowH, h);
        }
        rows.add(_Row(ps, hs, rowH + _gap, false, marks: marks));
      }
    }
    return rows;
  }

  static List<List<_Row>> _paginate(List<_Row> rows, bool paged) {
    if (!paged) return [rows];
    final pages = <List<_Row>>[[]];
    var y = _margin;
    for (final r in rows) {
      if (y + r.height > _pageH - _margin && pages.last.isNotEmpty) {
        pages.add([]);
        y = _margin;
      }
      pages.last.add(r);
      y += r.height;
    }
    return pages;
  }

  static Future<ui.Image> _draw(List<_Row> rows, bool twoCols, double height, AsfarScheme scheme, {double scale = 1, int stripTopPx = 0, int? stripPx}) async {
    final rec = ui.PictureRecorder();
    final outH = stripPx ?? (height * scale).ceil();
    final c = Canvas(rec, Rect.fromLTWH(0, 0, _w * scale, outH.toDouble()));
    if (scale != 1) c.scale(scale);
    if (stripTopPx != 0) c.translate(0, -stripTopPx / scale);
    c.drawRect(Rect.fromLTWH(0, 0, _w, height), Paint()..color = scheme.card);
    final full = _w - _margin * 2;
    final colW = twoCols ? (full - _gap) / 2 : full;
    var y = _margin;
    for (final r in rows) {
      if (r.heading) {
        r.a[0].paint(c, Offset(_margin, y));
      } else {
        final n = r.a.length ~/ 2;
        for (var k = 0; k < n; k++) {
          // RTL: the first column sits on the right.
          final x = _margin + (twoCols ? (1 - k) * (colW + _gap) : 0);
          final rr = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, colW, r.height - _gap), const Radius.circular(22));
          c.drawRRect(rr, Paint()..color = scheme.inset);
          r.a[k * 2].paint(c, Offset(x + _pad, y + _pad));
          final bo = Offset(x + _pad, y + _pad + r.a[k * 2].height + 8);
          final mk = r.marks[k * 2 + 1];
          if (mk != null) paintHlBoxes(c, r.a[k * 2 + 1], mk, origin: bo);
          r.a[k * 2 + 1].paint(c, bo);
        }
      }
      y += r.height;
    }
    return rec.endRecording().toImage((_w * scale).round(), outH);
  }

  static Future<List<Uint8List>> png(List<ExportSection> secs, {required bool twoCols, AsfarScheme? scheme}) async {
    final sc = scheme ?? ThemeController.instance.scheme;
    final rows = _rows(secs, twoCols, sc);
    final total = rows.fold<double>(_margin * 2, (a, r) => a + r.height);
    // صورة واحدة طويلة بأعلى جودة (×٤ = عرض ٤٨٠٠ بكسل) دائمًا: تُرسم شرائح متتابعة وتُكتب في ملف PNG واحد بالتدفق،
    // فلا تُحمَّل الصورة كلها في الذاكرة مرة واحدة (شريحة واحدة + البيانات المضغوطة فقط).
    // الملف يُكتب PNG بلا ضغط مفقود، ويُنسخ للمعرض كما هو بلا تصغير.
    const scale = 4.0;
    final wPx = (_w * scale).round(), hPx = (total * scale).ceil();
    final out = <Uint8List>[];
    final png = _PngStream(wPx, hPx);
    const strip = 2400;
    for (var top = 0; top < hPx; top += strip) {
      final hh = math.min(strip, hPx - top);
      final img = await _draw(rows, twoCols, total, sc, scale: scale, stripTopPx: top, stripPx: hh);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      if (bd == null) throw 'png';
      png.addRows(bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes), hh);
      await Future<void>.delayed(Duration.zero);
    }
    out.add(png.finish());
    // معاينة النافذة: بعرض حتى ١٢٠٠ بكسل بدل ٦٠٠، فلا تظهر ضبابية عند عرضها
    // على شاشة عالية الكثافة (الصورة الكاملة أكبر من أن تُفكّ للعرض).
    try {
      final ps = math.min(1.0, 4000 / total);
      final pi = await _draw(rows, twoCols, total, sc, scale: ps);
      final pb = await pi.toByteData(format: ui.ImageByteFormat.png);
      pi.dispose();
      lastPreview = pb?.buffer.asUint8List();
    } catch (_) {
      lastPreview = null;
    }
    return out;
  }

  static Future<Uint8List> pdf(List<ExportSection> secs, {required bool twoCols, AsfarScheme? scheme}) async {
    final sc = scheme ?? ThemeController.instance.scheme;
    final pages = _paginate(_rows(secs, twoCols, sc), true);
    final imgs = <ui.Image>[];
    for (final p in pages) {
      imgs.add(await _draw(p, twoCols, _pageH, sc, scale: 1.6));
    }
    return pdfFromImages(imgs);
  }

  /// Generic writer: one A4 page per image (top-aligned, aspect kept). Used by compare export
  /// and by the Abd reply PDF (captures the styled bubble as-is).
  static Future<Uint8List> pdfFromImages(List<ui.Image> images) async {
    final objs = <List<int>>[]; // 1-based object bodies
    int add(List<int> b) {
      objs.add(b);
      return objs.length;
    }
    List<int> s(String t) => t.codeUnits;
    final imgIds = <int>[], contentIds = <int>[];
    // reserve 1 = catalog, 2 = pages
    objs.add([]);
    objs.add([]);
    for (final img in images) {
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      final rgba = bd!.buffer.asUint8List();
      final rgb = Uint8List(rgba.length ~/ 4 * 3);
      for (var i = 0, j = 0; i < rgba.length; i += 4) {
        rgb[j++] = rgba[i];
        rgb[j++] = rgba[i + 1];
        rgb[j++] = rgba[i + 2];
      }
      final z = ZLibCodec(level: 6).encode(rgb);
      imgIds.add(add([
        ...s('<< /Type /XObject /Subtype /Image /Width ${img.width} /Height ${img.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length ${z.length} >>\nstream\n'),
        ...z,
        ...s('\nendstream'),
      ]));
      final ph = 595 * img.height / img.width;
      final cs = 'q 595 0 0 ${ph.toStringAsFixed(2)} 0 ${(842 - ph).toStringAsFixed(2)} cm /Im0 Do Q';
      contentIds.add(add(s('<< /Length ${cs.length} >>\nstream\n$cs\nendstream')));
    }
    final pageIds = <int>[];
    for (var i = 0; i < images.length; i++) {
      pageIds.add(add(s('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /XObject << /Im0 ${imgIds[i]} 0 R >> >> /Contents ${contentIds[i]} 0 R >>')));
    }
    objs[0] = s('<< /Type /Catalog /Pages 2 0 R >>');
    objs[1] = s('<< /Type /Pages /Kids [${pageIds.map((e) => '$e 0 R').join(' ')}] /Count ${pageIds.length} >>');
    final out = BytesBuilder();
    out.add(s('%PDF-1.4\n'));
    final offs = <int>[];
    for (var i = 0; i < objs.length; i++) {
      offs.add(out.length);
      out.add(s('${i + 1} 0 obj\n'));
      out.add(objs[i]);
      out.add(s('\nendobj\n'));
    }
    final xref = out.length;
    out.add(s('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n'));
    for (final o in offs) {
      out.add(s('${o.toString().padLeft(10, '0')} 00000 n \n'));
    }
    out.add(s('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF'));
    return out.toBytes();
  }

  static Future<void> shareBytes(List<Uint8List> files, String baseName, String ext, String text) async {
    final dir = await getTemporaryDirectory();
    final xs = <XFile>[];
    for (var i = 0; i < files.length; i++) {
      final f = File('${dir.path}/asfar_tmp_$baseName${files.length > 1 ? '_${i + 1}' : ''}.$ext');
      await f.writeAsBytes(files[i]);
      xs.add(XFile(f.path));
    }
    await Share.shareXFiles(xs, text: text);
  }

  static const _media = MethodChannel('asfar/media');
  static String? lastSaveError;

  /// يحفظ الصور في المعرض (Pictures/Asfar) عبر MediaStore ويعيد عدد ما ثبت ظهوره فعلًا.
  static Future<int> saveToGallery(List<Uint8List> files, String baseName) async {
    var n = 0;
    lastSaveError = null;
    try {
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < files.length; i++) {
        final name = '${baseName}_$stamp${files.length > 1 ? '_${i + 1}' : ''}.png';
        final f = File('${dir.path}/$name');
        await f.writeAsBytes(files[i], flush: true);
        try {
          if (await _media.invokeMethod<bool>('saveImage', {'path': f.path, 'name': name}) == true) n++;
        } finally {
          try { await f.delete(); } catch (e) { quietCatch(e); }
        }
      }
    } on PlatformException catch (e) {
      lastSaveError = e.message;
    } catch (e) {
      lastSaveError = '$e';
    }
    return n;
  }
}
