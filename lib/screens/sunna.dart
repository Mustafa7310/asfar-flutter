import 'package:flutter/material.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../data/hadith_store.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;

class SunnaScreen extends StatefulWidget {
  final VoidCallback onSourceBack, onDownloads;
  const SunnaScreen({super.key, required this.onSourceBack, required this.onDownloads});
  @override
  State<SunnaScreen> createState() => _SunnaScreenState();
}

class _SunnaScreenState extends State<SunnaScreen> {
  List<HadithBook> have = [];
  HadithBook? cur;
  List<Hadith> all = [];
  String q = '';
  int page = 0;
  bool loading = true;
  static const pageSize = 20;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final h = <HadithBook>[];
    for (final b in hadithBooks) { if (await HadithStore.has(b)) h.add(b); }
    have = h;
    if (h.isNotEmpty) { await _open(h.first); } else { setState(() => loading = false); }
  }

  Future<void> _open(HadithBook b) async {
    setState(() { loading = true; cur = b; page = 0; q = ''; });
    final l = await HadithStore.load(b);
    if (!mounted) return;
    setState(() { all = l; loading = false; });
    Reminders.setLastReading(b.name);
  }

  @override
  Widget build(BuildContext context) {
    final nq = hadithNorm(q);
    final list = q.isEmpty ? all : [for (final h in all) if (hadithNorm(h.text).contains(nq) || '${h.n}' == q.trim()) h];
    final pages = (list.length / pageSize).ceil();
    final shown = list.skip(page * pageSize).take(pageSize).toList();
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
          const Text('السنة النبوية', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 14),
      if (!loading && have.isEmpty)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(children: [
            const Text('لا توجد كتب محفوظة. نزّل الكتب من التنزيلات ← السنة النبوية.', style: TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: widget.onDownloads,
              child: Container(height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
                  child: const Text('فتح التنزيلات', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white))),
            ),
          ]),
        )
      else ...[
        SizedBox(
          height: 36,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final b in have)
              GestureDetector(
                onTap: () => _open(b),
                child: Container(
                  margin: const EdgeInsetsDirectional.only(end: 8), padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                  decoration: BoxDecoration(color: cur == b ? AsfarPalette.text : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text(b.name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cur == b ? AsfarPalette.bg : AsfarPalette.text)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 44,
          child: TextField(
            onChanged: (v) => setState(() { q = v; page = 0; }),
            style: const TextStyle(fontSize: 14, color: AsfarPalette.text),
            decoration: InputDecoration(
              hintText: 'ابحث في النص أو برقم الحديث', hintStyle: const TextStyle(color: AsfarPalette.muted, fontSize: 14),
              filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AsfarPalette.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AsfarPalette.border)),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
        if (!loading) Text('${arabicDigits(list.length)} حديث', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
        const SizedBox(height: 8),
        for (final h in shown)
          Container(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${cur?.name ?? ''} · ${arabicDigits(h.n)}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
              const SizedBox(height: 6),
              Text(h.text, style: const TextStyle(fontSize: 16, height: 1.9, color: AsfarPalette.text)),
            ]),
          ),
        if (!loading && pages > 1)
          Row(children: [
            Expanded(child: _nav('السابق', page > 0 ? () => setState(() => page--) : null)),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('${arabicDigits(page + 1)} / ${arabicDigits(pages)}', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
            Expanded(child: _nav('التالي', page < pages - 1 ? () => setState(() => page++) : null)),
          ]),
      ],
    ]);
  }

  Widget _nav(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );
}
