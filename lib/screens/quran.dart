import 'church.dart' show focusExitButton;
import 'dart:async';
import 'dart:convert';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import '../core/hl_text.dart';
import '../core/nav_target.dart';
import '../core/at_insert.dart';
import '../core/reading_positions.dart';
import '../core/reminders.dart';
import '../core/verse_marks.dart';
import '../core/verse_audio.dart';
import '../core/theme.dart';
import '../data/quran_repo.dart';
import '../data/riwaya_store.dart';
import '../data/riwayat.g.dart';
import '../data/lexical.dart';
import '../data/qtafsir.g.dart';
import '../data/qtafsir_repo.dart';
import 'home.dart' show svgIcon;
import 'lexical_card.dart';
import '../core/log.dart';
import '../core/num_safe.dart';

/// Stroke icons drawn from the page's own SVG paths (24x24 box): chevrons and the focus-mode corners.
class AsfarGlyph extends StatelessWidget {
  final String kind; // right | left | down | focus
  final double size, stroke;
  final Color color;
  AsfarGlyph(this.kind, {super.key, this.size = 16, this.stroke = 1.9, Color? color}) : color = color ?? AsfarPalette.text;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size, size), painter: _GlyphPainter(kind, stroke, color));
}

class _GlyphPainter extends CustomPainter {
  final String kind;
  final double stroke;
  final Color color;
  _GlyphPainter(this.kind, this.stroke, this.color);
  @override
  void paint(Canvas c, Size sz) {
    final k = sz.width / 24;
    final p = Path();
    Offset o(double x, double y) => Offset(x * k, y * k);
    switch (kind) {
      case 'right': p..moveTo(9 * k, 18 * k)..lineTo(15 * k, 12 * k)..lineTo(9 * k, 6 * k);
      case 'left': p..moveTo(15 * k, 18 * k)..lineTo(9 * k, 12 * k)..lineTo(15 * k, 6 * k);
      case 'down': p..moveTo(6 * k, 9 * k)..lineTo(12 * k, 15 * k)..lineTo(18 * k, 9 * k);
      default:
        p..moveTo(8 * k, 3 * k)..lineTo(3 * k, 3 * k)..lineTo(3 * k, 8 * k)
          ..moveTo(16 * k, 3 * k)..lineTo(21 * k, 3 * k)..lineTo(21 * k, 8 * k)
          ..moveTo(3 * k, 16 * k)..lineTo(3 * k, 21 * k)..lineTo(8 * k, 21 * k)
          ..moveTo(21 * k, 16 * k)..lineTo(21 * k, 21 * k)..lineTo(16 * k, 21 * k)
          ..addRect(Rect.fromPoints(o(9, 9), o(15, 15)));
    }
    c.drawPath(p, Paint()..style = PaintingStyle.stroke..strokeWidth = stroke * k..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round..color = color);
  }
  @override
  bool shouldRepaint(_GlyphPainter o) => o.kind != kind || o.color != color || o.stroke != stroke;
}

class QuranScreen extends StatefulWidget {
  final VoidCallback onSourceBack;
  const QuranScreen({super.key, required this.onSourceBack});
  @override
  State<QuranScreen> createState() => _QuranScreenState();
}

class _QuranScreenState extends State<QuranScreen> {
  final repo = QuranRepo();
  List<Surah> surahs = [];
  List<String> ayahs = [];
  int surah = 1;
  bool hideTashkeel = false;
  double fontSize = 22;
  String? error;
  Riwaya? riwaya; // null = Hafs (built in)
  List<RiwayaSurah> rSurahs = [];
  String rFamily = 'AsfarQuranUnicode';
  bool loading = true;
  Map<String, String> highlights = {};
  Map<String, String> notes = {};
  bool pickingRiwaya = false, lingCheck = false, focus = false;
  static const _fsKey = 'asfar_compare_font_size_v1'; // shared with the comparison page, range 12-32 like the web

  Future<void> _loadFont() async {
    final v = (await SharedPreferences.getInstance()).getString(_fsKey);
    final n = v == null ? null : double.tryParse(v);
    if (n != null && mounted) setState(() => fontSize = n.clamp(12, 32).toDouble());
  }

  Future<void> _setFont(double v) async {
    setState(() => fontSize = v.clamp(12, 32).toDouble());
    (await SharedPreferences.getInstance()).setString(_fsKey, fontSize.round().toString());
  }

  Future<void> _pickSurah() async {
    if (surahs.isEmpty) return;
    final n = await showLightMenuAtTap<int>(context, [for (final x in surahs) ('${arabicDigits(x.number)}. ${x.name} (${arabicDigits(x.ayahCount)})', x.number)], selected: surah, search: true);
    if (n != null && n != surah) _load(n);
  }

  /// Candidates for «ربط شواهد وآيات»: the current surah plus every surah already cached on the device.
  Future<List<Map<String, String>>> _witnessCandidates(String curKey) async {
    final p = await SharedPreferences.getInstance();
    if (surahs.isEmpty) surahs = await repo.surahs();
    final out = <Map<String, String>>[];
    final seen = <String>{};
    for (var n = 1; n <= 114; n++) {
      List<String>? a;
      if (n == surah && riwaya == null) {
        a = ayahs;
      } else if (p.getString('asfar_quran_hafs_$n') != null) {
        try { a = await repo.ayahs(n); } catch (e) { quietCatch(e); }
      }
      if (a == null) continue;
      final name = surahs[n - 1].name;
      for (var i = 0; i < a.length; i++) {
        if (n == surah && i + 1 == (int.tryParse(curKey.split('|').last) ?? 0)) continue;
        final token = '[[QURAN|$n|${i + 1}|$name]]';
        if (seen.add(token)) out.add({'text': a[i], 'label': '$name ${i + 1}', 'token': token});
      }
    }
    return out;
  }

