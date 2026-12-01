import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import '../core/nav_target.dart';
import '../core/reminders.dart';
import '../core/verse_marks.dart';
import '../core/theme.dart';
import '../data/quran_repo.dart';
import '../data/riwaya_store.dart';
import '../data/riwayat.g.dart';
import 'home.dart' show svgIcon;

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
    final n = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .7),
          child: ListView(shrinkWrap: true, children: [
            for (final x in surahs)
              ListTile(
                selected: x.number == surah,
                title: Text('${arabicDigits(x.number)}. ${x.name} (${arabicDigits(x.ayahCount)})', style: TextStyle(color: x.number == surah ? AsfarPalette.accent : AsfarPalette.text, fontSize: 14, fontWeight: FontWeight.w600)),
                onTap: () => Navigator.pop(c, x.number),
              ),
          ]),
        ),
      ),
    );
    if (n != null && n != surah) _load(n);
  }

  Future<void> _verseSheet(String key, String refLabel, String ayahText, int n) async {
    final hi = await VerseMarks.highlights();
    final notes = await VerseMarks.notes();
    final ctl = TextEditingController(text: notes[key] ?? '');
    var saved = (notes[key] ?? '').isNotEmpty;
    String? color = hi[key];
    if (!mounted) return;
    final sName = riwaya != null ? rSurahs[surah - 1].name : (surahs.isEmpty ? '' : surahs[surah - 1].name);
    await showModalBottomSheet(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        Widget ib(IconData i, VoidCallback f, {bool accent = false}) => GestureDetector(
              onTap: f,
              child: Container(width: 36, height: 36, margin: const EdgeInsetsDirectional.only(end: 6),
                  decoration: BoxDecoration(color: accent ? AsfarPalette.accent : AsfarPalette.inset, shape: BoxShape.circle),
                  child: Icon(i, size: 18, color: accent ? Colors.white : AsfarPalette.text)),
            );
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text('الآية ${arabicDigits(n)}', style:  TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const Spacer(),
                  ib(Icons.close, () => Navigator.pop(c)),
                ]),
                Text('القرآن الكريم · $sName:$n', style:  TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                 Text('النص القرآني', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                const SizedBox(height: 10),
                TextField(
                  controller: ctl, maxLines: 4,
                  style:  TextStyle(color: AsfarPalette.text, fontSize: 14),
                  decoration: const InputDecoration(hintText: 'اكتب ملاحظتك على هذا الموضع...'),
                  onChanged: (_) => set(() => saved = false),
                ),
                if (saved)  Padding(padding: EdgeInsets.only(top: 6), child: Text('محفوظ', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
                const SizedBox(height: 10),
                Row(children: [
                  for (final name in const ['yellow', 'green', 'blue', 'red'])
                    GestureDetector(
                      onTap: () async {
                        color = color == name ? null : name;
                        await VerseMarks.setHighlight(key, color);
                        set(() {});
                        _loadMarks();
                      },
                      child: Container(
                        width: 32, height: 32, margin: const EdgeInsetsDirectional.only(end: 6),
                        decoration: BoxDecoration(color: VerseMarks.colors[name], shape: BoxShape.circle, border: Border.all(color: color == name ? AsfarPalette.accent : AsfarPalette.border, width: color == name ? 2 : 1)),
                      ),
                    ),
                  const Spacer(),
                  ib(Icons.save_outlined, () async {
                    await VerseMarks.setNote(key, ctl.text);
                    set(() => saved = ctl.text.trim().isNotEmpty);
                  }, accent: true),
                  ib(Icons.delete_outline, () async {
                    ctl.clear();
                    await VerseMarks.setNote(key, null);
                    set(() => saved = false);
                  }),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  ib(Icons.copy, () => Clipboard.setData(ClipboardData(text: '$ayahText ﴿${arabicDigits(n)}﴾\n$refLabel'))),
                ]),
              ]),
            ),
          ),
        );
      }),
    );
    ctl.dispose();
  }

  @override
  void initState() {
    super.initState();
    final t = NavTarget.quranSurah;
    final rk = NavTarget.riwayaKey;
    NavTarget.clear();
    _load(t ?? 1);
    _loadMarks();
    _loadFont();
    if (rk != null) _openRiwaya(rk);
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
    if (mounted) setState(() => highlights = h);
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
        Reminders.setLastReading('سورة ${rs.name}');
        return;
      }
      final a = await repo.ayahs(n);
      if (!mounted) return;
      setState(() { ayahs = a; loading = false; });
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
            Expanded(child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: sel ? FontWeight.w700 : FontWeight.w500, color: sel ? AsfarPalette.accent : AsfarPalette.text))),
            if (sel)  Icon(Icons.check, size: 18, color: AsfarPalette.accent),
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
      final base = TextStyle(fontFamily: rFamily, fontSize: fontSize, height: 2.4, color: AsfarPalette.text);
      spans.add(TextSpan(text: '$t ', style: base.copyWith(backgroundColor: hi != null ? VerseMarks.colors[hi] : null)));
      // The page's number button has 2px side padding and the verse span 1.76px; the gap between spans is a normal space.
      spans.add(const WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: SizedBox(width: 2)));
      spans.add(TextSpan(
          text: '﴿${arabicDigits(i + 1)}﴾',
          style: TextStyle(fontFamily: 'AsfarQuranUnicode', fontSize: fontSize * .78, height: 2.4 / .78, color: AsfarPalette.accent),
          recognizer: TapGestureRecognizer()..onTap = () => _verseSheet(noteKey, refLabel, t, i + 1)));
      spans.add(const WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: SizedBox(width: 3.76)));
      spans.add(TextSpan(text: ' ', style: base));
    }
    return Stack(children: [
    ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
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
      Container(
        height: 48,
        padding:  EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color:  Color(0x28FAFAFA))),
        child: GestureDetector(
          onTap: () => setState(() => pickingRiwaya = !pickingRiwaya),
          behavior: HitTestBehavior.opaque,
          child: Row(children: [
            Text('الرواية: ${riwaya?.name ?? 'حفص'}', style:  TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
             Spacer(),
             AsfarGlyph('down', size: 14, stroke: 2.4, color: Color(0xFF8A909A)),
          ]),
        ),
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
      if (!focus) Container(
        height: 140,
        padding:  EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          SizedBox(
            height: 44,
            child: Row(children: [
              GestureDetector(onTap: _pickSurah, child: Container(
                width: 102, height: 44, padding:  EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text(cur == null ? '' : '${arabicDigits(cur.number)}. ${cur.name} (${arabicDigits(cur.ayahCount)})', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style:  TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
                  AsfarGlyph('down', size: 14, stroke: 2.4, color: Color(0xFF8A909A)),
                ]),
              )),
              const SizedBox(width: 11),
              _pill(hideTashkeel ? 'إظهار التشكيل' : 'إخفاء التشكيل', w: 122, onTap: () => setState(() => hideTashkeel = !hideTashkeel)),
               SizedBox(width: 11),
              GestureDetector(
                onTap: () => setState(() => lingCheck = !lingCheck),
                child: Container(
                  width: 102, height: 36, alignment: Alignment.center,
                  decoration: BoxDecoration(color: lingCheck ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text(lingCheck ? 'إيقاف الفحص' : 'فحص لغوي', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: lingCheck ? Colors.white : AsfarPalette.text)),
                ),
              ),
            ]),
          ),
           SizedBox(height: 19),
          SizedBox(
            height: 40,
            child: Row(children: [
              Container(
                width: 177, height: 38, padding:  EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Row(children: [
                   SizedBox(width: 6),
                   Text('حجم الخط', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                   Spacer(),
                  _round('−', () => _setFont(fontSize - 1)),
                  SizedBox(width: 30, child: Center(child: Text(arabicDigits(fontSize.round()), style:  TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)))),
                  _round('＋', () => _setFont(fontSize + 1)),
                ]),
              ),
               Spacer(),
              GestureDetector(
                onTap: () => setState(() => focus = true),
                child: Container(width: 40, height: 40, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: AsfarGlyph('focus', size: 21, stroke: 1.8)),
              ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: lingCheck ? AsfarPalette.accent : AsfarPalette.border, style: BorderStyle.solid)),
        child: Column(children: [
          if (loading)  Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: AsfarPalette.accent)),
          if (error != null) Padding(padding: const EdgeInsets.all(24), child: Text(error!, style:  TextStyle(color: AsfarPalette.muted))),
          if (!loading && error == null) Text.rich(TextSpan(children: spans), textAlign: TextAlign.justify),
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
      Positioned(top: 12, left: 12, child: GestureDetector(
        onTap: () => setState(() => focus = false),
        child: Container(width: 133, height: 34, alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
            child:  Text('إنهاء وضع التركيز', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
      )),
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
