import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/log.dart';
import '../core/theme.dart';
import '../data/pdf_text_layer.dart';
import '../data/waraqa.dart';

/// سطر في صفحة معادة الرسم: مستطيله النسبي (٠..١) ونصه ومقاسه ولونه وخطه.
class RedrawLine {
  final Rect rect;
  final String text;
  final double size;
  final Color color;
  final String? family;
  final bool bold, italic;
  final bool rtl;
  const RedrawLine(this.rect, this.text,
      {required this.size, required this.color, this.family, this.bold = false, this.italic = false, required this.rtl});
}

/// طبقة صفحة معادة الرسم: من أين جاءت، وكم سطرًا، وهل هي كاملة.
class RedrawLayer {
  final List<RedrawLine> lines;

  /// file: خصائص الملف نفسه (خطه ولونه) — scan: من OCR.
  final String source;
  final String? note;
  const RedrawLayer(this.lines, {this.source = 'file', this.note});
  bool get empty => lines.isEmpty;
}

bool _rtl(String s) => s.codeUnits.any((u) => u >= 0x0590 && u <= 0x08FF);

/// طبقة إعادة الرسم لصفحة: للملفات الرقمية تُقرأ خصائص الملف نفسه من pdfium
/// (الخط والحجم واللون وموضع كل سطر)، وللمصوّرات تُقرأ السطور بمربّعاتها من
/// محرّك ورقة (`waraqa_page_lines`) فلا يبقى إلا أن تُرسم.
class RedrawSource {
  RedrawSource(this.path, {this.pageWidth, this.pageHeight});

  final String path;
  final double? pageWidth, pageHeight;
  PdfDocument? _doc;
  final _cache = <int, RedrawLayer>{};

  Future<PdfDocument?> _document() async {
    if (_doc != null) return _doc;
    try {
      _doc = await PdfDocument.openFile(path);
    } catch (e) {
      quietCatch(e);
      _doc = null;
    }
    return _doc;
  }

  Future<void> dispose() async {
    try {
      _doc?.dispose();
    } catch (e) {
      quietCatch(e);
    }
    _doc = null;
  }

  /// صورة الصفحة عند عرض معيّن، للوضع الباهت وللـOCR.
  Future<ui.Image?> renderImage(int page, {double width = 1100}) async {
    final doc = await _document();
    if (doc == null || page < 1 || page > doc.pages.length) return null;
    final p = doc.pages[page - 1];
    final h = p.height > 0 ? p.height * width / p.width : width * 1.414;
    final img = await p.render(fullWidth: width, fullHeight: h);
    if (img == null) return null;
    try {
      return await img.createImage();
    } finally {
      img.dispose();
    }
  }

  Future<RedrawLayer> layer(int page) async {
    final hit = _cache[page];
    if (hit != null) return hit;
    final fromFile = await _fromFile(page);
    if (!fromFile.empty) return _cache[page] = fromFile;
    final scanned = await _fromScan(page);
    return _cache[page] = scanned;
  }

  Future<RedrawLayer> _fromFile(int page) async {
    try {
      final lyr = await readPageTextLayer(path, page);
      if (lyr == null || lyr.lines.isEmpty) return const RedrawLayer(const [], note: 'لا طبقة نص في الملف');
      final out = <RedrawLine>[];
      for (final ln in lyr.lines) {
        if (ln.text.trim().isEmpty || ln.width <= 0 || ln.height <= 0) continue;
        final rect = Rect.fromLTRB(
          (ln.left / lyr.widthPt).clamp(0.0, 1.0),
          ((lyr.heightPt - ln.top) / lyr.heightPt).clamp(0.0, 1.0),
          (ln.right / lyr.widthPt).clamp(0.0, 1.0),
          ((lyr.heightPt - ln.bottom) / lyr.heightPt).clamp(0.0, 1.0),
        );
        if (rect.width <= 0 || rect.height <= 0) continue;
        out.add(RedrawLine(rect, ln.text,
            size: ln.height,
            color: pdfTextColor(ln.color, AsfarPalette.bg),
            family: ln.face.family,
            bold: ln.bold,
            italic: ln.italic,
            rtl: _rtl(ln.text)));
      }
      return RedrawLayer(out, source: 'file');
    } catch (e) {
      quietCatch(e);
      return const RedrawLayer(const [], note: 'تعذر قراءة طبقة الملف');
    }
  }

  Future<RedrawLayer> _fromScan(int page) async {
    try {
      final img = await renderImage(page);
      if (img == null) return const RedrawLayer(const [], source: 'scan', note: 'تعذر رسم الصفحة للقراءة');
      ByteData? bd;
      try {
        bd = await img.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        img.dispose();
      }
      if (bd == null) return const RedrawLayer(const [], source: 'scan', note: 'تعذر تجهيز الصفحة');
      final lines = await WaraqaEngine.pageLines(Uint8List.view(bd.buffer));
      final out = <RedrawLine>[];
      for (final w in lines) {
        final t = w.text.trim();
        if (t.isEmpty) continue;
        final rect = Rect.fromLTRB(
          (w.x0 / w.pageWidth).clamp(0.0, 1.0),
          (w.y0 / w.pageHeight).clamp(0.0, 1.0),
          (w.x1 / w.pageWidth).clamp(0.0, 1.0),
          (w.y1 / w.pageHeight).clamp(0.0, 1.0),
        );
        if (rect.width <= 0 || rect.height <= 0) continue;
        out.add(RedrawLine(rect, t,
            size: rect.height * 72 * 0.92, color: const Color(0xFF141414), family: 'AsfarMessiri', rtl: _rtl(t)));
      }
      return RedrawLayer(out, source: 'scan', note: out.isEmpty ? 'لم يتعرف المحرك على نص في الصفحة' : null);
    } catch (e) {
      quietCatch(e);
      return RedrawLayer(const [], source: 'scan', note: 'تعذرت قراءة الصفحة بالمحرك: ${e is WaraqaError ? e.message : 'خطأ غير معروف'}');
    }
  }
}