  Future<void> _verseSheet(String key, String refLabel, String ayahText, int n) async {
    if (!mounted) return;
    final sName = riwaya != null ? rSurahs[surah - 1].name : (surahs.isEmpty ? '' : surahs[surah - 1].name);
    Offset? pos;
    await showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (c, _, __) => StatefulBuilder(builder: (c, set) {
        final mq = MediaQuery.of(c);
        final w = (mq.size.width - 16).clamp(240.0, 360.0);
        final full = mq.size.height - mq.viewInsets.bottom - mq.padding.top - 16;
        final maxH = mq.size.height * .75 < full ? mq.size.height * .75 : full;
        pos ??= Offset((mq.size.width - w) / 2, mq.padding.top + 56);
        final p = Offset(pos!.dx.clamp(4.0, (mq.size.width - w - 4).clamp(4.0, 9999.0)), pos!.dy.clamp(4.0, (mq.size.height - 120).clamp(4.0, 9999.0)));
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Stack(children: [
            Positioned(
              left: p.dx, top: p.dy, width: w,
              child: Material(
                color: AsfarPalette.card, elevation: 14, borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: (maxH - p.dy + mq.padding.top).clamp(220.0, maxH)),
                  child: MediaQuery.removePadding(
                    context: c, removeTop: true, removeBottom: true,
                    child: MediaQuery(
                      data: mq.copyWith(viewInsets: EdgeInsets.zero),
                      child: QuranVersePanel(
                        noteKey: key, refLabel: refLabel, ayahText: ayahText, surahName: sName, surah: surah, ayah: n, surahs: surahs,
                        witnessCandidates: () => _witnessCandidates(key),
                        onDrag: (d) => set(() => pos = p + d),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        );
      }),
    );
    _loadMarks();
  }

  @override
  // حفظ موضع القراءة (قراره، دفعة ٢ بند ٧).
  final scroll = ScrollController();
  Timer? _posDebounce;
  late final ReadingPositionSaver _pos = ReadingPositionSaver(
    section: 'quran',
    controller: scroll,
    label: () => surahs.isEmpty ? 'القرآن الكريم' : 'سورة ${riwaya != null && rSurahs.length >= surah ? rSurahs[surah - 1].name : surahs[surah - 1].name}',
    state: () => {'s': surah, 'r': riwaya?.key ?? 'hafs'},
    anchor: () => 'سورة $surah',
  );

  void initState() {
    super.initState();
    final t = NavTarget.quranSurah;
    final rk = NavTarget.riwayaKey;
    NavTarget.clear();
    scroll.addListener(() {
      _posDebounce?.cancel();
      _posDebounce = Timer(const Duration(milliseconds: 600), _pos.saveNow);
    });
    if (t == null && rk == null) {
      _restorePos();
    } else {
      _load(t ?? 1);
    }
    _loadMarks();
    _loadFont();
    if (rk != null) _openRiwaya(rk);
  }

  /// يستعيد آخر موضع قراءة (سورة + رواية + تمرير) إلا لو جاء هدف صريح.
  Future<void> _restorePos() async {
    final r = await ReadingPositions.load('quran');
    var s = 1;
    String? rk;
    if (r != null && mounted) {
      final st = r['state'];
      if (st is Map) {
        s = asNumOrNull(st['s'])?.toInt() ?? 1;
        rk = st['r'] == 'hafs' ? null : '${st['r'] ?? ''}';
      }
    }
    if (rk != null && rk.isNotEmpty) {
      await _openRiwaya(rk);
      if (riwaya == null) {
        await _load(s);
        return;
      }
      await _load(s);
    } else {
      await _load(s);
    }
    _pos.restore();
  }

  @override
  void dispose() {
    _posDebounce?.cancel();
    _pos.dispose();
    scroll.dispose();
    super.dispose();
  }

  /// Opens a downloaded riwaya straight from the القراءات downloads tab (the page's «قراءة» button).
  Future<void> _openRiwaya(String key) async {
    Riwaya? r;
    for (final e in riwayat) { if (e.key == key) { r = e; break; } }
    if (r == null) return;
    setState(() => loading = true);
    try {
      final o = await RiwayaStore.open(r);
      rFamily = o.$1;
      rSurahs = o.$2;
      riwaya = r;
      _load(surah);
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر جلب الرواية عبر الإنترنت. تحقق من الاتصال أو نزّلها من التنزيلات.'; });
    }
  }

  Future<void> _loadMarks() async {
    final h = await VerseMarks.highlights();
    final n = await VerseMarks.notes();
    if (mounted) setState(() { highlights = h; notes = n; });
  }

  Future<void> _load(int n) async {
    setState(() { loading = true; error = null; surah = n; });
    try {
      if (surahs.isEmpty) surahs = await repo.surahs();
      if (riwaya != null) {
        final rs = rSurahs[n - 1];
        final a = [for (final x in rs.ayahs) if (x.$1 > 0) x.$2];
        if (!mounted) return;
        setState(() { ayahs = a; loading = false; });
        _pos.saveNow();
        Reminders.setLastReading('سورة ${rs.name}');
        return;
      }
      final a = await repo.ayahs(n);
      if (!mounted) return;
      setState(() { ayahs = a; loading = false; });
      _pos.saveNow();
      Reminders.setLastReading('سورة ${surahs[n - 1].name}');
    } catch (e) {
      if (!mounted) return;
      setState(() { error = 'تعذر تحميل السورة. تحقق من الاتصال ثم أعد المحاولة.'; loading = false; });
    }
  }

  Future<void> _choose(Object choice) async {
    setState(() => pickingRiwaya = false);
    if (choice == 'hafs') {
      setState(() { riwaya = null; rFamily = 'AsfarQuranUnicode'; });
    } else {
      final r = choice as Riwaya;
      setState(() => loading = true);
      try {
        final o = await RiwayaStore.open(r);
        rFamily = o.$1;
        rSurahs = o.$2;
        riwaya = r;
      } catch (_) {
        if (!mounted) return;
        setState(() { loading = false; error = 'تعذر جلب الرواية عبر الإنترنت. تحقق من الاتصال أو نزّلها من التنزيلات.'; });
        return;
      }
    }
    _load(surah);
  }

  Widget _riwayaItem(String t, bool sel, VoidCallback f) => GestureDetector(
        onTap: f,
        behavior: HitTestBehavior.opaque,
        child: Container(
          height: 38, margin: const EdgeInsets.only(bottom: 0), padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: sel ? AsfarPalette.accent.withOpacity(.14) : null, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: sel ? FontWeight.w700 : FontWeight.w500, color: sel ? AsfarPalette.accentText : AsfarPalette.text))),
            if (sel)  Icon(Icons.check, size: 18, color: AsfarPalette.accentText),
          ]),
        ),
      );

  Widget _pill(String t, {VoidCallback? onTap, double? w}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: w, height: 36, alignment: Alignment.center,
          padding: EdgeInsets.zero,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style:  TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        ),
      );

  Widget _round(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 32, height: 32, alignment: Alignment.center,
          decoration:  BoxDecoration(color: AsfarPalette.card, shape: BoxShape.circle),
          child: Text(t, style:  TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cur = surahs.isEmpty ? null : surahs[surah - 1];
    final spans = <InlineSpan>[];
    for (var i = 0; i < ayahs.length; i++) {
      var t = ayahs[i];
      if (hideTashkeel) t = stripTashkeel(t);
      final noteKey = 'quran|$surah|${riwaya?.key ?? 0}|${i + 1}';
      final hi = highlights[noteKey];
      final refLabel = 'سورة ${riwaya != null ? rSurahs[surah - 1].name : (surahs.isEmpty ? '' : surahs[surah - 1].name)} : ${i + 1}';
      final base = TextStyle(fontFamily: rFamily, fontSize: asfarBody(fontSize), height: 2.4, color: AsfarPalette.text);
      if (lingCheck) {
        // وضع الفحص اللغوي: كل كلمة قابلة للنقر وتفتح البطاقة اللغوية (مثل asfar20 في الموقع).
        final toks = LexicalService.tokens(t);
        var pos = 0;
        for (var wi = 0; wi < toks.length; wi++) {
          final m = toks[wi];
          if (m.start > pos) spans.add(TextSpan(text: t.substring(pos, m.start), style: base));
          final w = m[0]!;
          spans.add(TextSpan(
              text: w,
              style: base.copyWith(backgroundColor: hi != null ? VerseMarks.colors[hi] : null),
              recognizer: TapGestureRecognizer()
                ..onTap = () => showLexicalInspect(
                      context,
                      word: w,
                      language: 'ar',
                      label: refLabel,
                      contextText: t,
                      section: 'quran',
                      surah: surah,
                      verse: i + 1,
                      fullText: t,
                      wordIndex: wi,
                    )));
          pos = m.end;
        }
        if (pos < t.length) spans.add(TextSpan(text: t.substring(pos), style: base));
        spans.add(TextSpan(text: ' ', style: base));
      } else {
        spans.add(TextSpan(text: '$t ', style: base.copyWith(backgroundColor: hi != null ? VerseMarks.colors[hi] : null)));
      }
      // The page's number button has 2px side padding and the verse span 1.76px; the gap between spans is a normal space.
      final hiBg = hi != null ? VerseMarks.colors[hi] : null;
      // الفراغات حول رقم الآية نصوص بنفس خلفية التمييز (لا عناصر WidgetSpan) فلا تظهر فجوات في التظليل.
      spans.add(TextSpan(text: '\u200A', style: base.copyWith(backgroundColor: hiBg, letterSpacing: 1)));
      final noted = (notes[noteKey] ?? '').isNotEmpty;
      spans.add(TextSpan(
          text: '﴿${arabicDigits(i + 1)}﴾',
          style: TextStyle(fontFamily: 'AsfarQuranUnicode', fontSize: asfarBody(fontSize * .78), height: 2.4 / .78, color: noted ? VerseMarks.noteIndicator(AsfarPalette.accent) : AsfarPalette.accent, fontWeight: noted ? FontWeight.w800 : FontWeight.w400, backgroundColor: hiBg),
          recognizer: TapGestureRecognizer()..onTap = () => _verseSheet(noteKey, refLabel, t, i + 1)));
      spans.add(TextSpan(text: '\u200A', style: base.copyWith(backgroundColor: hiBg, letterSpacing: 2.5)));
      spans.add(TextSpan(text: ' ', style: base));
    }
    return Stack(children: [
    ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      SizedBox(
        height: 36,
        child: Row(children: [
          GestureDetector(
            onTap: widget.onSourceBack,
            child: Container(
              width: 135, height: 36,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                 Text('اختيار المصدر', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                 SizedBox(width: 8),
                svgIcon('back', AsfarPalette.text, 16),
              ]),
            ),
          ),
           Text('القرآن الكريم', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
       SizedBox(height: 14),
      if (!focus) Container(
        padding:  EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          // الرواية والسورة جنب بعض (قراره، دفعة ٢ بند ٢) — وألوان الرواية من المظهر (بند ١).
          SizedBox(
            height: 44,
            child: Row(children: [
              Expanded(flex: 3, child: GestureDetector(
                onTap: () => setState(() => pickingRiwaya = !pickingRiwaya),
                behavior: HitTestBehavior.opaque,
                child: Container(
                  height: 44, padding:  const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
                  child: Row(children: [
                    Expanded(child: Text('الرواية: ${riwaya?.name ?? 'حفص'}', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style:  TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                    AsfarGlyph('down', size: 13, stroke: 2.4, color: const Color(0xFF8A909A)),
                  ]),
                ),
              )),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: GestureDetector(onTap: _pickSurah, child: Container(
                height: 44, padding:  const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text(cur == null ? '' : '${arabicDigits(cur.number)}. ${cur.name} (${arabicDigits(cur.ayahCount)})', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style:  TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
                  AsfarGlyph('down', size: 13, stroke: 2.4, color: const Color(0xFF8A909A)),
                ]),
              ))),
            ]),
          ),
           const SizedBox(height: 10),
          // باقي الأزرار في سطر واحد مصغّر، وحذف جملة «حجم الخط» (قراره، دفعة ٢ بند ٢).
          SizedBox(
            height: 38,
            child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Row(mainAxisSize: MainAxisSize.min, children: [
              _pill(hideTashkeel ? 'إظهار التشكيل' : 'إخفاء التشكيل', w: 108, onTap: () => setState(() => hideTashkeel = !hideTashkeel)),
               const SizedBox(width: 8),
              GestureDetector(
                onTap: () => setState(() => lingCheck = !lingCheck),
                child: Container(
                  width: 88, height: 36, alignment: Alignment.center,
                  decoration: BoxDecoration(color: lingCheck ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text(lingCheck ? 'إيقاف الفحص' : 'فحص لغوي', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: lingCheck ? AsfarPalette.onAccent : AsfarPalette.text)),
                ),
              ),
               const SizedBox(width: 8),
              Container(
                height: 38, padding:  const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Row(children: [
                   const SizedBox(width: 4),
                  _round('−', () => _setFont(fontSize - 1)),
                  SizedBox(width: 26, child: Center(child: Text(arabicDigits(fontSize.round()), style:  TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)))),
                  _round('＋', () => _setFont(fontSize + 1)),
                ]),
              ),
               const SizedBox(width: 8),
              GestureDetector(
                onTap: () => setState(() => focus = true),
                child: Container(width: 38, height: 38, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: AsfarGlyph('focus', size: 20, stroke: 1.8)),
              ),
            ])),
          ),
        ]),
      ),
      if (pickingRiwaya)
        Container(
          padding:  EdgeInsets.all(6),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(children: [
            _riwayaItem('حفص عن عاصم (المدمجة)', riwaya == null, () => _choose('hafs')),
            for (final r in riwayat) _riwayaItem('${r.name} عن ${r.qari} (عبر الإنترنت)', riwaya?.key == r.key, () => _choose(r)),
          ]),
        ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: lingCheck ? AsfarPalette.accent : AsfarPalette.border, style: BorderStyle.solid)),
        child: Column(children: [
          if (loading)  Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: AsfarPalette.accent)),
          if (error != null) Padding(padding: const EdgeInsets.all(24), child: Text(error!, style:  TextStyle(color: AsfarPalette.muted))),
          if (!loading && error == null) HlText(spans: spans, align: TextAlign.justify),
          if (!focus) const SizedBox(height: 20),
          if (!focus) Row(children: [
            Expanded(child: _navBtn('السورة السابقة', surah > 1 ? () => _load(surah - 1) : null, prev: true)),
            const SizedBox(width: 6),
            Expanded(child: _navBtn('السورة التالية', surah < 114 ? () => _load(surah + 1) : null)),
          ]),
        ]),
      ),
    ]),
    if (focus)
      Positioned(top: MediaQuery.paddingOf(context).top + 10, left: 12, child: focusExitButton(context, () => setState(() => focus = false))),
    if (lingCheck)
      Positioned(left: 14, right: 14, bottom: 14, child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
        child:  Text('انقر كلمة لفحصها. التمييز وتحديد الفقرات يتوقفان مؤقتًا حتى إيقاف الفحص.', style: TextStyle(fontSize: 13, color: AsfarPalette.text, height: 1.5)),
      )),
    ]);
  }

  Widget _navBtn(String t, VoidCallback? f, {bool prev = false}) {
    final col = f == null ? AsfarPalette.muted : AsfarPalette.text;
    final txt = Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: col));
    final ico = AsfarGlyph(prev ? 'right' : 'left', size: 16, color: col);
    return GestureDetector(
      onTap: f,
      child: Container(
        height: 40, alignment: Alignment.center,
        decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: prev ? [ico, const SizedBox(width: 6), txt] : [txt, const SizedBox(width: 6), ico]),
      ),
    );
  }
}
const Map<String, List<String>> kNoteTopicCatalog = {
  'الله وصفاته': ['الله', 'الرب', 'الإله', 'القدير', 'الرحمن', 'الرحيم', 'القداسة', 'المجد'],
  'الخلق والطبيعة': ['خلق', 'السماوات', 'الأرض', 'البدء', 'النور', 'البحر', 'الشجر', 'الحيوان'],
  'الملائكة والأرواح': ['ملاك', 'ملائكة', 'ملاك الرب', 'روح', 'أرواح', 'كاروبيم', 'سيرافيم'],
  'الوحي والنبوة': ['نبي', 'أنبياء', 'نبوة', 'رؤيا', 'وحي', 'قال الرب', 'هكذا يقول الرب'],
  'العهود والمواثيق': ['عهد', 'ميثاق', 'وعد', 'وعدت', 'قسم', 'أقسم', 'علامة العهد'],
  'الشريعة والوصايا': ['شريعة', 'وصية', 'وصايا', 'ناموس', 'أحكام', 'فرائض', 'أوصى'],
  'العبادة والطقوس': ['عبادة', 'صلاة', 'صلوا', 'يصلي', 'سجود', 'ذبيحة', 'صوم', 'ترنيم'],
  'الهيكل والمقدسات': ['هيكل', 'مقدس', 'قدس', 'مذبح', 'تابوت', 'خيمة الاجتماع', 'بيت الرب'],
  'الكهنوت والخدمة': ['كاهن', 'كهنة', 'كهنوت', 'لاوي', 'خدمة', 'خادم', 'رئيس الكهنة'],
  'الخطيئة والشر': ['خطيئة', 'خطايا', 'شر', 'إثم', 'فساد', 'معصية', 'ذنب'],
  'التوبة والخلاص': ['توبة', 'تاب', 'توبوا', 'غفر', 'مغفرة', 'خلاص', 'مخلص', 'نجاة'],
  'الإيمان والأعمال': ['إيمان', 'آمن', 'يؤمن', 'مؤمن', 'أعمال', 'بر', 'ثقة'],
  'المسيح والرسالة': ['المسيح', 'يسوع', 'ابن الإنسان', 'ابن الله', 'رسول', 'رسالة', 'إنجيل'],
  'الحكمة والأمثال': ['حكمة', 'حكيم', 'أمثال', 'مثل', 'فهم', 'عقل', 'معرفة'],
  'الأسرة والزواج': ['زواج', 'زوج', 'زوجة', 'أب', 'أم', 'أولاد', 'أبناء', 'أسرة'],
  'المرأة ومكانتها': ['امرأة', 'نساء', 'زوجة', 'ابنة', 'أم', 'أرملة', 'عذراء'],
  'المجتمع والعدالة': ['عدل', 'عدالة', 'فقير', 'مساكين', 'يتيم', 'غريب', 'ظلم', 'إنصاف'],
  'الملوك والسلطة': ['ملك', 'ملوك', 'مملكة', 'عرش', 'سلطان', 'حاكم', 'رئيس'],
  'الحرب والسلام': ['حرب', 'قتال', 'سلام', 'سلامًا', 'سيف', 'عدو', 'صلح'],
  'الموت والآخرة': ['موت', 'مات', 'قيامة', 'قبر', 'حياة أبدية', 'آخرة', 'دينونة', 'سماء'],
  'الأخلاق والفضائل': ['أخلاق', 'فضيلة', 'فضائل', 'خلق', 'تواضع', 'كرم', 'عفة'],
  'الصلاة والدعاء': ['دعاء', 'ادع', 'صلاة', 'تضرع', 'ابتهال', 'سجود'],
  'الصيام والزكاة والصدقة': ['صيام', 'صوم', 'زكاة', 'صدقة', 'عشور', 'إحسان', 'فقراء'],
  'العلم والتعلم': ['علم', 'تعلم', 'معرفة', 'عقل', 'فهم', 'تفقه'],
  'الصبر والابتلاء': ['صبر', 'ابتلاء', 'بلاء', 'محنة', 'احتمال', 'تجربة'],
  'الرحمة والتسامح': ['رحمة', 'رحيم', 'تسامح', 'غفران', 'عفو', 'رأفة'],
  'الأنبياء والرسل': ['نبي', 'رسول', 'رسل', 'أنبياء', 'مرسل'],
  'الشكر والنعمة': ['شكر', 'نعمة', 'حمد', 'تسبيح', 'امتنان'],
  'الأمانة والصدق': ['أمانة', 'صدق', 'كذب', 'وفاء', 'غش', 'شهادة'],
  'الإخلاص والنية': ['إخلاص', 'نية', 'رياء', 'قلب', 'خلوص'],
};

