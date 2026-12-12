import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import '../core/theme.dart';
import '../data/compare_export.dart';
import '../data/pdf_text_layer.dart';
import 'home.dart' show svgIcon;
import '../core/log.dart';

/// علامات صفحة PDF: خطوط قلم وتظليل كلمات، بإحداثيات نسبية (٠..١) فتتبع تكبير الصفحة.
class _Stroke {
  final int color;
  final double w; // نسبة من عرض الصفحة
  final List<Offset> pts;
  _Stroke(this.color, this.w, this.pts);
  Map<String, dynamic> toJson() => {'c': color, 'w': w, 'p': [for (final p in pts) [p.dx, p.dy]]};
  static _Stroke fromJson(Map j) => _Stroke(j['c'] as int, (j['w'] as num).toDouble(), [for (final p in j['p'] as List) Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())]);
}

class _Hl {
  final int color;
  final List<Rect> rects; // نسبية
  _Hl(this.color, this.rects);
  Map<String, dynamic> toJson() => {'c': color, 'r': [for (final r in rects) [r.left, r.top, r.right, r.bottom]]};
  static _Hl fromJson(Map j) => _Hl(j['c'] as int, [for (final r in j['r'] as List) Rect.fromLTRB((r[0] as num).toDouble(), (r[1] as num).toDouble(), (r[2] as num).toDouble(), (r[3] as num).toDouble())]);
}

/// سطر أعيد بناؤه من طبقة نص الملف: مستطيله النسبي (٠..١) ونصه واتجاهه.
class _TextLine {
  final Rect rect;
  final String text;
  final bool rtl;
  const _TextLine(this.rect, this.text, this.rtl);
}

class _PageMarks {
  final strokes = <_Stroke>[];
  final hls = <_Hl>[];
}

/// رسم التظليل وحده. [blend] = multiply فوق صفحة مرسومة يجعل التظليل تحت
/// حبر النص: الضرب بلون فاتح يفتّح الورق الأبيض ويترك الحروف الداكنة كما هي،
/// فلا تُعتَّم الحروف ولا تُغطّى. وفي وضع النص يُرسم بلا معامل فوق خلفية الصفحة
/// وتحت النصوص.
void _paintHighlights(Canvas c, Size s, Iterable<_Hl> hls, {BlendMode blend = BlendMode.srcOver}) {
  /// كل المستطيلات التي لها نفس الشفافية تُرسم داخل طبقة واحدة، والطبقة تُركَّب
  /// بمعامل الشفافية مرة واحدة، فتكرار التمييز أو تراكب تظليلين لا يغمّق اللون.
  final groups = <int, List<(int, Rect)>>{};
  for (final h in hls) {
    final a = (h.color >> 24) & 0xFF;
    for (final r in h.rects) {
      groups.putIfAbsent(a, () => []).add((h.color, r));
    }
  }
  for (final g in groups.entries) {
    if (g.value.isEmpty) continue;
    final rects = [
      for (final e in g.value) Rect.fromLTRB(e.$2.left * s.width, e.$2.top * s.height, e.$2.right * s.width, e.$2.bottom * s.height)
    ];
    var bounds = rects.first;
    for (final r in rects) {
      bounds = bounds.expandToInclude(r);
    }
    c.saveLayer(bounds.inflate(2), Paint()
      ..color = Color.fromARGB(g.key, 0, 0, 0)
      ..blendMode = blend);
    for (var i = 0; i < rects.length; i++) {
      c.drawRRect(RRect.fromRectAndRadius(rects[i], Radius.circular(s.width * .004 + 1.5)), Paint()..color = Color(g.value[i].$1 | 0xFF000000));
    }
    c.restore();
  }
}

