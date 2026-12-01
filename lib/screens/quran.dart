import 'package:flutter/gestures.dart';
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
  const AsfarGlyph(this.kind, {super.key, this.size = 16, this.stroke = 1.9, this.color = AsfarPalette.text});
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

  @override
  void initState() {
    super.initState();
    final t = NavTarget.quranSurah; NavTarget.clear();
    _load(t ?? 1);
    _loadMarks();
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

  Future<void> _pickRiwaya() async {
    final have = riwayat;
    if (!mounted) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: AsfarPalette.card,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: const Text('حفص عن عاصم', style: TextStyle(color: AsfarPalette.text)), onTap: () => Navigator.pop(c, 'hafs')),
          for (final r in have)
            ListTile(title: Text('${r.name} عن ${r.qari}', style: const TextStyle(color: AsfarPalette.text)), onTap: () => Navigator.pop(c, r)),
        ]),
      ),
    );
    if (choice == null) return;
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

  Widget _pill(String t, {VoidCallback? onTap, double? w}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: w, height: 36, alignment: Alignment.center,
          padding: EdgeInsets.zero,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        ),
      );

  Widget _round(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 32, height: 32, alignment: Alignment.center,
          decoration: const BoxDecoration(color: AsfarPalette.card, shape: BoxShape.circle),
          child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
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
          recognizer: TapGestureRecognizer()..onTap = () => VerseMarks.showActions(context, noteKey, refLabel, onChanged: _loadMarks)));
      spans.add(const WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: SizedBox(width: 3.76)));
      spans.add(TextSpan(text: ' ', style: base));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      SizedBox(
        height: 36,
        child: Row(children: [
          GestureDetector(
            onTap: widget.onSourceBack,
            child: Container(
              width: 135, height: 36,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('اختيار المصدر', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                const SizedBox(width: 8),
                svgIcon('back', AsfarPalette.text, 16),
              ]),
            ),
          ),
          const Text('القرآن الكريم', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0x28FAFAFA))),
        child: GestureDetector(
          onTap: _pickRiwaya,
          behavior: HitTestBehavior.opaque,
          child: Row(children: [
            Text('الرواية: ${riwaya?.name ?? 'حفص'}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
            const Spacer(),
            const AsfarGlyph('down', size: 14, stroke: 2.4, color: Color(0xFF8A909A)),
          ]),
        ),
      ),
      Container(
        height: 140,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          SizedBox(
            height: 44,
            child: Row(children: [
              Container(
                width: 102, height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text(cur == null ? '' : '${arabicDigits(cur.number)}. ${cur.name} (${arabicDigits(cur.ayahCount)})', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
                  const AsfarGlyph('down', size: 14, stroke: 2.4, color: Color(0xFF8A909A)),
                ]),
              ),
              const SizedBox(width: 11),
              _pill(hideTashkeel ? 'إظهار التشكيل' : 'إخفاء التشكيل', w: 122, onTap: () => setState(() => hideTashkeel = !hideTashkeel)),
              const SizedBox(width: 11),
              _pill('فحص لغوي', w: 102),
            ]),
          ),
          const SizedBox(height: 19),
          SizedBox(
            height: 40,
            child: Row(children: [
              Container(
                width: 177, height: 38, padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Row(children: [
                  const SizedBox(width: 6),
                  const Text('حجم الخط', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                  const Spacer(),
                  _round('−', () => setState(() => fontSize = (fontSize - 1).clamp(14, 48))),
                  SizedBox(width: 30, child: Center(child: Text(arabicDigits(fontSize.round()), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)))),
                  _round('＋', () => setState(() => fontSize = (fontSize + 1).clamp(14, 48))),
                ]),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _QuranFocus(spans: spans))),
                child: Container(width: 40, height: 40, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: const AsfarGlyph('focus', size: 21, stroke: 1.8)),
              ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 20),
      Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          if (loading) const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator(color: AsfarPalette.accent)),
          if (error != null) Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: const TextStyle(color: AsfarPalette.muted))),
          if (!loading && error == null) Text.rich(TextSpan(children: spans), textAlign: TextAlign.justify),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: _navBtn('السورة السابقة', surah > 1 ? () => _load(surah - 1) : null, prev: true)),
            const SizedBox(width: 6),
            Expanded(child: _navBtn('السورة التالية', surah < 114 ? () => _load(surah + 1) : null)),
          ]),
        ]),
      ),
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

/// Focus mode (page: body.asfar39-focus): only the text card, with an exit button at the top corner.
class _QuranFocus extends StatelessWidget {
  final List<InlineSpan> spans;
  const _QuranFocus({required this.spans});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: Stack(children: [
            ListView(padding: const EdgeInsets.fromLTRB(16, 20, 16, 20), children: [
              Container(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
                decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
                child: Text.rich(TextSpan(children: spans), textAlign: TextAlign.justify),
              ),
            ]),
            Positioned(
              top: 12, left: 12,
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: const Text('إنهاء وضع التركيز', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                ),
              ),
            ),
          ]),
        ),
      );
}