// ───────────────────────── لوحة الآية القرآنية (verse-action-popover) ─────────────────────────

const _kMetaKey = 'asfar_notes_meta_v45';
const _kTopicsKey = 'asfar_verse_note_topics_v1';
const _kCustomTopicsKey = 'asfar_custom_note_topics_v1';
const _kDatesKey = 'asfar_verse_note_dates_v1';

const _templates = <List<String>>[
  ['اقتباس', '> نص الشاهد\n'],
  ['قائمة', '\n• فكرة\n• فكرة\n'],
  ['تمييز', '==مصطلح=='],
  ['فاصل', '\n────────\n'],
  ['مقارنة ترجمات', '\nالترجمة الأولى:\nالترجمة الثانية:\nأوجه الاتفاق:\nأوجه الاختلاف:\n'],
  ['ملحوظة لغوية', '\nالمصطلح:\nالجذر/المعنى:\nالشاهد المعجمي:\nالنتيجة:\n'],
  ['شاهد وإشكال ورد', '\nنص الشاهد:\nالملاحظة/الإشكال:\nالرد/الاعتراض:\nالمرجع المقابل:\n'],
  ['ملخص فكرة', '\nالفكرة:\nالأدلة:\nالخلاصة:\n'],
];

/// كتالوج التفاسير الثمانية والعشرون كما في الموقع (qtafsir.g.dart) ومنها أسباب النزول OpenITI.
final _tafsirCatalog = [for (final b in qTafsirBooks) [b.$1, b.$2, b.$3]];
final Map<String, List<List<String>>> _tafsirMem = {};

