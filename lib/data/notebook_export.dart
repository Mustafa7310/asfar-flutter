import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../screens/notebook_pages.dart';
import 'notebook_doc.dart';

/// تصدير البحث كما في الموقع: PDF بصفحات A4، وMarkdown، وJSON يحمل الصفحات كاملة.
/// ملف PDF يُكتب تدريجيًا صفحةً صفحة (لا يُجمع كل شيء في الذاكرة).
class NotebookExport {
  NotebookExport._();

  static String fileName(String title, String ext) {
    final t = title.trim().isEmpty ? 'بحث' : title.trim();
    return '${t.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-')}.$ext';
  }

  /// PDF بمقاس A4: كل صفحة تُرسم على لوحة بخط المستند ثم تُضمّن كصورة عالية الدقة.
  static Future<File> pdf({
    required NbDoc doc,
    required String title,
    required String author,
    required String authorPlace,
    required bool numbers,
    required double base,
    double scale = 2,
  }) async {
    final theme = NbPageTheme(
      bg: const Color(0xFFFFFFFF),
      text: const Color(0xFF242424),
      muted: const Color(0xFF777777),
      rule: const Color(0xFFE2E2E2),
      bodyFont: 'AsfarMessiri',
      base: base,
      print: true,
    );
    final layout = NbLayout.build(
      blocks: doc.blocks,
      t: theme,
      numbers: numbers,
      title: title,
      author: author,
      authorPlace: authorPlace,
    );
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${fileName(title, 'pdf')}');
    final sink = f.openWrite();
    final pdf = _PdfStream(sink);
    try {
      for (final page in layout.pages) {
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        canvas.scale(scale);
        NbPagePainter(page: page, theme: theme).paint(canvas, const Size(NbPageTheme.pageW, NbPageTheme.pageH));
        final pic = rec.endRecording();
        final img = await pic.toImage((NbPageTheme.pageW * scale).round(), (NbPageTheme.pageH * scale).round());
        pic.dispose();
        await pdf.addPage(img);
        img.dispose();
        await Future<void>.delayed(Duration.zero);
      }
      pdf.finish();
    } finally {
      await sink.flush();
      await sink.close();
      layout.dispose();
    }
    return f;
  }

  static Future<File> markdown({required NbDoc doc, required String title, required String author}) async {
    final b = StringBuffer('# ${title.trim()}\n\n');
    if (author.trim().isNotEmpty) b.write('الكاتب: ${author.trim()}\n\n');
    b.write(doc.toMarkdown());
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${fileName(title, 'md')}');
    await f.writeAsString(b.toString(), flush: true);
    return f;
  }

  /// JSON بالمخطط الذي يقرأه الموقع (asfar-note نسخة ١) لاسترداد البحث هناك.
  static Future<File> json({required Map<String, dynamic> note, required NbDoc doc}) async {
    final out = <String, dynamic>{};
    for (final e in note.entries) {
      if (e.key == 'owner') continue;
      out[e.key] = e.value;
    }
    out['schema'] = 'asfar-note';
    out['version'] = 1;
    out['pages'] = doc.toPagesHtml();
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${fileName('${note['title'] ?? ''}', 'json')}');
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(out), flush: true);
    return f;
  }

  static Future<void> share(File f, {String? text}) async {
    await Share.shareXFiles([XFile(f.path, name: f.uri.pathSegments.last)], text: text);
  }
}

/// كاتب PDF متدفّق: كل صفحة تُكتب وتُترك، فلا تُحفظ كل الصور في الذاكرة.
class _PdfStream {
  final IOSink _sink;
  final Map<int, int> _offsets = {};
  final List<int> _pageIds = [];
  int _pos = 0;
  int _next = 3; // 1 = Catalog، 2 = Pages

  _PdfStream(this._sink) {
    _write('%PDF-1.4\n');
  }

  void _write(String s) {
    final bytes = ascii.encode(s);
    _sink.add(bytes);
    _pos += bytes.length;
  }

  void _raw(List<int> bytes) {
    _sink.add(bytes);
    _pos += bytes.length;
  }

  void _begin(int id) {
    _offsets[id] = _pos;
    _write('$id 0 obj\n');
  }

  Future<void> addPage(ui.Image img) async {
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) throw StateError('page image');
    final rgba = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
    final rgb = Uint8List(rgba.length ~/ 4 * 3);
    for (var i = 0, j = 0; i < rgba.length; i += 4) {
      rgb[j++] = rgba[i];
      rgb[j++] = rgba[i + 1];
      rgb[j++] = rgba[i + 2];
    }
    final z = ZLibCodec(level: 6).encode(rgb);
    final imgId = _next++, contentId = _next++, pageId = _next++;
    _begin(imgId);
    _write('<< /Type /XObject /Subtype /Image /Width ${img.width} /Height ${img.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length ${z.length} >>\nstream\n');
    _raw(z);
    _write('\nendstream\nendobj\n');
    const cs = 'q 595 0 0 842 0 0 cm /Im0 Do Q';
    _begin(contentId);
    _write('<< /Length ${cs.length} >>\nstream\n$cs\nendstream\nendobj\n');
    _begin(pageId);
    _write('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /XObject << /Im0 $imgId 0 R >> >> /Contents $contentId 0 R >>\nendobj\n');
    _pageIds.add(pageId);
  }

  void finish() {
    _begin(1);
    _write('<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
    _begin(2);
    _write('<< /Type /Pages /Kids [${_pageIds.map((e) => '$e 0 R').join(' ')}] /Count ${_pageIds.length} >>\nendobj\n');
    final total = _next;
    final xref = _pos;
    final b = StringBuffer('xref\n0 $total\n0000000000 65535 f \n');
    for (var id = 1; id < total; id++) {
      b.write('${(_offsets[id] ?? 0).toString().padLeft(10, '0')} 00000 n \n');
    }
    b.write('trailer\n<< /Size $total /Root 1 0 R >>\nstartxref\n$xref\n%%EOF');
    _write(b.toString());
  }
}
