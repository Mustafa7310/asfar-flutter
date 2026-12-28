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
import '../core/ocr.dart';
import '../core/reader_marks.dart';
import '../core/verse_marks.dart';
import '../data/packs.dart';
import '../data/compare_export.dart';
import '../data/pdf_text_layer.dart';
import '../data/downloader.dart' show httpSupportsRange;
import '../data/pdf_stream.dart';
import 'pdf_redraw.dart';
import 'home.dart' show svgIcon;
import '../core/log.dart';
import '../core/num_safe.dart';

/// علامات صفحة PDF: خطوط قلم وتظليل كلمات، بإحداثيات نسبية (٠..١) فتتبع تكبير الصفحة.
class _Stroke {
  final int color;
  final double w; // نسبة من عرض الصفحة
  final List<Offset> pts;
  _Stroke(this.color, this.w, this.pts);
  Map<String, dynamic> toJson() => {'c': color, 'w': w, 'p': [for (final p in pts) [p.dx, p.dy]]};
  static _Stroke fromJson(Map j) => _Stroke(j['c'] as int, asDouble(j['w']), [for (final p in j['p'] as List) Offset(asDouble(p[0]), asDouble(p[1]))]);
}

int _hlSeq = 0;
String _newHlId() => '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${(_hlSeq++).toRadixString(36)}';

class _Hl {
  final int color;
  final List<Rect> rects; // نسبية
  /// معرّف ثابت للمربع: مفتاح ملاحظته يبقى معه حتى بعد إضافة تظليل آخر أو حذفه.
  final String id;
  /// نص الكلمات المظلَّلة (لو معروف) ليظهر في نافذة الملاحظة.
  String text;
  _Hl(this.color, this.rects, {String? id, this.text = ''}) : id = id ?? _newHlId();
  Map<String, dynamic> toJson() => {'c': color, 'r': [for (final r in rects) [r.left, r.top, r.right, r.bottom]], 'i': id, 't': text};
  static _Hl fromJson(Map j) => _Hl(j['c'] as int, [for (final r in j['r'] as List) Rect.fromLTRB(asDouble(r[0]), asDouble(r[1]), asDouble(r[2]), asDouble(r[3]))], id: j['i'] as String?, text: (j['t'] as String?) ?? '');
}

/// سطر أعيد بناؤه من طبقة نص الملف: مستطيله النسبي (٠..١) ونصه واتجاهه.
class _TextLine {
  final Rect rect;
  final String text;
  final bool rtl;
  const _TextLine(this.rect, this.text, this.rtl);
}

/// بيانات صفحة في وضع النص: الطبقة الغنية أو السطور أو النص الخام أو سبب التعذر.
class _PageTextData {
  final int page;
  final String body;
  final String? note;
  final PdfPageText? structured;
  final PdfPage? pageObj;
  final PdfPageTextLayer? rich;
  /// نصّ الصفحة جاء من محرك OCR لا من طبقة نص الملف.
  final bool fromOcr;
  const _PageTextData({required this.page, required this.body, this.note, this.structured, this.pageObj, this.rich, this.fromOcr = false});
}

class _PageMarks {
  final strokes = <_Stroke>[];
  final hls = <_Hl>[];
}

/// رسم التظليل وحده. [blend] = multiply فوق صفحة مرسومة يجعل التظليل تحت
/// حبر النص: الضرب بلون فاتح يفتّح الورق الأبيض ويترك الحروف الداكنة كما هي،
/// فلا تُعتَّم الحروف ولا تُغطّى. وفي وضع النص يُرسم بلا معامل فوق خلفية الصفحة
/// وتحت النصوص.
void _paintHighlights(Canvas c, Size s, Iterable<_Hl> hls, {BlendMode blend = BlendMode.srcOver, Set<String>? noted}) {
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
      // مستطيل مسطّح بلا زوايا مستديرة: نفس شكل التمييز في نص المقارنة والقارئ
      // (خلفية المقطع)، فلا يختلف شكل الصورة عن شكل النص.
      c.drawRect(rects[i], Paint()..color = Color(g.value[i].$1 | 0xFF000000));
    }
    c.restore();
  }
  // نقطة صغيرة على كل مربع تظليل له ملاحظة، فتُعرف المربعات الموثّقة من غير فتحها.
  if (noted != null && noted.isNotEmpty) {
    final dp = Paint()..color = AsfarPalette.accent;
    final rad = math.max(2.6, s.width * .005);
    for (final h in hls) {
      if (!noted.contains(h.id) || h.rects.isEmpty) continue;
      final r = h.rects.first;
      c.drawCircle(Offset((r.right * s.width).clamp(rad + 1, s.width - rad - 1), (r.top * s.height).clamp(rad + 1, s.height - rad - 1)), rad, dp);
    }
  }
}