String _normAr(String s) => stripTashkeel(s)
    .toLowerCase()
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه');


class _PanelMeta {
  Map<String, dynamic> drafts = {}, history = {}, topics = {}, groups = {};
  _PanelMeta();
  _PanelMeta.from(Map<String, dynamic> j) {
    drafts = Map<String, dynamic>.from(j['drafts'] ?? {});
    history = Map<String, dynamic>.from(j['history'] ?? {});
    topics = Map<String, dynamic>.from(j['topics'] ?? {});
    groups = Map<String, dynamic>.from(j['groups'] ?? {});
  }
  Map<String, dynamic> toJson() => {'drafts': drafts, 'history': history, 'topics': topics, 'groups': groups};
}

class QuranVersePanel extends StatefulWidget {
  final String noteKey, refLabel, ayahText, surahName;
  final int surah, ayah;
  final Future<List<Map<String, String>>> Function() witnessCandidates;
  final List<Surah> surahs;
  final void Function(Offset delta)? onDrag;
  const QuranVersePanel({super.key, this.onDrag, required this.noteKey, required this.refLabel, required this.ayahText, required this.surahName, required this.surah, required this.ayah, required this.witnessCandidates, required this.surahs});
  @override
  State<QuranVersePanel> createState() => _QuranVersePanelState();
}

