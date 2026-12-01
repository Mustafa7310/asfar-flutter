import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/notify.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/btafsir.g.dart';
import '../data/btafsir_html.dart';
import '../data/btafsir_parse.dart';
import '../data/btafsir_repo.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;

String _num(String s) => s.split('').map((c) => RegExp(r'\d').hasMatch(c) ? arabicDigits(int.parse(c)) : c.replaceAll('.', '٫')).join();

String _bytesLabel(int b) => b < 1048576 ? '${arabicDigits((b / 1024).round())} ك.ب' : '${_num((b / 1048576).toStringAsFixed(1))} م.ب';

final _supported = btafsirBooks;

/// Bible tafsir reader: pick a commentary, a book and a chapter; the text comes from the device when downloaded, else live.
class BTafsirScreen extends StatefulWidget {
  final VoidCallback onSourceBack, onDownloads;
  const BTafsirScreen({super.key, required this.onSourceBack, required this.onDownloads});
  @override
  State<BTafsirScreen> createState() => _BTafsirScreenState();
}

class _BTafsirScreenState extends State<BTafsirScreen> {
  final repo = BTafsirRepo();
  BTafsirBook com = _supported.first;
  List<BBook> books = [];
  Map<String, String> names = {};
  String book = 'MAT';
  int ch = 1;
  BChapter? data;
  List<HItem> items = [];
  String introHtml = '';
  Map<String, int> chapCount = {};
  bool loading = true, offline = false;
  String? error;
  double fs = 16;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    fs = p.getDouble('asfar_btafsir_fs') ?? 16;
    final pos = (p.getString('asfar_btafsir_pos') ?? '').split('|');
    if (pos.length == 3) {
      final c = _supported.where((x) => x.id == pos[0]);
      if (c.isNotEmpty) com = c.first;
      book = pos[1];
      ch = int.tryParse(pos[2]) ?? 1;
    }
    await _loadBooks(keepPos: pos.length == 3);
  }

  Future<void> _loadBooks({bool keepPos = false}) async {
    setState(() { loading = true; error = null; });
    try {
      if (names.isEmpty) {
        try {
          final bb = await BibleRepo().books('arb_gna');
          names = {for (final x in bb) x.id.toUpperCase(): x.name};
          chapCount = {for (final x in bb) x.id.toUpperCase(): x.chapters};
        } catch (_) {}
      }
      final b = isHtmlItem(com.id)
          ? [for (final c in canonBooks) BBook(c, 1, chapCount[c] ?? 1, '')]
          : await repo.books(com.id);
      if (b.isEmpty) throw Exception('empty');
      books = b;
      if (!keepPos || !b.any((x) => x.code == book)) {
        book = b.first.code;
        ch = b.first.first;
      }
      final cur = b.firstWhere((x) => x.code == book);
      if (ch < cur.first || ch > cur.last) ch = cur.first;
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر تحميل فهرس هذا التفسير. تحقق من الاتصال ثم أعد المحاولة.'; });
    }
  }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      offline = isBundled(com.id) || await BTafsirRepo.has(com.id);
      if (isHtmlItem(com.id)) {
        final hb = await repo.htmlBook(com.id, book);
        if (!mounted) return;
        setState(() {
          items = hb?.chapters[ch] ?? [];
          introHtml = ch == 1 ? (hb?.intro ?? '') : '';
          loading = false;
        });
      } else {
        final d = await repo.chapter(com.id, book, ch);
        if (!mounted) return;
        setState(() { data = d; loading = false; });
      }
      final p = await SharedPreferences.getInstance();
      await p.setString('asfar_btafsir_pos', '${com.id}|$book|$ch');
      Reminders.setLastReading('${com.nameAr} · ${_name(book)} ${arabicDigits(ch)}');
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر تحميل هذا الإصحاح. تحقق من الاتصال ثم أعد المحاولة.'; });
    }
  }

  String _name(String code) => names[code] ?? code;
  BBook get _cur => books.firstWhere((x) => x.code == book, orElse: () => BBook(book, 1, 1, ''));

  void _step(int d) {
    final i = books.indexWhere((x) => x.code == book);
    var nc = ch + d;
    var nb = i;
    if (nc > _cur.last) { if (i >= books.length - 1) return; nb = i + 1; nc = books[nb].first; }
    if (nc < _cur.first) { if (i <= 0) return; nb = i - 1; nc = books[nb].last; }
    book = books[nb].code;
    ch = nc;
    _load();
  }

  Future<void> _setFs(double v) async {
    setState(() => fs = v.clamp(13, 26));
    final p = await SharedPreferences.getInstance();
    await p.setDouble('asfar_btafsir_fs', fs);
  }

  Future<T?> _sheet<T>(List<(String, T)> items) => showModalBottomSheet<T>(
        context: context,
        backgroundColor: AsfarPalette.card,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
            child: ListView(shrinkWrap: true, children: [
              for (final i in items) ListTile(title: Text(i.$1, style: const TextStyle(color: AsfarPalette.text, fontSize: 14)), onTap: () => Navigator.pop(c, i.$2)),
            ]),
          ),
        ),
      );

  Widget _field(String t, VoidCallback f, {double? w}) => GestureDetector(
        onTap: f,
        child: Container(
          width: w, height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            const Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
          ]),
        ),
      );

  Widget _nav(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );

  Widget _sizeBtn(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 36, height: 30, alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ltr = com.lang != 'ar';
    final d = data;
    final first = books.isNotEmpty && books.first.code == book && ch == books.first.first;
    final last = books.isNotEmpty && books.last.code == book && ch == books.last.last;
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
          const Text('تفاسير الكتاب المقدس', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          _field(com.nameAr, () async {
            final v = await _sheet<BTafsirBook>([for (final b in _supported) (b.nameAr, b)]);
            if (v != null) { com = v; data = null; _loadBooks(); }
          }),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _field(_name(book), () async {
              if (books.isEmpty) return;
              final v = await _sheet<String>([for (final b in books) (_name(b.code), b.code)]);
              if (v != null) { book = v; ch = books.firstWhere((x) => x.code == v).first; _load(); }
            })),
            const SizedBox(width: 10),
            _field('إصحاح ${arabicDigits(ch)}', () async {
              if (books.isEmpty) return;
              final c = _cur;
              final v = await _sheet<int>([for (var k = c.first; k <= c.last; k++) ('إصحاح ${arabicDigits(k)}', k)]);
              if (v != null) { ch = v; _load(); }
            }, w: 130),
          ]),
        ]),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Text(isBundled(com.id) ? 'مضمّن في التطبيق' : offline ? 'محفوظ على الجهاز' : 'يُقرأ مباشرة من المصدر', style: const TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const Spacer(),
        _sizeBtn('أ−', () => _setFs(fs - 1)),
        const SizedBox(width: 6),
        _sizeBtn('أ+', () => _setFs(fs + 1)),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: widget.onDownloads,
          child: Container(
            height: 30, padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              svgIcon('dr_downloads', AsfarPalette.accent, 14),
              const SizedBox(width: 6),
              const Text('التنزيلات', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (loading) Center(child: Padding(padding: const EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
          if (error != null) Text(error!, style: const TextStyle(color: AsfarPalette.muted)),
          if (!loading && error == null && isHtmlItem(com.id)) ...[
            if (introHtml.isNotEmpty) ..._html(introHtml, ltr, muted: true),
            if (items.isEmpty && introHtml.isEmpty) const Text('لا يوجد تعليق على هذا الإصحاح في هذا التفسير.', style: TextStyle(color: AsfarPalette.muted)),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.fromV == it.toV && it.fromCh == it.toCh ? 'آية ${arabicDigits(it.fromV)}' : 'الآيات ${arabicDigits(it.fromV)}–${arabicDigits(it.toV)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.accent)),
                  if (it.title.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(it.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.muted))),
                  const SizedBox(height: 4),
                  ..._html(it.html, ltr),
                ]),
              ),
          ] else if (!loading && error == null && d != null) ...[
            if (d.intro.isNotEmpty) _text(d.intro, ltr, muted: true),
            if (d.verses.isEmpty && d.intro.isEmpty) const Text('لا يوجد تعليق على هذا الإصحاح في هذا التفسير.', style: TextStyle(color: AsfarPalette.muted)),
            for (final e in d.verses.entries)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('آية ${arabicDigits(e.key)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.accent)),
                  const SizedBox(height: 4),
                  _text(e.value, ltr),
                ]),
              ),
          ],
          const SizedBox(height: 14),
          Text(_credit(), style: const TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: _nav('الإصحاح السابق', books.isEmpty || first ? null : () => _step(-1))),
        const SizedBox(width: 6),
        Expanded(child: _nav('الإصحاح التالي', books.isEmpty || last ? null : () => _step(1))),
      ]),
    ]);
  }

  String _credit() {
    final who = com.author.isEmpty ? '' : ' · ${com.author}';
    return 'المصدر: HelloAO (Free Use Bible API) · ${com.nameAr}$who · اللغة: ${btafsirLangNames[com.lang] ?? com.lang}';
  }

  List<Widget> _html(String html, bool ltr, {bool muted = false}) => [
        for (final p in htmlParagraphs(html))
          Directionality(
            textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                width: double.infinity,
                child: Text.rich(
                  TextSpan(children: [
                    for (final r in p)
                      TextSpan(text: r.text, style: TextStyle(fontWeight: r.bold ? FontWeight.w800 : null, fontStyle: r.italic ? FontStyle.italic : null)),
                  ]),
                  style: TextStyle(fontSize: fs, height: 1.85, color: muted ? AsfarPalette.muted : AsfarPalette.text),
                ),
              ),
            ),
          ),
      ];

  Widget _text(String t, bool ltr, {bool muted = false}) => Directionality(
        textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
        child: SizedBox(
          width: double.infinity,
          child: Text(t, textAlign: TextAlign.start, style: TextStyle(fontSize: fs, height: 1.85, color: muted ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );
}

/// Downloads tab «تفاسير الكتاب المقدس»: school headings, files hidden until "+" is pressed.
class BTafsirDownloadsTab extends StatefulWidget {
  const BTafsirDownloadsTab({super.key});
  @override
  State<BTafsirDownloadsTab> createState() => _BTafsirDownloadsTabState();
}

class _BTafsirDownloadsTabState extends State<BTafsirDownloadsTab> {
  final repo = BTafsirRepo();
  final open = <String>{};
  final have = <String, int>{};
  final progress = <String, double>{};
  final estimate = <String, int>{};
  final failed = <String>{};
  final estimating = <String>{};

  @override
  void initState() {
    super.initState();
    for (final b in _supported) {
      if (isBundled(b.id)) continue;
      BTafsirRepo.has(b.id).then((h) async {
        if (!h) return;
        final n = await BTafsirRepo.savedBytes(b.id);
        if (mounted) setState(() => have[b.id] = n);
      });
    }
  }

  Future<void> _estimateGroup(String school) async {
    for (final b in _supported.where((x) => x.school == school)) {
      if (isBundled(b.id) || have.containsKey(b.id) || estimate.containsKey(b.id) || estimating.contains(b.id)) continue;
      estimating.add(b.id);
      final e = await repo.estimate(b.id);
      estimating.remove(b.id);
      if (!mounted) return;
      if (e != null) setState(() => estimate[b.id] = e);
    }
  }

  Future<void> _get(BTafsirBook b) async {
    setState(() { progress[b.id] = 0; failed.remove(b.id); });
    final nid = 300 + btafsirBooks.indexOf(b);
    await Notify.init();
    var last = -1;
    try {
      final run = isHtmlItem(b.id) ? repo.downloadHtml : repo.download;
      await run(b.id, onProgress: (p) {
        final f = p.total == 0 ? 0.0 : p.done / p.total;
        if (mounted) setState(() => progress[b.id] = f);
        final pct = (f * 100).round();
        if (pct != last && pct % 5 == 0) { last = pct; Notify.downloadProgress(nid, b.nameAr, f); }
      });
      Notify.downloadDone(nid, b.nameAr);
      final n = await BTafsirRepo.savedBytes(b.id);
      if (mounted) setState(() { progress.remove(b.id); have[b.id] = n; });
    } catch (_) {
      Notify.downloadFailed(nid, b.nameAr);
      if (mounted) setState(() { progress.remove(b.id); failed.add(b.id); });
    }
  }

  Future<void> _del(BTafsirBook b) async {
    await BTafsirRepo.delete(b.id);
    if (mounted) setState(() => have.remove(b.id));
  }

  Widget _chip(String t, Color c, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c)),
      );

  @override
  Widget build(BuildContext context) {
    final all = btafsirBooks;
    return Column(children: [
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(15),
        width: double.infinity,
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('تفاسير الكتاب المقدس', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 19, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip('${arabicDigits(all.length)} تفسير', AsfarPalette.muted, AsfarPalette.inset),
            _chip('تم تنزيلها: ${arabicDigits(have.length + _supported.where((b) => isBundled(b.id)).length)}', AsfarPalette.accent, AsfarPalette.accent.withValues(alpha: .12)),
          ]),
          const SizedBox(height: 10),
          const Text('كل تفسير يُنزَّل كاملًا (كل الفصول) ليُقرأ دون اتصال. يمكن أيضًا القراءة مباشرة بدون تنزيل.',
              style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
        ]),
      ),
      for (final school in btafsirSchools.keys)
        if (all.any((b) => b.school == school)) ..._group(school, [for (final b in all) if (b.school == school) b]),
    ]);
  }

  List<Widget> _group(String school, List<BTafsirBook> items) {
    final isOpen = open.contains(school);
    return [
      GestureDetector(
        onTap: () {
          setState(() { isOpen ? open.remove(school) : open.add(school); });
          if (!isOpen) _estimateGroup(school);
        },
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          height: 52,
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Row(children: [
            Expanded(child: Text(btafsirSchools[school]!, style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
            Text(arabicDigits(items.length), style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            const SizedBox(width: 12),
            Container(
              width: 30, height: 30, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
              child: Text(isOpen ? '−' : '+', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
            ),
          ]),
        ),
      ),
      if (isOpen) for (final b in items) _card(b),
    ];
  }

  Widget _card(BTafsirBook b) {
    final p = progress[b.id];
    final est = estimate[b.id];
    final lines = <String>[
      if (b.author.isNotEmpty) b.author,
      btafsirLangNames[b.lang] ?? b.lang,
      if (b.note.isNotEmpty) b.note,
    ];
    String size;
    if (isBundled(b.id)) {
      size = 'مضمّن في ملف التطبيق · ≈${_bytesLabel(htmlEstimates[b.id] ?? 0)}';
    } else if (p != null) {
      size = est == null ? 'جارٍ التنزيل…' : 'نُزّل ${_bytesLabel((est * p).round())} · المتبقي ${_bytesLabel((est * (1 - p)).round())}';
    } else if (have.containsKey(b.id)) {
      size = 'الحجم ${_bytesLabel(have[b.id]!)}';
    } else if (est != null) {
      size = 'حجم تقديري ≈${_bytesLabel(est)}';
    } else {
      size = b.supported ? 'جارٍ تقدير الحجم…' : '';
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(14),
      width: double.infinity,
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(b.nameAr, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        Text(lines.join(' · '), style: const TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.muted)),
        if (size.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(size, style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
        if (b.attribution.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(b.attribution, style: const TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        const SizedBox(height: 12),
        if (failed.contains(b.id)) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('تعذر التنزيل. تحقق من الاتصال وأعد المحاولة.', style: TextStyle(fontSize: 12.5, color: Color(0xFFEF4444)))),
        if (isBundled(b.id))
          Text('متاح للقراءة دون تنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent))
        else if (p != null)
          Row(children: [
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: p, minHeight: 8, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset))),
            const SizedBox(width: 10),
            Text('${arabicDigits((p * 100).round())}٪', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
            const SizedBox(width: 10),
            GestureDetector(onTap: () => BTafsirRepo.stop(b.id), child: const Text('إيقاف', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFEF4444)))),
          ])
        else if (have.containsKey(b.id))
          Row(children: [
            Text('تم التنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
            const Spacer(),
            GestureDetector(onTap: () => _del(b), child: const Text('حذف', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFEF4444)))),
          ])
        else
          GestureDetector(
            onTap: () => _get(b),
            child: Container(
              width: 90, height: 33, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('تنزيل', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(width: 8),
                svgIcon('dr_downloads', Colors.white, 16),
              ]),
            ),
          ),
      ]),
    );
  }
}