void _paintMarks(Canvas c, Size s, _PageMarks m, {_Stroke? live, _Hl? liveHl, Set<String>? noted}) {
  _paintHighlights(c, s, [...m.hls, if (liveHl != null) liveHl], blend: BlendMode.multiply, noted: noted);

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
  final Set<String> noted;
  const _HlLayer(this.hls, {this.noted = const {}});
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _HlPainter(hls, noted));
}

class _HlPainter extends CustomPainter {
  final List<_Hl> hls;
  final Set<String> noted;
  _HlPainter(this.hls, this.noted);
  @override
  void paint(Canvas c, Size s) => _paintHighlights(c, s, hls, noted: noted);
  @override
  bool shouldRepaint(_HlPainter o) => true;
}

class _MarksPainter extends CustomPainter {
  final _PageMarks m;
  final _Stroke? live;
  final _Hl? liveHl;
  final int rev;
  final Set<String> noted;
  _MarksPainter(this.m, this.live, this.liveHl, this.rev, {this.noted = const {}});
  @override
  void paint(Canvas c, Size s) => _paintMarks(c, s, m, live: live, liveHl: liveHl, noted: noted);
  @override
  bool shouldRepaint(_MarksPainter o) => true;
}

/// قارئ PDF مع شريط القلم والتظليل والتراجع، وحفظ الصفحة أو إرسالها للعبد العبراني.
class PdfMarkViewer extends StatefulWidget {
  final String path, bookId;
  /// رابط الكتاب في الكتالوج: يُفتح منه مباشرة (range/progressive) بلا تنزيل كامل.
  /// يُستخدم حين لا يكون الملف على الجهاز.
  final String? url;
  final String? title; // اسم الملف كما يظهر للمستخدم، لإحالة الملاحظات
  final int initialPage;
  final void Function(int page) onPage;
  final Future<void> Function(Uint8List png, int page)? onSendPage;
  const PdfMarkViewer({super.key, required this.path, required this.bookId, this.url, this.title, required this.initialPage, required this.onPage, this.onSendPage});

  /// فتح أونلاين: رابط موجود وبلا ملف محلي.
  bool get online => (url ?? '').trim().isNotEmpty && path.trim().isEmpty;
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
  double penW = 3.5, hlAlpha = VerseMarks.highlightAlpha;
  int rev = 0, curPage = 1;
  /// يزيده زر «إعادة المحاولة» فيُعاد فتح المستند من الشبكة.
  int _reload = 0;
  Timer? _barT;
  /// ألوان القارئ تتبع ثيم التطبيق كما كانت قبل إضافة ثيم مستقل للقارئ (أُزيل بطلب المستخدم).
  bool get _darkReader => Theme.of(context).brightness == Brightness.dark;
  Color get _pageBg => _darkReader ? const Color(0xFF16191D) : AsfarPalette.card;
  Color get _pageFg => _darkReader ? const Color(0xFFE9E9E9) : AsfarPalette.text;
  Color get _paneBg => _darkReader ? const Color(0xFF0D0F12) : AsfarPalette.bg;
  /// معرّفات مربعات التظليل التي لها ملاحظة (لنقطة التنبيه على المربع).
  Set<String> notedIds = {};

  /// قارئ النصوص الممسوحة: نصوص الصفحات المحفوظة لكل كتاب، وحالة الحزمة.
  late final _ocr = OcrStore(widget.bookId);
  bool ocrOn = false;
  int get _hlArgb => Color(hlColor).withValues(alpha: hlAlpha).toARGB32();
  _Stroke? live;
  _Hl? liveHl;
  Offset? rectStart; // بداية سحب التظليل على صفحة مصوّرة (بلا طبقة نص)
  int livePage = 0;
  Set<int> liveWords = {};

  // وضع النص: طبقة النص الموجودة أصلًا في ملف PDF بدل صورة الصفحة (بلا حجم زيادة ولا تنزيل).
  bool textMode = false;
  int textPage = 1, textTotal = 0;

  /// وضع الصفحة: 'off' صورة، 'redraw' رسم من النص، 'faint' رسم فوق صورة باهتة.
  String redraw = 'off';
  RedrawSource? _redrawSrc;
  /// نصوص الصفحات المقروءة (للنسخ)، وبيانات كل صفحة، ومفاتيحها لمتابعة الصفحة الظاهرة.
  final _pageTexts = <int, String>{};
  final _pageFutures = <int, Future<_PageTextData>>{};
  final _pageKeys = <int, GlobalKey>{};