class _QuranVersePanelState extends State<QuranVersePanel> {
  final ctl = RichNoteController();
  _PanelMeta meta = _PanelMeta();
  Map<String, String> notes = {}, highlights = {}, topics = {};
  List<String> custom = [];
  String status = '', savedText = '';
  bool editing = true, topicOpen = false, templatesOpen = false, ready = false;
  /// القارئ المختار للتلاوة: مرتل افتراضيًا، ويُبدَّل من ضغطة طويلة على زر واحد.
  bool mujawwad = false;
  final newTopic = TextEditingController();
  Timer? _timer;
  bool dirty = false;

  String get k => widget.noteKey;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final p = await SharedPreferences.getInstance();
    try { meta = _PanelMeta.from(Map<String, dynamic>.from(jsonDecode(p.getString(_kMetaKey) ?? '{}'))); } catch (e) { quietCatch(e); }
    try { topics = Map<String, String>.from(jsonDecode(p.getString(_kTopicsKey) ?? '{}')); } catch (e) { quietCatch(e); }
    try { custom = List<String>.from(jsonDecode(p.getString(_kCustomTopicsKey) ?? '[]')); } catch (e) { quietCatch(e); }
    notes = await VerseMarks.notes();
    highlights = await VerseMarks.highlights();
    savedText = notes[k] ?? '';
    var text = savedText;
    final d = meta.drafts[k];
    if (d is Map && d['text'] != null && d['text'] != savedText) {
      text = d['text'] as String;
      status = 'استُعيدت المسودة المحفوظة';
    } else {
      status = 'محفوظ';
    }
    ctl.text = text;
    editing = text.isEmpty || text != savedText;
    if (mounted) setState(() => ready = true);
  }

  @override
  void dispose() {
    _flushDraft();
    _timer?.cancel();
    ctl.dispose();
    newTopic.dispose();
    super.dispose();
  }

  Future<void> _putMeta() async => (await SharedPreferences.getInstance()).setString(_kMetaKey, jsonEncode(meta.toJson()));

  void _flushDraft() {
    _timer?.cancel();
    if (!dirty) return;
    dirty = false;
    meta.drafts[k] = {'text': ctl.text, 'at': DateTime.now().millisecondsSinceEpoch};
    _putMeta();
  }

  void _onInput(String _) {
    dirty = true;
    setState(() => status = 'جارٍ حفظ المسودة…');
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), () {
      _flushDraft();
      if (mounted) setState(() => status = 'المسودة محفوظة محليًا');
    });
  }

  List<String> get _tags {
    final t = meta.topics[k];
    if (t is List) return List<String>.from(t);
    final one = topics[k];
    return one == null || one.isEmpty ? [] : [one];
  }

  void _remember(String ref, String old) {
    final list = List<dynamic>.from(meta.history[ref] ?? []);
    if (list.isEmpty || list.last['text'] != old) list.add({'text': old, 'at': DateTime.now().millisecondsSinceEpoch});
    meta.history[ref] = list.length > 8 ? list.sublist(list.length - 8) : list;
  }

  Future<void> _commit() async {
    final text = ctl.text.trim();
    final p = await SharedPreferences.getInstance();
    final linked = List<String>.from(meta.groups[k] ?? [k]);
    _remember(k, savedText);
    for (final r in linked.where((r) => r != k)) _remember(r, notes[r] ?? '');
    final dates = <String, dynamic>{};
    try { dates.addAll(Map<String, dynamic>.from(jsonDecode(p.getString(_kDatesKey) ?? '{}'))); } catch (e) { quietCatch(e); }
    final tags = _tags;
    for (final r in linked) {
      await VerseMarks.setNote(r, text.isEmpty ? null : text);
      if (text.isEmpty) { dates.remove(r); } else { dates[r] = DateTime.now().millisecondsSinceEpoch; }
      meta.topics[r] = tags;
      if (tags.isNotEmpty) { topics[r] = tags.first; } else { topics.remove(r); }
    }
    await p.setString(_kDatesKey, jsonEncode(dates));
    await p.setString(_kTopicsKey, jsonEncode(topics));
    meta.drafts.remove(k);
    dirty = false;
    await _putMeta();
    if (mounted) Navigator.pop(context, true);
  }

  /// تلاوة الآية بالبث من مضيفي مؤسسة القرآن، والنسب يظهر في سطر الحالة.
  Future<void> _recite({bool? mujawwad}) async {
    final mj = mujawwad ?? this.mujawwad;
    await VerseAudio.instance.playQuranAyah(widget.surah, widget.ayah, mujawwad: mj);
    final st = VerseAudio.instance.state.value;
    if (!mounted) return;
    setState(() => status = st.error ?? '${st.credit} — ${mj ? 'مجود' : 'مرتل'}');
  }

  /// زر التلاوة الوحيد: بنفس شكل زر «صوت الإصحاح» في الكتاب المقدس (حبة inset،
  /// أيقونة سماعة ١٥ ونص ١٢). الضغطة الطويلة تبدّل القارئ، فلا يظهر زر ثانٍ للآية.
  Widget _audioBtn() => Semantics(
        button: true,
        label: 'تلاوة الآية',
        child: GestureDetector(
          onTap: () => _recite(),
          onLongPress: _pickReciter,
          child: Container(
            constraints: const BoxConstraints(minHeight: 32),
            margin: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.headphones_outlined, size: 15, color: AsfarPalette.text),
              const SizedBox(width: 5),
              Text('تلاوة الآية', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
            ]),
          ),
        ),
      );

  /// اختيار القارئ من ضغطة طويلة: قائمة التطبيق الخفيفة نفسها، لا قائمة نظام.
  Future<void> _pickReciter() async {
    final v = await showLightMenuAtTap<bool>(
      context,
      [('مرتل — عبد الباسط عبد الصمد', false), ('مجود — عبد الباسط عبد الصمد', true)],
      selected: mujawwad,
      width: 240,
    );
    if (v == null || !mounted) return;
    setState(() => mujawwad = v);
    _recite();
  }

  Widget _ic(IconData i, String tip, VoidCallback f, {bool on = false, bool accent = false}) => Tooltip(
        message: tip,
        child: Semantics(
          button: true, label: tip,
          child: GestureDetector(
            onTap: f,
            child: Container(
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              margin: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
              decoration: BoxDecoration(color: accent || on ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
              child: Icon(i, size: 18, color: accent || on ? AsfarPalette.onAccent : AsfarPalette.text),
            ),
          ),
        ),
      );

  Widget _btn(String t, VoidCallback f, {bool accent = false}) => GestureDetector(
        onTap: f,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          margin: const EdgeInsetsDirectional.only(end: 6, bottom: 6),
          decoration: BoxDecoration(color: accent ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
          child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: accent ? AsfarPalette.onAccent : AsfarPalette.text)),
        ),
      );

  Future<T?> _dialog<T>(String title, Widget Function(BuildContext, StateSetter) body) => showDialog<T>(
        context: context,
        builder: (c) => Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog(
            backgroundColor: AsfarPalette.card,
            insetPadding: const EdgeInsets.all(14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: StatefulBuilder(builder: (c, set) => ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .82),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const SizedBox(height: 10),
                  body(c, set),
                  const SizedBox(height: 8),
                  _btn('إغلاق', () => Navigator.pop(c)),
                ]),
              ),
            )),
          ),
        ),
      );

  void _insert(String text) {
    ctl.insertRaw(text);
    setState(() { editing = true; templatesOpen = false; });
    _onInput(ctl.text);
  }

  Future<void> _setColor(String name) async {
    final cur = highlights[k];
    final next = cur == name ? null : name;
    await VerseMarks.setHighlight(k, next);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: '${_refLine()}\n${ctl.text}'));
    if (mounted) setState(() => status = 'تم النسخ');
  }

  String _refLine() => 'القرآن الكريم · ${widget.surahName}:${widget.ayah} · النص القرآني';

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('تأكيد', style: TextStyle(color: AsfarPalette.text, fontSize: 15, fontWeight: FontWeight.w700)),
          content: Text('حذف الملاحظة؟ آخر نسخة ستظل في سجل التعديلات.', style: TextStyle(color: AsfarPalette.text, fontSize: 13.5)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text('إلغاء', style: TextStyle(color: AsfarPalette.muted))),
            TextButton(onPressed: () => Navigator.pop(c, true), child: Text('متابعة', style: TextStyle(color: AsfarPalette.accentText))),
          ],
        ),
      ),
    );
    if (ok == true) { ctl.text = ''; await _commit(); }
  }

  String _fmt(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int x) => arabicDigits(x).padLeft(2, '٠');
    return '${arabicDigits(d.year)}/${two(d.month)}/${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _history() => _dialog('آخر 8 تعديلات', (c, set) {
        final items = List<dynamic>.from(meta.history[k] ?? []).reversed.toList();
        if (items.isEmpty) return Text('لا توجد تعديلات سابقة.', style: TextStyle(color: AsfarPalette.muted, fontSize: 13));
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final it in items)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_fmt(asInt(it['at'])), style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
                const SizedBox(height: 4),
                Text((it['text'] as String).isEmpty ? 'ملاحظة فارغة' : it['text'] as String, style: TextStyle(fontSize: 13, color: AsfarPalette.text, height: 1.6)),
                const SizedBox(height: 6),
                _btn('استعادة', () {
                  ctl.text = it['text'] as String;
                  setState(() { editing = true; });
                  _onInput(ctl.text);
                  _flushDraft();
                  Navigator.pop(c);
                }),
              ]),
            ),
        ]);
      });

  bool _validRef(String x) {
    final p = x.split('|');
    if (p.length < 4) return false;
    final v = p[0];
    if (v == 'quran') {
      final b = int.tryParse(p[1]), n = int.tryParse(p[3]);
      return b != null && b >= 1 && b <= 114 && n != null && n >= 1;
    }
    if (v == 'jewish' || v == 'church') return true;
    return RegExp(r'^[A-Za-z0-9_\-]+$').hasMatch(v);
  }

  Future<void> _link() {
    final a = TextEditingController(text: List<String>.from(meta.groups[k] ?? [k]).join('\n'));
    var label = 'مفتاح كل موضع في سطر، بنفس الصيغة أدناه. مفاتيح اليهودي والكنسي تُنسخ كاملة من مركز النوتات. التعديلات التالية تُحفظ لكل المواضع المرتبطة.';
    return _dialog('ربط نفس النوتة بمواضع أخرى', (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.6)),
          const SizedBox(height: 8),
          TextField(controller: a, maxLines: 5, style: TextStyle(color: AsfarPalette.text, fontSize: 13), textDirection: TextDirection.ltr),
          const SizedBox(height: 8),
          _btn('حفظ الروابط', () async {
            final refs = <String>{k, ...a.text.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty)}.toList();
            if (refs.any((x) => !_validRef(x))) { set(() => label = 'مرجع غير صالح. استخدم مفتاحًا كاملًا.'); return; }
            if (refs.any((x) => x != k && (notes[x] ?? '').isNotEmpty && notes[x] != ctl.text.trim())) {
              set(() => label = 'هناك نوتة مختلفة في موضع مختار. لن نستبدلها. اختر موضعًا فارغًا أو نسخة مطابقة.');
              return;
            }
            for (final x in refs) { meta.groups[x] = refs; }
            await _putMeta();
            if (c.mounted) Navigator.pop(c);
            await _commit();
          }, accent: true),
        ]));
  }

  Future<void> _witnesses() {
    final q = TextEditingController();
    String topic = '';
    String hint = 'جارٍ تجهيز الشواهد من النصوص المحفوظة…';
    List<Map<String, String>> cands = [];
    final selected = <String, Map<String, String>>{};
    var started = false;
    final terms = _normAr(widget.ayahText).split(RegExp(r'\s+')).map((x) => x.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '')).where((x) => x.length > 3 && !const {'الذين', 'الذي', 'كانت', 'وكان', 'الله', 'عليه', 'اليه', 'فقال', 'وقال'}.contains(x)).toList();
    List<String> words(String v) => _normAr(v).split(RegExp(r'[^\p{L}]+', unicode: true)).where((w) => w.isNotEmpty).map((w) => w.replaceFirst(RegExp(r'^[وف](?=ال)'), '').replaceFirst(RegExp('^ال'), '')).toList();
    int score(Map<String, String> x) {
      if (topic.isEmpty) return terms.fold(0, (n, t) => n + (_normAr(x['text']!).contains(t) ? 1 : 0));
      final tokens = words(x['text']!).toSet();
      return (kNoteTopicCatalog[topic] ?? []).fold(0, (n, t) => n + (words(t).every(tokens.contains) ? 1 : 0));
    }
    return _dialog('ربط الشواهد والآيات', (c, set) {
      if (!started) {
        started = true;
        widget.witnessCandidates().then((r) {
          cands = r;
          hint = 'اختر موضوعًا للتصفية بمفردات فهرس الموضوعات، أو استخدم اشتراك الألفاظ. هذه مطابقة آلية بقواعد معلنة وليست إحالات موثقة. عدد المرشحين: ${arabicDigits(r.length)}. يُعرض أول ١٠٠ مطابق.';
          if (c.mounted) set(() {});
        }).catchError((e) {
          hint = 'تعذر تحميل بعض الشواهد: $e';
          if (c.mounted) set(() {});
        });
      }
      final nq = _normAr(q.text);
      final shown = [for (final x in cands) if ((nq.isEmpty || _normAr('${x['text']} ${x['label']}').contains(nq))) (x, score(x))]
          .where((e) => topic.isEmpty || e.$2 > 0).toList()
        ..sort((a, b) => b.$2.compareTo(a.$2));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LightDropdown<String>(
          isExpanded: true, value: topic, dropdownColor: AsfarPalette.card,
          style: TextStyle(color: AsfarPalette.text, fontSize: 13),
          items: [
            const DropdownMenuItem(value: '', child: Text('كل الشواهد، مرتبة باشتراك الألفاظ')),
            for (final t in kNoteTopicCatalog.keys) DropdownMenuItem(value: t, child: Text(t)),
          ],
          onChanged: (v) => set(() => topic = v ?? ''),
        ),
        TextField(controller: q, onChanged: (_) => set(() {}), style: TextStyle(color: AsfarPalette.text, fontSize: 13), decoration: const InputDecoration(hintText: 'بحث في نص الشاهد أو مرجعه')),
        const SizedBox(height: 6),
        Text(hint, style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.6)),
        const SizedBox(height: 6),
        if (shown.isEmpty && !hint.startsWith('جارٍ')) Text('لا توجد نتائج مطابقة. اكتب كلمة من الشاهد أو مرجعه.', style: TextStyle(color: AsfarPalette.muted, fontSize: 13)),
        for (final e in shown.take(100))
          CheckboxListTile(
            dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
            value: selected.containsKey(e.$1['token']),
            onChanged: (v) => set(() { if (v == true) { selected[e.$1['token']!] = e.$1; } else { selected.remove(e.$1['token']); } }),
            title: Text('${e.$1['label']}\n${e.$1['text']}', style: TextStyle(fontSize: 13, color: AsfarPalette.text, height: 1.6)),
          ),
        const SizedBox(height: 6),
        _btn('إدراج الشواهد المحددة', () {
          if (selected.isEmpty) { set(() => hint = 'حدد شاهدًا واحدًا على الأقل من القائمة أولًا.'); return; }
          final add = selected.values.map((x) => '${x['token']}\n${x['text']}').join('\n\n');
          Navigator.pop(c);
          _insert((ctl.text.isEmpty ? '' : '\n\n') + add);
        }, accent: true),
      ]);
    });
  }

  Future<void> _tafsir() {
    var slug = 'ar-tafsir-ibn-kathir';
    var s = widget.surah, a = widget.ayah;
    String body = 'جارٍ التحميل...', note = '';
    var loadId = 0;
    int count(int sn) => widget.surahs.isEmpty ? 286 : widget.surahs[sn - 1].ayahCount;
    return showDialog(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog.fullscreen(
          backgroundColor: AsfarPalette.bg,
          child: StatefulBuilder(builder: (c, set) {
            Future<void> load() async {
              final my = ++loadId;
              set(() { body = 'جارٍ التحميل...'; note = ''; });
              try {
                final rows = await _tafsirSurah(slug, s);
                if (my != loadId) return;
                var hit = rows.where((r) => r[0] == '$a' && r[1].trim().isNotEmpty).toList();
                if (hit.isNotEmpty) {
                  set(() { body = hit.first[1]; note = ''; });
                } else if (slug.startsWith('qe:')) {
                  set(() { body = 'لا يوجد تعليق على هذه الآية في هذا الكتاب.'; });
                } else {
                  List<String>? prev;
                  for (final r in rows) { if ((int.tryParse(r[0]) ?? 0) < a && r[1].trim().isNotEmpty) prev = r; }
                  set(() {
                    body = prev?[1] ?? 'لا يوجد تعليق على هذه الآية في هذا الكتاب.';
                    note = prev == null ? '' : 'هذا التعليق مشترك مع الآية ${prev[0]} (المصدر يجمع عدة آيات في تعليق واحد).';
                  });
                }
              } catch (e) {
                if (my == loadId) set(() => body = 'تعذر التحميل: ${e.toString().replaceFirst('Exception: ', '')} (يحتاج إنترنت أول مرة لكل سورة).');
              }
            }
            if (loadId == 0) Future.microtask(load);
            Widget card(Widget w) => Container(
                  width: double.infinity, margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
                  child: w,
                );
            return SafeArea(
              child: ListView(padding: const EdgeInsets.all(12), children: [
                Align(alignment: AlignmentDirectional.centerStart, child: _btn('← اختيار المصدر', () => Navigator.pop(c))),
                card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  LightDropdown<String>(
                    isExpanded: true, value: slug, dropdownColor: AsfarPalette.card,
                    style: TextStyle(color: AsfarPalette.text, fontSize: 13.5, fontWeight: FontWeight.w700),
                    items: [for (final t in _tafsirCatalog) DropdownMenuItem(value: t[0], child: Text('${t[1]} · ${t[2]}', overflow: TextOverflow.ellipsis))],
                    onChanged: (v) { if (v != null) { slug = v; load(); } },
                  ),
                  Row(children: [
                    Expanded(child: LightDropdown<int>(
                      isExpanded: true, value: s, dropdownColor: AsfarPalette.card, style: TextStyle(color: AsfarPalette.text, fontSize: 13),
                      items: [for (var i = 1; i <= 114; i++) DropdownMenuItem(value: i, child: Text('$i. ${widget.surahs.isEmpty ? '' : widget.surahs[i - 1].name}'))],
                      onChanged: (v) { if (v != null) { s = v; a = 1; load(); } },
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: LightDropdown<int>(
                      isExpanded: true, value: a > count(s) ? 1 : a, dropdownColor: AsfarPalette.card, style: TextStyle(color: AsfarPalette.text, fontSize: 13),
                      items: [for (var i = 1; i <= count(s); i++) DropdownMenuItem(value: i, child: Text('آية $i'))],
                      onChanged: (v) { if (v != null) { a = v; load(); } },
                    )),
                  ]),
                ])),
                card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(body, style: TextStyle(fontSize: 15, height: 2, color: AsfarPalette.text)),
                  if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note, style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
                ])),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: _btn('الآية السابقة', () { if (a > 1) { a--; } else if (s > 1) { s--; a = count(s); } load(); })),
                  Expanded(child: _btn('الآية التالية', () { if (a < count(s)) { a++; } else if (s < 114) { s++; a = 1; } load(); })),
                ]),
                Padding(padding: const EdgeInsets.only(top: 8), child: Text('التفاسير الإسلامية فقط تظهر هنا. يحتاج إنترنت أول مرة لكل سورة.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.7))),
              ]),
            );
          }),
        ),
      ),
    );
  }

  Future<List<List<String>>> _tafsirSurah(String slug, int n) async {
    final key = '$slug|$n';
    final hit = _tafsirMem[key];
    if (hit != null) return hit;
    final m = await QTafsirRepo().surah(slug, n);
    final rows = [for (final e in m.entries) ['${e.key}', e.value]];
    return _tafsirMem[key] = rows;
  }

  Widget _topicMenu() {
    final all = <String>{...kNoteTopicCatalog.keys, ...custom}.toList();
    final tags = _tags;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
      child: Column(children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 176),
          child: ListView(shrinkWrap: true, children: [
            for (final t in ['', ...all])
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  setState(() {
                    if (t.isEmpty) { meta.topics[k] = <String>[]; }
                    else { meta.topics[k] = tags.contains(t) ? tags.where((x) => x != t).toList() : [...tags, t]; }
                  });
                  await _putMeta();
                },
                child: Container(
                  height: 36, padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: (t.isEmpty ? tags.isEmpty : tags.contains(t)) ? AsfarPalette.accent.withOpacity(.14) : null, borderRadius: BorderRadius.circular(10)),
                  child: Row(children: [
                    Expanded(child: Text(t.isEmpty ? 'بدون تصنيف' : t, style: TextStyle(fontSize: 13, color: (t.isEmpty ? tags.isEmpty : tags.contains(t)) ? AsfarPalette.accentText : AsfarPalette.text))),
                    if (t.isEmpty ? tags.isEmpty : tags.contains(t)) Icon(Icons.check, size: 16, color: AsfarPalette.accentText),
                  ]),
                ),
              ),
          ]),
        ),
        const Divider(height: 12),
        Row(children: [
          Expanded(child: TextField(controller: newTopic, style: TextStyle(color: AsfarPalette.text, fontSize: 12.5), decoration: const InputDecoration(hintText: 'إضافة تصنيف جديد...', isDense: true))),
          const SizedBox(width: 8),
          _btn('إضافة', () async {
            final name = newTopic.text.trim();
            if (name.isEmpty) return;
            if (!custom.contains(name) && !kNoteTopicCatalog.containsKey(name)) custom.add(name);
            (await SharedPreferences.getInstance()).setString(_kCustomTopicsKey, jsonEncode(custom));
            meta.topics[k] = {...tags, name}.toList();
            newTopic.clear();
            await _putMeta();
            if (mounted) setState(() {});
          }),
        ]),
      ]),
    );
  }

  /// يفتح محرّر الملاحظة الموحّد على هذه الآية، ثم يعيد تحميل النص في اللوحة.
  Future<void> _openSharedNote() async {
    final nav = Navigator.of(context);
    final saved = notes[k] ?? '';
    final draft = ctl.text;
    nav.pop();
    if (!mounted) return;
    await VerseMarks.showActions(
      context,
      k,
      _refLine(),
      verse: widget.ayah,
      headerTitle: 'ملاحظة على الآية',
      onChanged: () {},
    );
    if (!mounted) return;
    notes = await VerseMarks.notes();
    highlights = await VerseMarks.highlights();
    ctl.text = notes[k] ?? '';
    if (ctl.text.isEmpty && draft.trim().isNotEmpty && saved.trim().isEmpty) ctl.text = draft;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
    final hasNote = ctl.text.trim().isNotEmpty && !editing;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(14),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: widget.onDrag == null ? null : (d) => widget.onDrag!(d.delta),
                child: Row(children: [
                Text('الآية ${arabicDigits(widget.ayah)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                const Spacer(),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 32, height: 32, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                    child: Text('✕', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                  ),
                ),
              ]),
              ),
              Text(_refLine(), style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
              const SizedBox(height: 8),
              // ترتيب الموقع (بند ٣): المحرر أولًا ثم الحالة ثم صف الإجراءات ثم صفوف الأيقونات.
              if (hasNote && !editing)
                Container(
                  width: double.infinity, margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
                  // الرموز تظهر كهايبر لينك ملوّن والضغط يفتح المعاينة (بند ٤ و٨).
                  child: Text.rich(
                    AtInsert.noteSpans(ctl.text, onTokenTap: (t) => AtInsert.preview(context, t)),
                    style: TextStyle(fontSize: 14, height: 1.8, color: AsfarPalette.text),
                  ),
                )
              else
                // نافذة الملاحظة واحدة في التطبيق: زر يفتح محرّر الملاحظة نفسه الذي
                // يفتحه الكتاب المقدس والسنة، ولا محرّر ثانٍ هنا.
                GestureDetector(
                  onTap: _openSharedNote,
                  child: Container(
                    width: double.infinity, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
                    child: Row(children: [
                      Icon(Icons.edit_note, size: 18, color: AsfarPalette.accentText),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ctl.text.trim().isEmpty ? 'اكتب ملاحظتك على هذه الآية' : ctl.text.trim(),
                          maxLines: 3, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, height: 1.7, color: ctl.text.trim().isEmpty ? AsfarPalette.muted : AsfarPalette.text),
                        ),
                      ),
                    ]),
                  ),
                ),
              if (status.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(status, style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
              const SizedBox(height: 8),
              // الأيقونات لا تظهر إلا في وضع التعديل؛ في وضع العرض يظهر زر التعديل فقط.
              if (hasNote && !editing)
                Align(alignment: AlignmentDirectional.centerStart, child: _ic(Icons.edit_outlined, 'تعديل الملاحظة', () => setState(() => editing = true)))
              else ...[
              // صف الإجراءات: حذف + حفظ برتقالي + ربط مواضع + ألوان التمييز (ضغطة ثانية تزيل).
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  if (hasNote) _ic(Icons.delete_outline, 'حذف الملاحظة', _delete),
                  _ic(Icons.link, 'ربط مواضع', _link),
                  const SizedBox(width: 4),
                  for (final name in VerseMarks.swatchOrder)
                    Tooltip(
                      message: const {'yellow': 'تمييز بالأصفر', 'green': 'تمييز بالأخضر', 'blue': 'تمييز بالأزرق', 'red': 'تمييز بالأحمر'}[name]!,
                      child: GestureDetector(
                        onTap: () => _setColor(name),
                        child: Container(
                          width: 32, height: 32, margin: const EdgeInsetsDirectional.only(end: 6),
                          decoration: BoxDecoration(color: VerseMarks.swatchColors[name], borderRadius: BorderRadius.circular(8), border: Border.all(color: highlights[k] == name ? AsfarPalette.text : Colors.transparent, width: 2)),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              // صف الأيقونات
              Wrap(children: [
                _ic(Icons.nightlight_outlined, 'تفسير القرآن', _tafsir),
                _ic(Icons.article_outlined, 'قالب جاهز', () => setState(() => templatesOpen = !templatesOpen), on: templatesOpen),
                _ic(Icons.sell_outlined, 'التصنيف', () => setState(() => topicOpen = !topicOpen), on: topicOpen),
                _ic(Icons.history, 'سجل التعديلات', _history),
                _ic(Icons.copy, 'نسخ', _copy),
                _ic(Icons.insert_link, 'ربط شواهد وآيات', _witnesses),
                _audioBtn(),
              ]),
              ],
              if (templatesOpen)
                Container(
                  margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
                  child: Wrap(children: [for (final t in _templates) _btn(t[0], () => _insert(t[1]))]),
                ),
              if (topicOpen) _topicMenu(),
              if (_tags.isNotEmpty)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('التصنيف: ${_tags.join('، ')}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
            ]),
          ),
        ),
      ),
    );
  }
}