void _paintMarks(Canvas c, Size s, _PageMarks m, {_Stroke? live, _Hl? liveHl}) {
  _paintHighlights(c, s, [...m.hls, if (liveHl != null) liveHl], blend: BlendMode.multiply);

  void st(_Stroke k) {
    if (k.pts.isEmpty) return;
    final p = Paint()
      ..color = Color(k.color)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = k.w * s.width;
    Offset o(Offset q) => Offset(q.dx * s.width, q.dy * s.height);
    if (k.pts.length == 1) {
      c.drawCircle(o(k.pts.first), k.w * s.width / 2, p..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(o(k.pts.first).dx, o(k.pts.first).dy);
    for (var i = 1; i < k.pts.length - 1; i++) {
      final a = o(k.pts[i]), b = o(k.pts[i + 1]);
      path.quadraticBezierTo(a.dx, a.dy, (a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    }
    path.lineTo(o(k.pts.last).dx, o(k.pts.last).dy);
    c.drawPath(path, p);
  }

  for (final k in m.strokes) {
    st(k);
  }
  if (live != null) st(live);
}

/// طبقة التظليل في وضع النص: تُرسم قبل النصوص فتكون تحتها.
class _HlLayer extends StatelessWidget {
  final List<_Hl> hls;
  const _HlLayer(this.hls);
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _HlPainter(hls));
}

class _HlPainter extends CustomPainter {
  final List<_Hl> hls;
  _HlPainter(this.hls);
  @override
  void paint(Canvas c, Size s) => _paintHighlights(c, s, hls);
  @override
  bool shouldRepaint(_HlPainter o) => true;
}

class _MarksPainter extends CustomPainter {
  final _PageMarks m;
  final _Stroke? live;
  final _Hl? liveHl;
  final int rev;
  _MarksPainter(this.m, this.live, this.liveHl, this.rev);
  @override
  void paint(Canvas c, Size s) => _paintMarks(c, s, m, live: live, liveHl: liveHl);
  @override
  bool shouldRepaint(_MarksPainter o) => true;
}

/// قارئ PDF مع شريط القلم والتظليل والتراجع، وحفظ الصفحة أو إرسالها للعبد العبراني.
class PdfMarkViewer extends StatefulWidget {
  final String path, bookId;
  final int initialPage;
  final void Function(int page) onPage;
  final Future<void> Function(Uint8List png, int page)? onSendPage;
  const PdfMarkViewer({super.key, required this.path, required this.bookId, required this.initialPage, required this.onPage, this.onSendPage});
  @override
  State<PdfMarkViewer> createState() => _PdfMarkViewerState();
}

class _PdfMarkViewerState extends State<PdfMarkViewer> {
  static const colors = [0xFF111111, 0xFFE53935, 0xFFFB8C00, 0xFF43A047, 0xFF1E88E5, 0xFF8E24AA, 0xFFFDD835];
  final ctrl = PdfViewerController();
  final marks = <int, _PageMarks>{};
  final undo = <VoidCallback>[]; // كل خطوة تحمل طريقة التراجع عنها
  final texts = <int, PdfPageText?>{};
  bool open = false, panel = false, pageBar = false, busy = false;
  String tool = ''; // '', pen, hl
  int penColor = colors[0], hlColor = colors[6];
  double penW = 3.5, hlAlpha = .45;
  int rev = 0, curPage = 1;
  Timer? _barT;
  int get _hlArgb => Color(hlColor).withValues(alpha: hlAlpha).toARGB32();
  _Stroke? live;
  _Hl? liveHl;
  int livePage = 0;
  Set<int> liveWords = {};

  // وضع النص: طبقة النص الموجودة أصلًا في ملف PDF بدل صورة الصفحة (بلا حجم زيادة ولا تنزيل).
  bool textMode = false, textBusy = false;
  int textPage = 1, textTotal = 0;
  String textBody = '', textNote = '';
  PdfPageText? textStructured;
  PdfPage? textPageObj;
  /// خصائص الصفحة الحقيقية من الملف (لون وحجم وخط كل سطر). null يعني استعمال الطريق الاحتياطي.
  PdfPageTextLayer? richLayer;

  File? _file;
  @override
  void initState() {
    super.initState();
    curPage = widget.initialPage;
    _loadMarks();
  }

  @override
  void dispose() {
    _barT?.cancel();
    _saveMarks();
    super.dispose();
  }

  Future<File> _mf() async {
    if (_file != null) return _file!;
    final d = await getApplicationDocumentsDirectory();
    return _file = File('${d.path}/asfar_pdfmarks_${widget.bookId}.json');
  }

  Future<void> _loadMarks() async {
    try {
      final f = await _mf();
      if (!f.existsSync()) return;
      final j = jsonDecode(await f.readAsString()) as Map;
      j.forEach((k, v) {
        final m = _PageMarks();
        for (final s in (v['s'] as List)) {
          m.strokes.add(_Stroke.fromJson(s as Map));
        }
        for (final h in (v['h'] as List)) {
          m.hls.add(_Hl.fromJson(h as Map));
        }
        marks[(int.tryParse(k) ?? 0)] = m;
      });
      if (mounted) setState(() => rev++);
    } catch (e) { quietCatch(e); }
  }

  Future<void> _saveMarks() async {
    try {
      final j = {for (final e in marks.entries) if (e.value.strokes.isNotEmpty || e.value.hls.isNotEmpty) '${e.key}': {'s': [for (final s in e.value.strokes) s.toJson()], 'h': [for (final h in e.value.hls) h.toJson()]}};
      await (await _mf()).writeAsString(jsonEncode(j));
    } catch (e) { quietCatch(e); }
  }

  _PageMarks _m(int p) => marks.putIfAbsent(p, () => _PageMarks());

  Future<PdfPageText?> _text(PdfPage page) async {
    if (texts.containsKey(page.pageNumber)) return texts[page.pageNumber];
    PdfPageText? t;
    try {
      t = await page.loadStructuredText();
    } catch (e) { quietCatch(e); }
    texts[page.pageNumber] = t;
    return t;
  }

  /// الكلمة تحت النقطة (إحداثيات نسبية) -> فهرس بداية ونهاية في النص.
  (int, int, Rect)? _wordAt(PdfPageText t, PdfPage page, Offset n) {
    final x = n.dx * page.width, y = (1 - n.dy) * page.height;
    final s = t.fullText;
    var i = 0;
    while (i < s.length) {
      while (i < s.length && s[i].trim().isEmpty) {
        i++;
      }
      final a = i;
      while (i < s.length && s[i].trim().isNotEmpty) {
        i++;
      }
      if (i > a) {
        double l = 1e9, b = 1e9, r = -1e9, tp = -1e9;
        for (var k = a; k < i && k < t.charRects.length; k++) {
          final q = t.charRects[k];
          if (q.isEmpty) continue;
          l = l < q.left ? l : q.left; r = r > q.right ? r : q.right;
          b = b < q.bottom ? b : q.bottom; tp = tp > q.top ? tp : q.top;
        }
        if (r > l && x >= l - 2 && x <= r + 2 && y >= b - 2 && y <= tp + 2) {
          return (a, i, Rect.fromLTRB(l / page.width, 1 - tp / page.height, r / page.width, 1 - b / page.height));
        }
      }
    }
    return null;
  }

  void _addWord(PdfPageText t, PdfPage page, Offset n) {
    final w = _wordAt(t, page, n);
    if (w == null || liveWords.contains(w.$1)) return;
    liveWords.add(w.$1);
    final h = liveHl ??= _Hl(_hlArgb, []);
    h.rects.add(w.$3);
  }

  void _penStart(int page, Offset n) {
    livePage = page;
    live = _Stroke(penColor, penW / 700, [n]);
    setState(() => rev++);
  }

  void _end() {
    if (live != null && live!.pts.isNotEmpty) {
      final pm = _m(livePage), sk = live!;
      pm.strokes.add(sk);
      undo.add(() => pm.strokes.remove(sk));
    }
    if (liveHl != null && liveHl!.rects.isNotEmpty) {
      // دمج كلمات السطر الواحد المتجاورة في مستطيل واحد.
      final rs = [...liveHl!.rects]..sort((a, b) => a.top.compareTo(b.top) != 0 ? ((a.top - b.top).abs() < .004 ? a.left.compareTo(b.left) : a.top.compareTo(b.top)) : a.left.compareTo(b.left));
      final merged = <Rect>[];
      for (final r in rs) {
        if (merged.isNotEmpty && (merged.last.center.dy - r.center.dy).abs() < r.height * .5 && r.left - merged.last.right < r.height * 1.2 && merged.last.left - r.right < r.height * 1.2) {
          merged.last = merged.last.expandToInclude(r);
        } else {
          merged.add(r);
        }
      }
      final pm = _m(livePage), hh = _Hl(liveHl!.color, merged);
      pm.hls.add(hh);
      undo.add(() => pm.hls.remove(hh));
    }
    live = null; liveHl = null; liveWords = {};
    _saveMarks();
    setState(() => rev++);
  }

  void _undo() {
    if (undo.isEmpty) return;
    undo.removeLast()();
    _saveMarks();
    setState(() => rev++);
  }

  /// الممحاة: تحذف خطوط القلم القريبة من اللمسة والتظليلات التي تحتويها (إحداثيات بكسل الصفحة المعروضة).
  void _erase(int pn, Offset px, Size sz) {
    final m = marks[pn];
    if (m == null) return;
    final rad = 14.0;
    final ks = <_Stroke>[], hs = <_Hl>[];
    for (final k in m.strokes) {
      final lim = rad + k.w * sz.width / 2;
      if (k.pts.any((q) => (Offset(q.dx * sz.width, q.dy * sz.height) - px).distance <= lim)) ks.add(k);
    }
    for (final h in m.hls) {
      if (h.rects.any((q) => Rect.fromLTRB(q.left * sz.width, q.top * sz.height, q.right * sz.width, q.bottom * sz.height).inflate(4).contains(px))) hs.add(h);
    }
    if (ks.isEmpty && hs.isEmpty) return;
    final si = [for (final k in ks) m.strokes.indexOf(k)], hi = [for (final h in hs) m.hls.indexOf(h)];
    m.strokes.removeWhere(ks.contains);
    m.hls.removeWhere(hs.contains);
    undo.add(() {
      for (var i = 0; i < ks.length; i++) {
        m.strokes.insert(si[i].clamp(0, m.strokes.length), ks[i]);
      }
      for (var i = 0; i < hs.length; i++) {
        m.hls.insert(hi[i].clamp(0, m.hls.length), hs[i]);
      }
    });
    _saveMarks();
    setState(() => rev++);
  }

  List<Widget> _overlay(BuildContext context, Rect pr, PdfPage page) {
    final pn = page.pageNumber;
    final m = marks[pn] ?? _PageMarks();
    return [
      Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _MarksPainter(m, livePage == pn ? live : null, livePage == pn ? liveHl : null, rev)))),
      if (tool.isNotEmpty)
        Positioned.fill(
          child: LayoutBuilder(builder: (c, k) {
            Offset n(Offset p) => Offset((p.dx / k.maxWidth).clamp(0.0, 1.0), (p.dy / k.maxHeight).clamp(0.0, 1.0));
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) async {
                livePage = pn;
                if (tool == 'er') {
                  _erase(pn, d.localPosition, Size(k.maxWidth, k.maxHeight));
                } else if (tool == 'pen') {
                  _penStart(pn, n(d.localPosition));
                } else {
                  final t = await _text(page);
                  if (t != null) _addWord(t, page, n(d.localPosition));
                  setState(() => rev++);
                }
              },
              onPanUpdate: (d) {
                if (tool == 'er') {
                  _erase(pn, d.localPosition, Size(k.maxWidth, k.maxHeight));
                } else if (tool == 'pen') {
                  live?.pts.add(n(d.localPosition));
                  setState(() => rev++);
                } else {
                  final t = texts[pn];
                  if (t != null) _addWord(t, page, n(d.localPosition));
                  setState(() => rev++);
                }
              },
              onPanEnd: (_) { if (tool != 'er') _end(); },
              onTapUp: (d) async {
                if (tool == 'er') {
                  _erase(pn, d.localPosition, Size(k.maxWidth, k.maxHeight));
                } else if (tool == 'pen') {
                  _penStart(pn, n(d.localPosition));
                  _end();
                } else {
                  livePage = pn;
                  final t = await _text(page);
                  if (t != null) _addWord(t, page, n(d.localPosition));
                  _end();
                }
              },
            );
          }),
        ),
    ];
  }

  Future<Uint8List?> _renderPage(int pn) async {
    final doc = ctrl.document;
    final page = doc.pages[pn - 1];
    const w = 2200.0;
    final h = w * page.height / page.width;
    final img = await page.renderForDisplay(fullWidth: w, fullHeight: h, backgroundColor: 0xFFFFFFFF);
    if (img == null) return null;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawImage(img, Offset.zero, Paint());
    _paintMarks(c, Size(img.width.toDouble(), img.height.toDouble()), marks[pn] ?? _PageMarks());
    final out = await rec.endRecording().toImage(img.width, img.height);
    final bd = await out.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    out.dispose();
    return bd?.buffer.asUint8List();
  }

  void _toast(String t) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 2)));

  /// نسبة الحروف العربية إلى الحروف كلها: بها نضبط اتجاه نص الصفحة (عربي أو لاتيني/يوناني).
  double _arabicRatio(String s) {
    var a = 0, l = 0;
    for (final r in s.runes) {
      if ((r >= 0x0600 && r <= 0x06FF) || (r >= 0x0750 && r <= 0x077F) || (r >= 0xFB50 && r <= 0xFDFF) || (r >= 0xFE70 && r <= 0xFEFF)) {
        a++;
        l++;
      } else if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A) || (r >= 0x370 && r <= 0x3FF) || (r >= 0x590 && r <= 0x5FF)) {
        l++;
      }
    }
    return l == 0 ? 0 : a / l;
  }

  /// يقرأ نص صفحة واحدة من طبقة النص في الملف. لو الصفحة مصوّرة (بلا طبقة نص) يقولها بصراحة.
  Future<void> _loadText([int? p]) async {
    var total = textTotal;
    for (var i = 0; i < 3 && total <= 0; i++) {
      try {
        total = ctrl.document.pages.length;
      } catch (e) {
        quietCatch(e);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    final pn = (p ?? (textMode ? textPage : _safePage())).clamp(1, total <= 0 ? 1 : total);
    setState(() { textPage = pn; textTotal = total; textBusy = true; textNote = ''; });
    var body = '';
    var note = '';
    PdfPageText? t;
    PdfPage? page;
    try {
      page = ctrl.document.pages[pn - 1];
      t = await _text(page);
      body = (t?.fullText ?? '').trim();
      if (body.isEmpty) note = 'الصفحة دي مش فيها طبقة نص، يعني مصوّرة. النص بيتقرا من الملفات اللي فيها نص حقيقي بس.';
    } catch (e) {
      quietCatch(e);
      note = 'تعذر قراءة نص الصفحة';
    }
    if (!mounted) return;
    PdfPageTextLayer? rich;
    if (body.isNotEmpty) rich = await readPageTextLayer(widget.path, pn);
    if (!mounted) return;
    setState(() {
      textBody = body;
      textNote = note;
      textBusy = false;
      textStructured = t;
      textPageObj = page;
      richLayer = rich;
    });
  }

  int _safePage() {
    try {
      return ctrl.pageNumber ?? curPage;
    } catch (e) {
      quietCatch(e);
      return curPage;
    }
  }

  void _toggleText() {
    if (textMode) {
      setState(() => textMode = false);
      try { ctrl.goToPage(pageNumber: textPage, duration: Duration.zero); } catch (e) { quietCatch(e); }
    } else {
      setState(() { textMode = true; textBody = ''; textNote = ''; textPage = _safePage(); });
      _loadText(textPage);
    }
  }

  void _textGo(int p) {
    if (textTotal > 0 && (p < 1 || p > textTotal)) return;
    setState(() { textPage = p; curPage = p; });
    widget.onPage(p);
    try { ctrl.goToPage(pageNumber: p, duration: Duration.zero); } catch (e) { quietCatch(e); }
    _loadText(p);
  }

  Future<void> _copyText() async {
    if (textBody.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: textBody));
    _toast('اتنسخ نص الصفحة');
  }

  Widget _seg(String label, bool on, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(color: on ? AsfarPalette.accent : Colors.transparent, borderRadius: BorderRadius.circular(999)),
          child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: on ? AsfarPalette.onAccent : AsfarPalette.text)),
        ),
      );

  /// سطور الصفحة من طبقة النص: كل شظية لها مستطيلها في إحداثيات الصفحة،
  /// فنجمع الشظايا المتشاركة في السطر ثم نرتّبها بحسب اتجاه الكتابة.
  List<_TextLine> _textLines(PdfPageText t, PdfPage page) {
    final frags = [
      for (final f in t.fragments)
        if (f.length > 0 && f.bounds.isNotEmpty) f
    ]..sort((a, b) => b.bounds.top.compareTo(a.bounds.top));
    final rows = <List<PdfPageTextFragment>>[];
    double? rowTop, rowBottom;
    for (final f in frags) {
      if (rows.isNotEmpty && rowTop != null && rowBottom != null) {
        final ov = math.min(rowTop, f.bounds.top) - math.max(rowBottom, f.bounds.bottom);
        final h = math.min(rowTop - rowBottom, f.bounds.height);
        if (h > 0 && ov / h > .4) {
          rows.last.add(f);
          rowTop = math.max(rowTop, f.bounds.top);
          rowBottom = math.min(rowBottom, f.bounds.bottom);
          continue;
        }
      }
      rows.add([f]);
      rowTop = f.bounds.top;
      rowBottom = f.bounds.bottom;
    }
    String txt(PdfPageTextFragment f) => f.index + f.length <= t.fullText.length ? t.fullText.substring(f.index, f.index + f.length) : '';
    final out = <_TextLine>[];
    for (final row in rows) {
      final rtl = _arabicRatio(row.map(txt).join(' ')) >= .3;
      row.sort((a, b) => rtl ? b.bounds.right.compareTo(a.bounds.right) : a.bounds.left.compareTo(b.bounds.left));
      final text = row.map(txt).join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      var l = row.first.bounds.left, r = row.first.bounds.right, tp = row.first.bounds.top, bt = row.first.bounds.bottom;
      for (final f in row) {
        l = math.min(l, f.bounds.left);
        r = math.max(r, f.bounds.right);
        tp = math.max(tp, f.bounds.top);
        bt = math.min(bt, f.bounds.bottom);
      }
      if (r <= l || tp <= bt || page.width <= 0 || page.height <= 0) continue;
      out.add(_TextLine(
        Rect.fromLTRB(l / page.width, 1 - tp / page.height, r / page.width, 1 - bt / page.height),
        text,
        rtl,
      ));
    }
    return out;
  }

  /// عرض الصفحة بخصائصها الحقيقية: لون كل سطر وحجمه وخطه من الملف نفسه.
  Widget _richPageView(PdfPageTextLayer lyr) {
    final bg = AsfarPalette.card;
    final fonts = lyr.fonts.where((f) => f.name.isNotEmpty).toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 40),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: lyr.widthPt / lyr.heightPt,
          child: Container(
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6), border: Border.all(color: AsfarPalette.border)),
            clipBehavior: Clip.antiAlias,
            child: SelectionArea(
              child: LayoutBuilder(builder: (c, cons) {
                final k = cons.maxWidth / lyr.widthPt;
                return Stack(children: [
                  Positioned.fill(child: _HlLayer(marks[textPage]?.hls ?? const [])),
                  for (final ln in lyr.lines)
                    Positioned(
                      left: ln.left * k,
                      top: (lyr.heightPt - ln.top) * k,
                      width: math.max(1, ln.width * k),
                      height: math.max(1, ln.height * k),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          ln.text,
                          maxLines: 1,
                          softWrap: false,
                          textDirection: ln.text.codeUnits.any((u) => u >= 0x0600 && u <= 0x06FF) ? TextDirection.rtl : TextDirection.ltr,
                          style: TextStyle(
                            fontSize: math.max(1, ln.sizePt * k),
                            height: 1.05,
                            color: pdfTextColor(ln.color, bg),
                            fontFamily: ln.face.family,
                            fontWeight: ln.bold ? FontWeight.w700 : FontWeight.w400,
                            fontStyle: ln.italic ? FontStyle.italic : FontStyle.normal,
                          ),
                        ),
                      ),
                    ),
                ]);
              }),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'اللون والحجم والموضع من ملف PDF نفسه. ${fonts.isEmpty ? 'الخط غير مسمّى في الملف.' : 'الخطوط: ${fonts.take(4).map((f) => '${f.name} (${f.note})').join('، ')}'}. '
          '«صفحة» تعرض الأصل كما هو.',
          style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted),
        ),
      ]),
    );
  }

  /// عرض الصفحة كنص حقيقي في مواضعه: تخطيط الصفحة محفوظ (موضع كل سطر وحجمه)،
  /// والنص قابل للتحديد والنسخ. الخط ولونه من التطبيق لأن ملف PDF لا يعطيهما،
  /// وزر «صفحة» يعرض الأصل كما هو للمقارنة.
  Widget _pageLikeView() {
    final rich = richLayer;
    if (rich != null && rich.lines.isNotEmpty) return _richPageView(rich);
    final t = textStructured;
    final page = textPageObj;
    final lines = (t != null && page != null) ? _textLines(t, page) : const <_TextLine>[];
    if (t == null || page == null || lines.isEmpty) {
      final rtl = _arabicRatio(textBody) >= .3;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 40),
        child: SelectableText(
          textBody,
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          textAlign: rtl ? TextAlign.right : TextAlign.left,
          style: TextStyle(fontSize: 16, height: 1.95, color: AsfarPalette.text),
        ),
      );
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 40),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: page.width / page.height,
          child: Container(
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(6), border: Border.all(color: AsfarPalette.border)),
            clipBehavior: Clip.antiAlias,
            child: SelectionArea(
              child: LayoutBuilder(builder: (c, cons) => Stack(children: [
                    Positioned.fill(child: _HlLayer(marks[textPage]?.hls ?? const [])),
                    for (final ln in lines)
                      Positioned(
                        left: ln.rect.left * cons.maxWidth,
                        top: ln.rect.top * cons.maxHeight,
                        width: math.max(1, ln.rect.width * cons.maxWidth),
                        height: math.max(1, ln.rect.height * cons.maxHeight),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: ln.rtl ? Alignment.centerRight : Alignment.centerLeft,
                          child: Text(
                            ln.text,
                            maxLines: 1,
                            softWrap: false,
                            textDirection: ln.rtl ? TextDirection.rtl : TextDirection.ltr,
                            style: TextStyle(fontSize: ln.rect.height * cons.maxHeight * .8, height: 1.15, color: AsfarPalette.text),
                          ),
                        ),
                      ),
                  ])),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'التخطيط من طبقة نص الملف نفسه: موضع كل سطر وحجمه محفوظان، والنص حقيقي قابل للتحديد والنسخ. الخط ولون النص من التطبيق لأن ملف PDF لا يعطيهما، و«صفحة» تعرض الأصل كما هو.',
          style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted),
        ),
      ]),
    );
  }

  Widget _textPane() {
    return Container(
      color: AsfarPalette.bg,
      child: SafeArea(
        child: Column(children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            decoration: BoxDecoration(color: AsfarPalette.card, border: Border(bottom: BorderSide(color: AsfarPalette.border))),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Container(
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _seg('صفحة', false, _toggleText),
                    _seg('نص', true, () {}),
                  ]),
                ),
                const Spacer(),
                IconButton(tooltip: 'انسخ نص الصفحة', onPressed: textBody.isEmpty ? null : _copyText, icon: Icon(Icons.copy_outlined, color: textBody.isEmpty ? AsfarPalette.muted : AsfarPalette.text, size: 20)),
                IconButton(tooltip: 'رجوع للصفحة', onPressed: _toggleText, icon: Icon(Icons.close, color: AsfarPalette.text, size: 20)),
              ]),
              Row(children: [
                IconButton(tooltip: 'الصفحة السابقة', onPressed: textPage > 1 ? () => _textGo(textPage - 1) : null, icon: Icon(Icons.chevron_right, color: textPage > 1 ? AsfarPalette.text : AsfarPalette.muted, size: 22)),
                Expanded(child: Text('صفحة $textPage${textTotal > 0 ? ' من $textTotal' : ''}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
                IconButton(tooltip: 'الصفحة التالية', onPressed: textTotal == 0 || textPage < textTotal ? () => _textGo(textPage + 1) : null, icon: Icon(Icons.chevron_left, color: (textTotal == 0 || textPage < textTotal) ? AsfarPalette.text : AsfarPalette.muted, size: 22)),
              ]),
            ]),
          ),
          Expanded(
            child: textBusy
                ? const Center(child: CircularProgressIndicator())
                : (textNote.isNotEmpty
                    ? Center(child: Padding(padding: const EdgeInsets.all(28), child: Text(textNote, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.8, color: AsfarPalette.muted))))
                    : _pageLikeView()),
          ),
        ]),
      ),
    );
  }

  Future<void> _savePage() async {
    if (busy) return;
    busy = true;
    final pn = ctrl.pageNumber ?? curPage;
    try {
      final b = await _renderPage(pn);
      if (b == null) {
        _toast('تعذر تجهيز الصفحة');
      } else {
        final n = await CompareExport.saveToGallery([b], 'asfar_page_$pn');
        _toast(n > 0 ? 'حُفظت الصفحة في المعرض' : (CompareExport.lastSaveError == 'permission' ? 'اسمح بالتخزين ثم أعد المحاولة' : 'تعذر الحفظ في المعرض'));
      }
    } catch (_) {
      _toast('تعذر تجهيز الصفحة');
    }
    busy = false;
  }

  Future<void> _sendPage() async {
    if (busy || widget.onSendPage == null) return;
    busy = true;
    final pn = ctrl.pageNumber ?? curPage;
    try {
      final b = await _renderPage(pn);
      if (b == null) {
        _toast('تعذر تجهيز الصفحة');
      } else {
        await widget.onSendPage!(b, pn);
      }
    } catch (_) {
      _toast('تعذر تجهيز الصفحة');
    }
    busy = false;
  }

  void _tapBar() {
    setState(() => pageBar = !pageBar);
    _barT?.cancel();
    if (pageBar) _barT = Timer(const Duration(seconds: 5), () { if (mounted) setState(() => pageBar = false); });
  }

  Widget _roundBtn(Widget icon, VoidCallback f, {bool on = false, bool dim = false}) => GestureDetector(
        onTap: f,
        child: Container(
          width: 46, height: 46, margin: const EdgeInsets.only(top: 10), alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? AsfarPalette.accent : AsfarPalette.card, shape: BoxShape.circle, border: Border.all(color: AsfarPalette.border), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8)]),
          child: Opacity(opacity: dim ? .4 : 1, child: icon),
        ),
      );

  Widget _panel() {
    final pen = tool == 'pen';
    final cur = pen ? penColor : hlColor;
    return Container(
      width: 230, padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 12)]),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('اللون', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in colors)
            GestureDetector(
              onTap: () => setState(() { if (pen) { penColor = c; } else { hlColor = c; } }),
              child: Container(width: 28, height: 28, decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: cur == c ? AsfarPalette.accent : AsfarPalette.border, width: cur == c ? 3 : 1))),
            ),
        ]),
        const SizedBox(height: 10),
        Text(pen ? 'سمك الريشة' : 'شفافية التظليل', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        Slider(
          value: pen ? penW : hlAlpha,
          min: pen ? 1 : .15, max: pen ? 14 : .8,
          activeColor: AsfarPalette.accent,
          onChanged: (v) => setState(() { if (pen) { penW = v; } else { hlAlpha = v; } }),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final drawing = tool.isNotEmpty;
    final showPanel = open && panel && (tool == 'pen' || tool == 'hl');
    return Stack(children: [
      Positioned.fill(
        child: PdfViewer.file(widget.path,
            controller: ctrl,
            params: PdfViewerParams(
              panEnabled: !drawing,
              scaleEnabled: !drawing,
              textSelectionParams: PdfTextSelectionParams(enabled: !drawing),
              calculateInitialPageNumber: (doc, c) => widget.initialPage.clamp(1, doc.pages.length),
              onPageChanged: (n) { if (n != null) { curPage = n; widget.onPage(n); } },
              pageOverlaysBuilder: _overlay,
              onGeneralTap: (c, ct, d) {
                if (d.type == PdfViewerGeneralTapType.tap && !drawing) {
                  _tapBar();
                }
                return false;
              },
            )),
      ),
      if (textMode) Positioned.fill(child: _textPane()),
      if (!textMode && pageBar)
        Positioned(
          top: 12, left: 0, right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8)]),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(tooltip: 'حفظ الصفحة في الهاتف', onPressed: _savePage, icon: Icon(Icons.download_outlined, color: AsfarPalette.text)),
                if (widget.onSendPage != null) IconButton(tooltip: 'إرسال الصفحة للعبد العبراني', onPressed: _sendPage, icon: svgIcon('home_ai', AsfarPalette.accent, 22)),
              ]),
            ),
          ),
        ),
      if (!textMode)
      Positioned(
        left: 16, bottom: 24,
        // الأزرار تفضل على الشمال، ولوحة اللون والشفافية تفتح على يمينها في نفس المستوى.
        child: Row(
          textDirection: TextDirection.ltr,
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              _roundBtn(Icon(Icons.article_outlined, color: AsfarPalette.text), _toggleText),
              if (open) ...[
                _roundBtn(Icon(Icons.undo, color: undo.isEmpty ? AsfarPalette.muted : AsfarPalette.text), _undo, dim: undo.isEmpty),
                _roundBtn(Icon(Icons.auto_fix_normal, color: tool == 'er' ? AsfarPalette.onAccent : AsfarPalette.text), () => setState(() { tool = tool == 'er' ? '' : 'er'; panel = false; }), on: tool == 'er'),
                _roundBtn(Icon(Icons.highlight, color: tool == 'hl' ? AsfarPalette.onAccent : AsfarPalette.text), () => setState(() {
                  if (tool == 'hl') { panel = !panel; } else { tool = 'hl'; panel = true; }
                }), on: tool == 'hl'),
                _roundBtn(Icon(Icons.edit, color: tool == 'pen' ? AsfarPalette.onAccent : AsfarPalette.text), () => setState(() {
                  if (tool == 'pen') { panel = !panel; } else { tool = 'pen'; panel = true; }
                }), on: tool == 'pen'),
              ],
              _roundBtn(Icon(open ? Icons.close : Icons.draw, color: AsfarPalette.accentText), () => setState(() { open = !open; if (!open) { tool = ''; panel = false; } })),
            ]),
            if (showPanel) ...[const SizedBox(width: 10), _panel()],
          ],
        ),
      ),
    ]);
  }
}