  File? _file;
  /// هل يخدم الرابط نطاقات بايت؟ null = لم يُفحص بعد. عليه يتوقف أن يُفتح
  /// الكتاب صفحةً صفحة؛ ولو كان الخادم لا يدعمها نُعلنها للمستخدم بدل شريط
  /// تحميل يبدو معلّقًا.
  bool? _rangeOk;

  /// تنزيل متوازٍ للكتب غير المُهيّأة للعرض التدريجي: يُفتح من القرص عند
  /// اكتماله، والتقدّم يُعرض بالبايت والسرعة والمتبقي.
  File? _streamed;
  bool _fetching = false;
  bool _fetchFailed = false;
  int _got = 0, _total = 0;
  double _speed = 0;

  @override
  void initState() {
    super.initState();
    curPage = widget.initialPage;
    if (widget.online) {
      httpSupportsRange(Uri.parse(widget.url!)).then((ok) {
        if (mounted) setState(() => _rangeOk = ok);
      });
      _startStreamed();
    }
    _loadMarks();
    _loadNotedIds();
    _ocr.load().then((_) { if (mounted) setState(() {}); });
    PackStore.instance.ensureLoaded().then((_) {
      if (mounted) setState(() => ocrOn = PackStore.instance.hasOcr);
    });
    PackStore.instance.version.addListener(_packsChanged);
  }

  void _packsChanged() {
    if (mounted) setState(() => ocrOn = PackStore.instance.hasOcr);
  }

  String get _titleForNote => (widget.title ?? widget.bookId).replaceAll('|', '·');

  Future<void> _loadNotedIds() async {
    try {
      final notes = await VerseMarks.notes();
      final pre = 'pdf|$_titleForNote|';
      final ids = <String>{
        for (final k in notes.keys)
          if (k.startsWith(pre) && k.contains('|highlight|')) k.split('|highlight|').last,
      };
      if (mounted && ids.length != notedIds.length) setState(() => notedIds = ids);
    } catch (e) { quietCatch(e); }
  }

  /// مربع التظليل الذي تحت النقطة (أحدث تظليل يفوز).
  _Hl? _hlAt(int pn, Offset rel) {
    final m = marks[pn];
    if (m == null) return null;
    for (final h in m.hls.reversed) {
      if (h.rects.any((r) => r.inflate(.005).contains(rel))) return h;
    }
    return null;
  }

  /// ملاحظة على مربع تظليل، بنفس نافذة وحفظ ملاحظات التقليدين والسنة والتفاسير.
  Future<void> _openHlNote(int pn, Offset rel) async {
    final h = _hlAt(pn, rel);
    if (h == null) return;
    final title = _titleForNote;
    await showReaderMarkNote(context, noteKey: 'pdf|$title|$pn|highlight|${h.id}', refLabel: '$title · صفحة $pn', verseText: h.text, headerTitle: 'ملاحظة على الصفحة');
    await _loadNotedIds();
    if (mounted) setState(() => rev++);
  }

