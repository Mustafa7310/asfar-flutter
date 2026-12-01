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
  String rFamily = 'AsfarHafs';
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
    final have = await RiwayaStore.downloaded();
    if (!mounted) return;
    final choice = await showModalBottomSheet<Object>(
      context: context,
      backgroundColor: AsfarPalette.card,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: const Text('حفص عن عاصم', style: TextStyle(color: AsfarPalette.text)), onTap: () => Navigator.pop(c, 'hafs')),
          for (final r in have)
            ListTile(title: Text('${r.name} عن ${r.qari}', style: const TextStyle(color: AsfarPalette.text)), onTap: () => Navigator.pop(c, r)),
          if (have.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('الروايات الأخرى تظهر هنا بعد تنزيلها من التنزيلات.', style: TextStyle(color: AsfarPalette.muted))),
        ]),
      ),
    );
    if (choice == null) return;
    if (choice == 'hafs') {
      setState(() { riwaya = null; rFamily = 'AsfarHafs'; });
    } else {
      final r = choice as Riwaya;
      setState(() => loading = true);
      try {
        rFamily = await RiwayaStore.loadFont(r);
        rSurahs = await RiwayaStore.surahs(r);
        riwaya = r;
      } catch (_) {
        if (!mounted) return;
        setState(() { loading = false; error = 'تعذر فتح الرواية المنزّلة. أعد تنزيلها من التنزيلات.'; });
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
      spans.add(TextSpan(
          text: '$t ',
          style: TextStyle(
              fontFamily: rFamily, fontSize: fontSize, height: 53 / 22, color: AsfarPalette.text,
              backgroundColor: hi != null ? VerseMarks.colors[hi] : null)));
      spans.add(TextSpan(
          text: '﴿${arabicDigits(i + 1)}﴾ ',
          style: TextStyle(fontFamily: 'AsfarQuranUnicode', fontSize: fontSize * .78, height: 53 / 22 * 22 / (fontSize * .78), color: AsfarPalette.accent),
          recognizer: TapGestureRecognizer()..onTap = () => VerseMarks.showActions(context, noteKey, refLabel, onChanged: _loadMarks)));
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
            const Icon(Icons.keyboard_arrow_down, size: 18, color: AsfarPalette.muted),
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
                  Expanded(child: Text(cur == null ? '' : '${arabicDigits(cur.number)}. ${cur.name}', maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
                  const Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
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
              Container(width: 40, height: 40, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999))),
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
            Expanded(child: _navBtn('السورة السابقة', surah > 1 ? () => _load(surah - 1) : null)),
            const SizedBox(width: 6),
            Expanded(child: _navBtn('السورة التالية', surah < 114 ? () => _load(surah + 1) : null)),
          ]),
        ]),
      ),
    ]);
  }

  Widget _navBtn(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );
}