/// صفحة واحدة معادة الرسم: خلفية الصفحة، ثم السطور في مواضعها بخطها ولونها،
/// وتحتها الصورة باهتة إن طُلب. المربّعات والملاحظات تُرسم فوقها من الخارج
/// لأنها محفوظة بإحداثيات الصفحة نفسها.
class RedrawPage extends StatefulWidget {
  const RedrawPage({
    super.key,
    required this.source,
    required this.page,
    this.faint = false,
    this.overlay,
  });

  final RedrawSource source;
  final int page;
  final bool faint;
  final Widget Function(int page)? overlay;

  @override
  State<RedrawPage> createState() => _RedrawPageState();
}

class _RedrawPageState extends State<RedrawPage> {
  RedrawLayer? _layer;
  ui.Image? _image;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant RedrawPage old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page || old.faint != widget.faint) _load();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final l = await widget.source.layer(widget.page);
    if (!mounted) return;
    setState(() => _layer = l);
    if (widget.faint) {
      final img = await widget.source.renderImage(widget.page);
      if (!mounted) {
        img?.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = img;
      });
    } else if (_image != null) {
      setState(() {
        _image?.dispose();
        _image = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _layer;
    return AspectRatio(
      aspectRatio: _ratio,
      child: Container(
        decoration: BoxDecoration(
          color: AsfarPalette.card,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AsfarPalette.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          if (widget.faint && _image != null)
            Positioned.fill(child: Opacity(opacity: .28, child: RawImage(image: _image, fit: BoxFit.fill))),
          if (!widget.faint) const Positioned.fill(child: ColoredBox(color: Color(0xFFFBF8F1))),
          if (l == null)
            const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
          else if (l.empty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Text(l.note ?? 'لا نص في هذه الصفحة',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
              ),
            )
          else
            Positioned.fill(child: CustomPaint(painter: _LinesPainter(l.lines))),
          if (widget.overlay != null) Positioned.fill(child: widget.overlay!(widget.page)),
        ]),
      ),
    );
  }

  double get _ratio {
    final w = widget.source.pageWidth, h = widget.source.pageHeight;
    if (w != null && h != null && w > 0 && h > 0) return w / h;
    return 1 / 1.414;
  }
}

class _LinesPainter extends CustomPainter {
  _LinesPainter(this.lines);
  final List<RedrawLine> lines;

  @override
  void paint(Canvas canvas, Size size) {
    for (final ln in lines) {
      final r = Rect.fromLTRB(ln.rect.left * size.width, ln.rect.top * size.height, ln.rect.right * size.width, ln.rect.bottom * size.height);
      if (r.width < 1 || r.height < 1) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: ln.text,
          style: TextStyle(
            fontSize: math.max(1, r.height * .82),
            height: 1.02,
            color: ln.color,
            fontFamily: ln.family,
            fontWeight: ln.bold ? FontWeight.w700 : FontWeight.w400,
            fontStyle: ln.italic ? FontStyle.italic : FontStyle.normal,
          ),
        ),
        textDirection: ln.rtl ? TextDirection.rtl : TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: r.width * 1.06);
      tp.paint(canvas, Offset(ln.rtl ? r.right - tp.width.clamp(0, r.width * 1.06) : r.left, r.top + (r.height - tp.height) / 2));
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _LinesPainter old) => old.lines != lines;
}

/// الصفحات معادة الرسم، واحدة تحت الأخرى مع تكبير باللمس.
/// التكبير والتحريك هنا لا في مشاهد الصفحة، والعلامات تأتي من الخارج بنفس
/// إحداثيات الصفحة فلا تتأثر بالتكبير.
class RedrawPager extends StatefulWidget {
  const RedrawPager({
    super.key,
    required this.source,
    required this.pageCount,
    required this.initialPage,
    this.faint = false,
    this.onPageChanged,
    this.overlay,
  });

  final RedrawSource source;
  final int pageCount;
  final int initialPage;
  final bool faint;
  final void Function(int page)? onPageChanged;
  final Widget Function(int page)? overlay;

  @override
  State<RedrawPager> createState() => _RedrawPagerState();
}

class _RedrawPagerState extends State<RedrawPager> {
  late final PageController _ctrl = PageController(initialPage: math.max(0, widget.initialPage - 1));

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _ctrl,
      itemCount: widget.pageCount,
      onPageChanged: (i) => widget.onPageChanged?.call(i + 1),
      itemBuilder: (c, i) => InteractiveViewer(
        minScale: 1,
        maxScale: 6,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 96),
          child: Center(
            child: RedrawPage(
              source: widget.source,
              page: i + 1,
              faint: widget.faint,
              overlay: widget.overlay,
            ),
          ),
        ),
      ),
    );
  }
}

/// نص الصفحة كما يراه محرّك ورقة، سطرًا سطرًا — للاختبار والتشخيص.
Future<String> waraqaLinesDebug(Uint8List image) async {
  final lines = await WaraqaEngine.pageLines(image);
  return jsonEncode([for (final l in lines) {'t': l.text, 'c': l.conf}]);
}