  @override
  void dispose() {
    PackStore.instance.version.removeListener(_packsChanged);
    _barT?.cancel();
    _saveMarks();
    _redrawSrc?.dispose();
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
    if (w.$1 >= 0 && w.$2 <= t.fullText.length && w.$2 > w.$1) {
      final word = t.fullText.substring(w.$1, w.$2).trim();
      if (word.isNotEmpty) h.text = h.text.isEmpty ? word : '${h.text} $word';
    }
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
      final pm = _m(livePage), hh = _Hl(liveHl!.color, merged, text: liveHl!.text);
      pm.hls.add(hh);
      undo.add(() => pm.hls.remove(hh));
    }
    live = null; liveHl = null; liveWords = {}; rectStart = null;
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
      Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _MarksPainter(m, livePage == pn ? live : null, livePage == pn ? liveHl : null, rev, noted: notedIds)))),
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
                  if (t == null) {
                    // صفحة مصوّرة (سكانر) بلا طبقة نص: التظليل يصير مستطيلًا نسحبه بالإصبع.
                    final st = n(d.localPosition);
                    rectStart = st;
                    liveHl = _Hl(_hlArgb, [Rect.fromPoints(st, st)]);
                  } else {
                    _addWord(t, page, n(d.localPosition));
                  }
                  setState(() => rev++);
                }
              },
              onPanUpdate: (d) {
                if (tool == 'er') {
                  _erase(pn, d.localPosition, Size(k.maxWidth, k.maxHeight));
                } else if (tool == 'pen') {
                  live?.pts.add(n(d.localPosition));
                  setState(() => rev++);
                } else if (rectStart != null && liveHl != null) {
                  final cur = n(d.localPosition);
                  liveHl!.rects
                    ..clear()
                    ..add(Rect.fromPoints(rectStart!, cur));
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
      // بلا أداة نشطة: ضغطة مطوّلة على مربع تظليل تفتح ملاحظته.
      if (tool.isEmpty)
        Positioned.fill(
          child: LayoutBuilder(builder: (c, k) => GestureDetector(
                behavior: HitTestBehavior.translucent,
                onLongPressStart: (d) => _openHlNote(pn, Offset((d.localPosition.dx / k.maxWidth).clamp(0.0, 1.0), (d.localPosition.dy / k.maxHeight).clamp(0.0, 1.0))),
              )),
        ),
    ];
  }

  Future<Uint8List?> _renderPage(int pn, {bool withMarks = true}) async {
    final doc = ctrl.document;
    final page = doc.pages[pn - 1];
    const w = 2200.0;
    final h = w * page.height / page.width;
    final img = await page.renderForDisplay(fullWidth: w, fullHeight: h, backgroundColor: 0xFFFFFFFF);
    if (img == null) return null;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawImage(img, Offset.zero, Paint());
    if (withMarks) _paintMarks(c, Size(img.width.toDouble(), img.height.toDouble()), marks[pn] ?? _PageMarks());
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

  /// يجهّز وضع النص: عدد الصفحات وموضع البداية، ثم تُقرأ كل صفحة عند ظهورها.
  Future<void> _openTextMode() async {
    var total = textTotal;
    for (var i = 0; i < 3 && total <= 0; i++) {
      try {
        total = ctrl.document.pages.length;
      } catch (e) {
        quietCatch(e);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    if (!mounted) return;
    setState(() {
      textTotal = total;
      textPage = _safePage().clamp(1, total <= 0 ? 1 : total);
      curPage = textPage;
    });
  }

  /// تبديل وضع الصفحة: صورة ← رسم من النص ← رسم فوق صورة باهتة ← صورة.
  void _cycleRedraw() {
    setState(() {
      redraw = switch (redraw) { 'off' => 'redraw', 'redraw' => 'faint', _ => 'off' };
      if (redraw != 'off') {
        textPage = _safePage();
        curPage = textPage;
      }
    });
    if (redraw != 'off' && textTotal <= 0) _openTextMode();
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
      setState(() => textMode = true);
      _openTextMode();
    }
  }

  Future<void> _copyText() async {
    final t = _pageTexts[textPage] ?? '';
    if (t.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: t));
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

  /// بيانات صفحة واحدة في وضع النص: الطبقة الغنية من الملف، أو سطور طبقة النص،
  /// أو نص خام، أو سبب التعذر (صفحة مصوّرة بلا طبقة نص).
  Future<_PageTextData> _loadPageText(int pn) async {
    await _ocr.load(); // نصوص الـOCR المحفوظة تُقرأ قبل بناء الصفحة
    var total = textTotal;
    for (var i = 0; i < 3 && total <= 0; i++) {
      try {
        total = ctrl.document.pages.length;
      } catch (e) {
        quietCatch(e);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    if (total > 0 && textTotal != total) textTotal = total;
    var body = '';
    String? note;
    var fromOcr = false;
    PdfPageText? t;
    PdfPage? page;
    try {
      page = ctrl.document.pages[pn - 1];
      t = await _text(page);
      // المسح يتعامل مع الصفحة كصورة: نص ورقة الممسوح يسبق طبقة نص الملف متى وُجد.
      final o = _ocr[pn];
      if (o != null && o.trim().isNotEmpty) {
        body = o;
        fromOcr = true;
      } else {
        body = (t?.fullText ?? '').trim();
      }
      if (body.isEmpty) {
        final local = await OcrEngine.localReady();
        note = local
            ? 'هذه الصفحة مصوّرة. اضغط «تحويل لنص» لقراءتها بمحرك ورقة على الجهاز.'
            : 'هذه الصفحة مصوّرة دون طبقة نص. ثبّت «قارئ النصوص الممسوحة» من الإضافات لاستخراج نصها.';
      }
    } catch (e) {
      quietCatch(e);
      note = 'تعذر قراءة نص الصفحة';
    }
    PdfPageTextLayer? rich;
    // طبقة الملف الغنية لا تُقرأ لصفحة نصها من ورقة، فلا تختلط طبقتان.
    if (body.isNotEmpty && !fromOcr) {
      try {
        rich = await readPageTextLayer(widget.path, pn);
      } catch (e) {
        quietCatch(e);
      }
    }
    final d = _PageTextData(page: pn, body: body, note: note, structured: t, pageObj: page, rich: rich, fromOcr: fromOcr);
    _pageTexts[pn] = body;
    return d;
  }

  /// رسم تظليل صفحة في وضع النص: طبقة تحت السطور لا فوقها.
  Widget _textHlLayer(int pn) => Positioned.fill(child: _HlLayer(marks[pn]?.hls ?? const [], noted: notedIds));

  /// سطور الصفحة كطبقة نصية في مواضعها، مع لمسة على السطر تظلّله كاملًا (نفس
  /// مميزات التظليل في وضع الصفحة: لون وشفافية وتراجع وممحاة).
  Widget _richPageView(PdfPageTextLayer lyr, int pn) {
    final bg = _pageBg;
    return AspectRatio(
      aspectRatio: lyr.widthPt / lyr.heightPt,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6), border: Border.all(color: AsfarPalette.border)),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(builder: (c, cons) {
          final k = cons.maxWidth / lyr.widthPt;
          return Stack(children: [
            _textHlLayer(pn),
            for (final ln in lyr.lines)
              Positioned(
                left: ln.left * k,
                top: (lyr.heightPt - ln.top) * k,
                width: math.max(1, ln.width * k),
                height: math.max(1, ln.height * k),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (_) => _hlLine(pn, Rect.fromLTRB(ln.left / lyr.widthPt, (lyr.heightPt - ln.top) / lyr.heightPt, (ln.left + ln.width) / lyr.widthPt, (lyr.heightPt - ln.top + ln.height) / lyr.heightPt), text: ln.text),
                  onLongPress: () => _openHlNote(pn, Rect.fromLTRB(ln.left / lyr.widthPt, (lyr.heightPt - ln.top) / lyr.heightPt, (ln.left + ln.width) / lyr.widthPt, (lyr.heightPt - ln.top + ln.height) / lyr.heightPt).center),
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
              ),
          ]);
        }),
      ),
    );
  }

  /// تظليل سطر كامل بلمسة واحدة (وضع النص). السطر يأتي بمستطيل نسبي جاهز.
  void _hlLine(int pn, Rect rel, {String text = ''}) {
    final pm = _m(pn);
    if (tool == 'er') {
      final hit = [for (final h in pm.hls) if (h.rects.any((r) => r.overlaps(rel))) h];
      if (hit.isEmpty) return;
      final idx = [for (final h in hit) pm.hls.indexOf(h)];
      pm.hls.removeWhere(hit.contains);
      undo.add(() {
        for (final i in idx.reversed) {
          if (i <= pm.hls.length) pm.hls.insert(i, hit[idx.indexOf(i)]);
        }
      });
      _saveMarks();
      setState(() => rev++);
      return;
    }
    final hh = _Hl(_hlArgb, [rel], text: text);
    pm.hls.add(hh);
    undo.add(() => pm.hls.remove(hh));
    _saveMarks();
    setState(() => rev++);
  }

  /// صفحة في وضع النص بلا أي سطر تشخيصي تحتها، والصفحات متتابعة كملف PDF.
  Widget _pageCard(int pn) {
    return FutureBuilder<_PageTextData>(
      future: _pageFutures.putIfAbsent(pn, () => _loadPageText(pn)),
      builder: (c, snap) {
        if (!snap.hasData) {
          return const SizedBox(height: 220, child: Center(child: CircularProgressIndicator()));
        }
        final d = snap.data!;
        final rich = d.rich;
        if (rich != null && rich.lines.isNotEmpty) return _richPageView(rich, pn);
        final t = d.structured;
        final page = d.pageObj;
        final lines = (t != null && page != null) ? _textLines(t, page) : const <_TextLine>[];
        if (t != null && page != null && lines.isNotEmpty) {
          return AspectRatio(
            aspectRatio: page.width / page.height,
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: _pageBg, borderRadius: BorderRadius.circular(6), border: Border.all(color: AsfarPalette.border)),
              clipBehavior: Clip.antiAlias,
              child: LayoutBuilder(builder: (c, cons) => Stack(children: [
                    _textHlLayer(pn),
                    for (final ln in lines)
                      Positioned(
                        left: ln.rect.left * cons.maxWidth,
                        top: ln.rect.top * cons.maxHeight,
                        width: math.max(1, ln.rect.width * cons.maxWidth),
                        height: math.max(1, ln.rect.height * cons.maxHeight),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (_) => _hlLine(pn, ln.rect, text: ln.text),
                          onLongPress: () => _openHlNote(pn, ln.rect.center),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: ln.rtl ? Alignment.centerRight : Alignment.centerLeft,
                            child: Text(
                              ln.text,
                              maxLines: 1,
                              softWrap: false,
                              textDirection: ln.rtl ? TextDirection.rtl : TextDirection.ltr,
                              style: TextStyle(fontSize: ln.rect.height * cons.maxHeight * .8, height: 1.15, color: _pageFg),
                            ),
                          ),
                        ),
                      ),
                  ])),
            ),
          );
        }
        if (d.body.isNotEmpty) {
          final rtl = _arabicRatio(d.body) >= .3;
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: BoxDecoration(color: _pageBg, borderRadius: BorderRadius.circular(6), border: Border.all(color: AsfarPalette.border)),
            child: SelectableText(
              d.body,
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              textAlign: rtl ? TextAlign.right : TextAlign.left,
              // نصّ مقروء: خط نسخ عربي واضح وحجم وتباعد مريحان، والنص كامل بلا قصّ.
              style: d.fromOcr ? ocrReadStyle.copyWith(color: _pageFg) : TextStyle(fontSize: 16, height: 1.95, color: _pageFg),
            ),
          );
        }
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: _pageBg, borderRadius: BorderRadius.circular(6), border: Border.all(color: AsfarPalette.border)),
          child: Text(d.note ?? 'لا نص في هذه الصفحة', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.muted)),
        );
      },
    );
  }

  /// يتابع الصفحة الظاهرة أثناء التمرير فتتحدث «صفحة ن من م» وموضع الحفظ.
  void _trackVisiblePage(ScrollNotification n) {
    if (n is! ScrollUpdateNotification && n is! ScrollEndNotification) return;
    int? best;
    double bestDy = double.infinity;
    for (final e in _pageKeys.entries) {
      final ctx = e.value.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject();
      if (box is! RenderBox) continue;
      final dy = box.localToGlobal(Offset.zero).dy;
      if (dy <= 24 && dy.abs() < bestDy) {
        bestDy = dy.abs();
        best = e.key;
      }
    }
    if (best != null && best != textPage) {
      textPage = best;
      curPage = best;
      widget.onPage(best);
      if (mounted) setState(() {});
    }
  }

  Widget _textPane() {
    return Container(
      color: _paneBg,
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
                IconButton(tooltip: 'انسخ نص الصفحة الظاهرة', onPressed: (_pageTexts[textPage] ?? '').isEmpty ? null : _copyText, icon: Icon(Icons.copy_outlined, color: (_pageTexts[textPage] ?? '').isEmpty ? AsfarPalette.muted : AsfarPalette.text, size: 20)),
                IconButton(tooltip: 'رجوع للصفحة', onPressed: _toggleText, icon: Icon(Icons.close, color: AsfarPalette.text, size: 20)),
              ]),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text('صفحة $textPage${textTotal > 0 ? ' من $textTotal' : ''}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
              ),
            ]),
          ),
          Expanded(
            child: textTotal <= 0
                ? const Center(child: CircularProgressIndicator())
                : NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      _trackVisiblePage(n);
                      return false;
                    },
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 120),
                      itemCount: textTotal,
                      itemBuilder: (c, i) {
                        final pn = i + 1;
                        final key = _pageKeys.putIfAbsent(pn, () => GlobalKey());
                        return KeyedSubtree(key: key, child: _pageCard(pn));
                      },
                    ),
                  ),
          ),
        ]),
      ),
    );
  }

  /// قراءة نص الصفحة الممسوحة بمحرك «ورقة» المحلي وحده: بلا نموذج ولا مفتاح
  /// ولا إرسال صورة، وبلا إنترنت بعد التثبيت.
  Future<void> _ocrPage() async {
    if (busy) return;
    final pn = ctrl.pageNumber ?? curPage;
    final local = await OcrEngine.localReady();
    if (!mounted) return;
    if (!local) {
      _toast('ثبّت «قارئ النصوص الممسوحة» من الإضافات أولًا');
      return;
    }
    setState(() => busy = true);
    try {
      final png = await _renderPage(pn, withMarks: false);
      if (png == null) throw const OcrFailure('تعذر تجهيز صورة الصفحة.');
      final text = await OcrEngine.pageLocal(png);
      await _ocr.put(pn, text);
      _pageFutures.remove(pn);
      _pageTexts.remove(pn);
      if (mounted) {
        setState(() {});
        _showOcrSheet(pn, text);
      }
    } catch (e) {
      // رسالة عربية دائمًا: لا يُعرض نصّ خطأ إنجليزي للمستخدم، ولا توقف
      // الصفحة التالية لأن الخطأ محصور بهذه الصفحة وحدها.
      _ocrFailed(e is OcrFailure ? e.message : 'تعذر استخراج نص هذه الصفحة. جرّب صفحة أخرى أو أعد المحاولة.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// فشل التحويل: الرسالة العربية ومعها زر يشارك سجل محرك القراءة كملف،
  /// فلا يبحث المستخدم عن ملف في مجلدات التطبيق ولا يصف الخطأ بكلامه.
  void _ocrFailed(String message) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('تعذر تحويل الصفحة إلى نص', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            Text(message, style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () async {
                    Navigator.pop(c);
                    try {
                      await shareOcrLog();
                    } catch (_) {
                      _toast('تعذر فتح المشاركة على هذا الجهاز.');
                    }
                  },
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: const Text('ابعت سجل OCR'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: TextButton(onPressed: () => Navigator.pop(c), child: const Text('حسنًا'))),
            ]),
          ]),
        ),
      ),
    );
  }

  void _showOcrSheet(int pn, String text) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('نص الصفحة $pn', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
              IconButton(
                tooltip: 'انسخ النص',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  Navigator.pop(c);
                  _toast('اتنسخ نص الصفحة');
                },
                icon: Icon(Icons.copy_outlined, size: 20, color: AsfarPalette.text),
              ),
            ]),
            Flexible(
              child: SingleChildScrollView(
                child: SelectableText(
                  text,
                  textDirection: _arabicRatio(text) >= .3 ? TextDirection.rtl : TextDirection.ltr,
                  style: ocrReadStyle.copyWith(color: AsfarPalette.text),
                ),
              ),
            ),
          ]),
        ),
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
          width: 40, height: 40, margin: const EdgeInsets.only(top: 8), alignment: Alignment.center,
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

  /// ينزّل الكتاب بثمانية نطاقات متوازية ويحفظه، ثم يعرضه من القرص.
  Future<void> _startStreamed() async {
    if (_fetching) return;
    _fetching = true;
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/online_books/${widget.bookId}.pdf');
      final out = await PdfFetch.fetch(
        widget.url!,
        out: f,
        onProgress: (done, total, speed) {
          if (!mounted) return;
          setState(() {
            _got = done;
            _total = total;
            _speed = speed;
          });
        },
      );
      if (!mounted) return;
      if (out == null) {
        setState(() { _fetching = false; _fetchFailed = true; });
        return;
      }
      setState(() { _streamed = out; _fetching = false; });
    } catch (_) {
      if (mounted) setState(() { _fetching = false; _fetchFailed = true; });
    }
  }

  /// شريط تحميل عربي أثناء فتح الكتاب أونلاين (بالميغابايت إن عُرف الحجم).
  Widget _loadBanner(BuildContext c, int done, int? total) {
    final pct = (total != null && total > 0) ? (done / total).clamp(0.0, 1.0) : null;
    final mb = (done / (1024 * 1024)).toStringAsFixed(1);
    final all = (total != null && total > 0) ? ' من ${(total / (1024 * 1024)).toStringAsFixed(1)} م.ب' : '';
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 2.6, value: pct)),
        const SizedBox(height: 10),
        Text('يُفتح من الإنترنت… $mb$all م.ب', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        if (_rangeOk == false)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 24, right: 24),
            child: Text('الخادم لا يدعم الفتح صفحةً صفحة، فيُنزَّل الكتاب كاملًا قبل العرض.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 11, height: 1.6, color: AsfarPalette.muted)),
          ),
      ]),
    );
  }

  /// فشل الفتح: رسالة عربية قصيرة وإعادة المحاولة، بلا نص خطأ خام.
  Widget _failBanner(BuildContext c, Object e, StackTrace? st) {
    quietCatch(e);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cloud_off, size: 30, color: AsfarPalette.muted),
          const SizedBox(height: 10),
          Text('تعذّر فتح الكتاب الآن. تحقق من الاتصال بالإنترنت ثم أعد المحاولة.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          TextButton(onPressed: () => setState(() => _reload++), child: const Text('إعادة المحاولة')),
        ]),
      ),
    );
  }

  Widget _streamBanner() {
    final pct = _total > 0 ? (_got / _total).clamp(0.0, 1.0) : null;
    final got = (_got / (1024 * 1024)).toStringAsFixed(1);
    final all = (_total / (1024 * 1024)).toStringAsFixed(1);
    final left = _speed > 0 && _total > _got ? ((_total - _got) / _speed).ceil() : null;
    final speed = (_speed / (1024 * 1024)).toStringAsFixed(1);
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.6, value: pct)),
        const SizedBox(height: 12),
        Text('يُنزَّل الكتاب… $got من $all م.ب', style: TextStyle(fontSize: 12.5, color: AsfarPalette.text)),
        const SizedBox(height: 4),
        Text('$speed م.ب/ث${left != null ? ' · باقي ${left}s' : ''}', style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
      ]),
    );
  }

  Widget _viewer(bool drawing) {
    final params = PdfViewerParams(
      backgroundColor: _paneBg,
      panEnabled: !drawing,
      scaleEnabled: !drawing,
      textSelectionParams: PdfTextSelectionParams(enabled: !drawing),
      calculateInitialPageNumber: (doc, c) => widget.initialPage.clamp(1, doc.pages.length),
      onPageChanged: (n) { if (n != null) { curPage = n; widget.onPage(n); } },
      pageOverlaysBuilder: _overlay,
      loadingBannerBuilder: _loadBanner,
      errorBannerBuilder: (c, e, st, ref) => _failBanner(c, e, st),
      onGeneralTap: (c, ct, d) {
        if (d.type == PdfViewerGeneralTapType.tap && !drawing) {
          _tapBar();
        }
        return false;
      },
    );
    final streamed = _streamed;
    if (widget.online && streamed != null) {
      // الملف نزل بالتوازي: يُفتح من القرص فورًا.
      return PdfViewer.file(streamed.path, key: ValueKey('q-stream-$_reload'), controller: ctrl, params: params);
    }
    if (widget.online && _fetching && !_fetchFailed) return _streamBanner();
    if (widget.online) {
      // احتياط: range + تحميل تدريجي لو تعذّر التنزيل المتوازي.
      return PdfViewer.uri(
        Uri.parse(widget.url!),
        key: ValueKey('q-online-$_reload'),
        controller: ctrl,
        preferRangeAccess: true,
        useProgressiveLoading: true,
        params: params,
      );
    }
    return PdfViewer.file(widget.path, key: ValueKey('q-local-$_reload'), controller: ctrl, params: params);
  }

  @override
  Widget build(BuildContext context) {
    final drawing = tool.isNotEmpty;
    final showPanel = open && panel && (tool == 'pen' || tool == 'hl');
    // وضع إعادة الرسم يحتاج الملف على الجهاز، فلا يُفعَّل في الفتح أونلاين.
    final redrawOn = !widget.online && redraw != 'off' && !textMode;
    if (redrawOn) {
      _redrawSrc ??= RedrawSource(widget.path);
      if (textTotal <= 0) _openTextMode();
    }
    return Stack(children: [
      if (redrawOn && textTotal > 0)
        Positioned.fill(
          child: RedrawPager(
            source: _redrawSrc!,
            pageCount: textTotal,
            initialPage: curPage,
            faint: redraw == 'faint',
            onPageChanged: (n) { curPage = n; widget.onPage(n); },
            overlay: (p) => _HlLayer(marks[p]?.hls ?? const [], noted: notedIds),
          ),
        )
      else
      Positioned.fill(child: _viewer(drawing)),
      if (textMode) Positioned.fill(child: _textPane()),
      if (!textMode && pageBar)
        Positioned(
          top: 12, left: 0, right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8)]),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (ocrOn) IconButton(tooltip: 'تحويل لنص', onPressed: _ocrPage, icon: Icon(Icons.text_snippet_outlined, color: AsfarPalette.text)),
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
              if (!textMode && !widget.online) _roundBtn(Icon(Icons.article_outlined, size: 20, color: AsfarPalette.text), _toggleText),
              if (!textMode)
                _roundBtn(
                    Icon(
                        redraw == 'off'
                            ? Icons.text_fields
                            : redraw == 'redraw'
                                ? Icons.layers
                                : Icons.blur_on,
                        size: 20,
                        color: redraw == 'off' ? AsfarPalette.text : AsfarPalette.accent),
                    _cycleRedraw),
              if (open) ...[
                _roundBtn(Icon(Icons.undo, size: 20, color: undo.isEmpty ? AsfarPalette.muted : AsfarPalette.text), _undo, dim: undo.isEmpty),
                _roundBtn(Icon(Icons.auto_fix_normal, size: 20, color: tool == 'er' ? AsfarPalette.onAccent : AsfarPalette.text), () => setState(() { tool = tool == 'er' ? '' : 'er'; panel = false; }), on: tool == 'er'),
                _roundBtn(Icon(Icons.highlight, size: 20, color: tool == 'hl' ? AsfarPalette.onAccent : AsfarPalette.text), () => setState(() {
                  if (tool == 'hl') { panel = !panel; } else { tool = 'hl'; panel = true; }
                }), on: tool == 'hl'),
                if (!textMode)
                  _roundBtn(Icon(Icons.edit, size: 20, color: tool == 'pen' ? AsfarPalette.onAccent : AsfarPalette.text), () => setState(() {
                    if (tool == 'pen') { panel = !panel; } else { tool = 'pen'; panel = true; }
                  }), on: tool == 'pen'),
              ],
              _roundBtn(Icon(open ? Icons.close : Icons.draw, size: 20, color: AsfarPalette.accentText), () => setState(() { open = !open; if (!open) { tool = ''; panel = false; } })),
            ]),
            if (showPanel) ...[const SizedBox(width: 10), _panel()],
          ],
        ),
      ),
    ]);
  }
}
