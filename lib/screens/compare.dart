import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/bible_repo.dart';
import 'abd.dart' show AbdBridge;
import '../data/quran_repo.dart' show arabicDigits, stripTashkeel;

/// Verse-by-verse comparison across several translations. Translation names use the theme accent (user edit, Dec 1).
class CompareScreen extends StatefulWidget {
  final VoidCallback? onSendToAbd;
  const CompareScreen({super.key, this.onSendToAbd});
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  final repo = BibleRepo();
  final selected = <String>{'SVD', 'arb_gna', 'KJV'};
  List<BibleBook> books = [];
  int bookIdx = 0, chapter = 1;
  int verse = 0; // 0 = all
  bool hideTashkeel = false, loading = true;
  double fontSize = 19;
  String? error;
  final data = <String, Map<int, String>>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      books = await repo.books('arb_gna');
      if (chapter > books[bookIdx].chapters) chapter = 1;
      data.clear();
      for (final v in selected) {
        try {
          data[v] = await repo.verses(bibleVersions.firstWhere((x) => x.api == v), bookIdx, books[bookIdx].id, chapter);
        } catch (_) {
          data[v] = {};
        }
      }
      if (!mounted) return;
      setState(() => loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر التحميل. تحقق من الاتصال.'; });
    }
  }

  Future<T?> _sheet<T>(List<(String, T)> items) => showModalBottomSheet<T>(
        context: context,
        backgroundColor: AsfarPalette.card,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
            child: ListView(shrinkWrap: true, children: [
              for (final i in items) ListTile(title: Text(i.$1, style: const TextStyle(color: AsfarPalette.text)), onTap: () => Navigator.pop(c, i.$2)),
            ]),
          ),
        ),
      );

  Widget _sel(String t, VoidCallback f, {double? w}) => GestureDetector(
        onTap: f,
        child: Container(
          width: w, height: 38, padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            const Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
          ]),
        ),
      );

  Widget _pill(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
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

  Future<void> _pickVersions() async {
    final r = await showModalBottomSheet<Set<String>>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      builder: (c) {
        final tmp = {...selected};
        return StatefulBuilder(builder: (c, set) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            for (final v in bibleVersions)
              CheckboxListTile(
                value: tmp.contains(v.api),
                activeColor: AsfarPalette.accent,
                title: Text(v.name, style: const TextStyle(color: AsfarPalette.text, fontSize: 14)),
                onChanged: (x) => set(() { x == true ? tmp.add(v.api) : tmp.remove(v.api); }),
              ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: GestureDetector(
                onTap: () => Navigator.pop(c, tmp),
                child: Container(height: 42, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                    child: const Text('تم', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
              ),
            ),
          ]),
        ));
      },
    );
    if (r != null) { selected..clear()..addAll(r); _load(); }
  }

  @override
  Widget build(BuildContext context) {
    final book = books.isEmpty ? null : books[bookIdx];
    final maxVerse = data.values.fold<int>(0, (m, e) => e.keys.fold(m, (a, b) => b > a ? b : a));
    final nums = [for (var i = 1; i <= maxVerse; i++) if (verse == 0 || verse == i) i];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          GestureDetector(
            onTap: _pickVersions,
            child: Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                child: Text('الترجمات (${arabicDigits(selected.length)} مختارة · ${arabicDigits(0)} منزّلة)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white))),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _sel(book?.name ?? '', () async {
              if (books.isEmpty) return;
              final i = await _sheet<int>([for (var k = 0; k < books.length; k++) (books[k].name, k)]);
              if (i != null) { bookIdx = i; chapter = 1; verse = 0; _load(); }
            })),
            const SizedBox(width: 6),
            _sel('إصحاح ${arabicDigits(chapter)}', () async {
              if (book == null) return;
              final c = await _sheet<int>([for (var k = 1; k <= book.chapters; k++) ('إصحاح ${arabicDigits(k)}', k)]);
              if (c != null) { chapter = c; verse = 0; _load(); }
            }, w: 94),
            const SizedBox(width: 6),
            _sel(verse == 0 ? 'كل الأعداد (${arabicDigits(maxVerse)})' : 'عدد ${arabicDigits(verse)}', () async {
              final v = await _sheet<int>([('كل الأعداد', 0), for (var k = 1; k <= maxVerse; k++) ('عدد ${arabicDigits(k)}', k)]);
              if (v != null) setState(() => verse = v);
            }, w: 130),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _pill('أرسل إلى العبد', () {
              final vs = bibleVersions.where((v) => selected.contains(v.api)).toList();
              if (vs.isEmpty || data.isEmpty) return;
              final b = StringBuffer('| العدد | ${vs.map((v) => v.shortName).join(' | ')} |\n|---|${vs.map((_) => '---').join('|')}|\n');
              for (final n in nums) {
                b.writeln('| ${book?.name ?? ''} $chapter:$n | ${vs.map((v) => (data[v.api]?[n] ?? '').replaceAll('|', '/')).join(' | ')} |');
              }
              AbdBridge.sendTable(b.toString());
              widget.onSendToAbd?.call();
            }),
            _pill(hideTashkeel ? 'إظهار التشكيل' : 'إخفاء التشكيل', () => setState(() => hideTashkeel = !hideTashkeel)),
            _round('−', () => setState(() => fontSize = (fontSize - 1).clamp(12, 40))),
            Text(arabicDigits(fontSize.round()), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            _round('＋', () => setState(() => fontSize = (fontSize + 1).clamp(12, 40))),
          ]),
        ]),
      ),
      const SizedBox(height: 20),
      if (loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
      if (error != null) Text(error!, style: const TextStyle(color: AsfarPalette.muted)),
      if (!loading && selected.isEmpty)
        const Padding(padding: EdgeInsets.all(24), child: Text('اختر ترجمة واحدة على الأقل لتظهر في المقارنة.', textAlign: TextAlign.center, style: TextStyle(color: AsfarPalette.muted))),
      if (!loading && error == null)
        for (final n in nums)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(50)),
                      child: Text('${book?.name ?? ''} ${arabicDigits(chapter)} : ${arabicDigits(n)}', style: const TextStyle(fontSize: 11.52, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
                    ),
                    const SizedBox(height: 4),
                    const Text('المراجع حسب اللغة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  ]),
                  const Spacer(),
                  for (final ic in const [Icons.bookmark_border, Icons.copy, Icons.file_download_outlined, Icons.auto_awesome])
                    Container(
                      width: 44, height: 36, margin: const EdgeInsetsDirectional.only(start: 6), alignment: Alignment.center,
                      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                      child: Icon(ic, size: 16, color: AsfarPalette.text),
                    ),
                ]),
              ),
              Container(height: 1, color: AsfarPalette.border, margin: const EdgeInsets.only(bottom: 10)),
              for (final v in bibleVersions.where((v) => selected.contains(v.api)))
                if ((data[v.api] ?? {})[n] != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(16, 9, 16, 8),
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(v.name, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
                      const SizedBox(height: 6),
                      Directionality(
                        textDirection: v.rtl ? TextDirection.rtl : TextDirection.ltr,
                        child: SizedBox(width: double.infinity, child: Text(hideTashkeel ? stripTashkeel(data[v.api]![n]!) : data[v.api]![n]!, style: TextStyle(fontSize: fontSize, height: 1.75, color: AsfarPalette.text))),
                      ),
                    ]),
                  ),
            ]),
          ),
    ]);
  }
}
