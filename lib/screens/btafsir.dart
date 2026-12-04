import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/notify.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../core/reader_marks.dart';
import '../core/reading_positions.dart';
import 'dart:async';
import '../data/original_lang.dart' show bookCodes;
import '../data/bible_repo.dart';
import '../data/btafsir.g.dart';
import '../data/btafsir_html.dart';
import '../data/btafsir_parse.dart';
import '../data/btafsir_repo.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'dl_ui.dart';
import 'home.dart' show svgIcon;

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
  bool focusMode = false;
  // تمييز الكلمات (نظام المقارنة نفسه): زر تمييز ثم نقر الكلمات، وملاحظة مرتبطة بكل مدى.
  final rmarks = ReaderMarks('btafsir');
  bool hlMode = false;
  String hlColor = 'yellow';

  String _passage(int verse) => 'btafsir|${bookCodes.indexOf(book) + 1}|$ch|$verse';

  // حفظ موضع التمرير (التفسير والسفر والإصحاح محفوظان أصلًا في asfar_btafsir_pos).
  final _scroll = ScrollController();
  Timer? _posDebounce;
  bool _posRestored = false;
  late final ReadingPositionSaver _pos = ReadingPositionSaver(
    section: 'btafsir',
    controller: _scroll,
    label: () => 'تفسير ${com.id} $book ${arabicDigits(ch)}',
    state: () => {'c': com.id, 'b': book, 'ch': ch},
  );

  @override
  void dispose() {
    _posDebounce?.cancel();
    _pos.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _posDebounce?.cancel();
      _posDebounce = Timer(const Duration(milliseconds: 600), _pos.saveNow);
    });
    rmarks.load().then((_) { if (mounted) setState(() {}); });
    _restore();
  }

  Widget _swatch(String c) => GestureDetector(
        onTap: () => setState(() => hlColor = c),
        child: Container(
          width: 28, height: 28,
          decoration: BoxDecoration(
            color: ReaderMarks.hlColors[c],
            shape: BoxShape.circle,
            border: Border.all(color: hlColor == c ? AsfarPalette.text : Colors.transparent, width: 2),
          ),
        ),
      );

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
        if (!_posRestored) { _posRestored = true; _pos.restore(); }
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

  Future<T?> _sheet<T>(List<(String, T)> items) => showLightMenuAtTap<T>(context, items);

  Widget _field(String t, VoidCallback f, {double? w}) => GestureDetector(
        onTap: f,
        child: Container(
          width: w, height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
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

  Widget _round(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 32, height: 32, alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.card, shape: BoxShape.circle),
          child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final ltr = com.lang != 'ar';
    final d = data;
    final first = books.isNotEmpty && books.first.code == book && ch == books.first.first;
    final last = books.isNotEmpty && books.last.code == book && ch == books.last.last;
    return ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      if (!focusMode) ...[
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
                const SizedBox(width: 8),
                svgIcon('back', AsfarPalette.text, 16),
              ]),
            ),
          ),
          Text('تفاسير الكتاب المقدس', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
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
      ],
      const SizedBox(height: 10),
      if (!focusMode) ...[
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(isBundled(com.id) ? 'مضمّن في التطبيق' : offline ? 'محفوظ على الجهاز' : 'يُقرأ مباشرة من المصدر', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        ),
        Row(children: [
          Expanded(
            child: Container(
              height: 38, padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(children: [
                // في وضع التمييز تظهر نقاط الألوان فنخفي التسمية حتى لا يتجاوز الصف حافة الشاشة.
                if (!hlMode) Text('حجم نص القراءة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                const Spacer(),
                _round('−', fs <= 13 ? null : () => _setFs(fs - 1)),
                SizedBox(width: 28, child: Center(child: Text(arabicDigits(fs.round()), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)))),
                _round('＋', fs >= 26 ? null : () => _setFs(fs + 1)),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() => hlMode = !hlMode),
            child: IntrinsicWidth(child: Container(
              height: 40, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
              decoration: BoxDecoration(color: hlMode ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('تمييز', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: hlMode ? AsfarPalette.onAccent : AsfarPalette.text)),
            )),
          ),
          if (hlMode) ...[
            const SizedBox(width: 6),
            for (final c in ReaderMarks.colorOrder) Padding(padding: const EdgeInsets.only(left: 4), child: _swatch(c)),
          ],
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() => focusMode = true),
            child: Container(
              width: 40, height: 40, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Icon(Icons.center_focus_strong, size: 20, color: AsfarPalette.text),
            ),
          ),
        ]),
      ] else
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: () => setState(() => focusMode = false),
            child: Container(
              width: 40, height: 40, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Icon(Icons.close_fullscreen, size: 20, color: AsfarPalette.text),
            ),
          ),
        ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (loading) Center(child: Padding(padding: const EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
          if (error != null) Text(error!, style: TextStyle(color: AsfarPalette.muted)),
          if (!loading && error == null && isHtmlItem(com.id)) ...[
            if (introHtml.isNotEmpty) ..._html(introHtml, ltr, muted: true),
            if (items.isEmpty && introHtml.isEmpty) Text('لا يوجد تعليق على هذا الإصحاح في هذا التفسير.', style: TextStyle(color: AsfarPalette.muted)),
            for (final it in items)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(it.fromV == it.toV && it.fromCh == it.toCh ? 'آية ${arabicDigits(it.fromV)}' : 'الآيات ${arabicDigits(it.fromV)}–${arabicDigits(it.toV)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
                  if (it.title.isNotEmpty) Padding(padding: EdgeInsets.only(top: 2), child: Text(it.title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.muted))),
                  const SizedBox(height: 4),
                  ..._html(it.html, ltr),
                ]),
              ),
          ] else if (!loading && error == null && d != null) ...[
            if (d.intro.isNotEmpty) _text(d.intro, ltr, muted: true),
            if (d.verses.isEmpty && d.intro.isEmpty) Text('لا يوجد تعليق على هذا الإصحاح في هذا التفسير.', style: TextStyle(color: AsfarPalette.muted)),
            for (final e in d.verses.entries)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('آية ${arabicDigits(e.key)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
                  const SizedBox(height: 4),
                  _text(e.value, ltr, passage: _passage(e.key), label: '${names[book] ?? book} ${arabicDigits(ch)} : ${arabicDigits(e.key)}'),
                ]),
              ),
          ],
          const SizedBox(height: 14),
          Text(_credit(), style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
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

  Widget _text(String t, bool ltr, {bool muted = false, String? passage, String label = ''}) {
    final body = passage != null && (hlMode || rmarks.of(passage).isNotEmpty)
        ? readerMarkText(
            text: t,
            style: TextStyle(fontSize: fs, height: 1.85, color: muted ? AsfarPalette.muted : AsfarPalette.text),
            passage: passage,
            store: rmarks,
            highlightMode: hlMode,
            activeColor: hlColor,
            rtl: !ltr,
            refLabel: label,
            onChanged: () async {
              setState(() {});
              await rmarks.pruneNotes(passage);
            },
            onOpenNote: (k, lb) async {
              await showReaderMarkNote(context, noteKey: k, refLabel: lb, verseText: t);
              if (mounted) setState(() {});
            },
          )
        : Text(t, textAlign: TextAlign.start, style: TextStyle(fontSize: fs, height: 1.85, color: muted ? AsfarPalette.muted : AsfarPalette.text));
    return Directionality(
      textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
      child: SizedBox(width: double.infinity, child: body),
    );
  }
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
  final pcounts = <String, (int, int)>{};
  final estimate = <String, int>{};
  final failed = <String>{};
  final estimating = <String>{};
  String q = '';

  @override
  void initState() {
    super.initState();
    for (final b in btafsirBooks) {
      if (isBundled(b.id)) continue;
      BTafsirRepo.has(b.id).then((h) async {
        if (!h) return;
        final n = await BTafsirRepo.savedBytes(b.id);
        if (mounted) setState(() => have[b.id] = n);
      });
    }
  }

  Future<void> _estimateGroup(String school) async {
    for (final b in btafsirBooks.where((x) => x.school == school)) {
      if (isBundled(b.id) || b.source == 'aquifer' || have.containsKey(b.id) || estimate.containsKey(b.id) || estimating.contains(b.id)) continue;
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
        if (mounted) setState(() { progress[b.id] = f; pcounts[b.id] = (p.done, p.total); });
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

  /// The page's commentaryBytesLabel: Arabic digits, ٫ separator, drops a trailing .0, ك.ب under a megabyte.
  static String _fmt(int n) {
    final mb = n >= 1048576;
    const en = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9'];
    const ar = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    var v = (mb ? n / 1048576 : n / 1024).toStringAsFixed(1);
    if (v.endsWith('.0')) v = v.substring(0, v.length - 2);
    v = v.replaceAll('.', '٫');
    for (var i = 0; i < 10; i++) { v = v.replaceAll(en[i], ar[i]); }
    return '$v ${mb ? 'م.ب' : 'ك.ب'}';
  }

  @override
  Widget build(BuildContext context) {
    final all = btafsirBooks;
    var anyVisible = false;
    final groupWidgets = <Widget>[
      for (final school in btafsirSchools.keys)
        Builder(builder: (context) {
          final items = all.where((b) => b.school == school && (q.isEmpty || '${b.nameAr} ${b.author}'.contains(q))).toList()
            ..sort((a, b) => a.nameAr.compareTo(b.nameAr));
          final phs = btafsirPlaceholders.where((p) => p.$1 == school && (q.isEmpty || '${p.$2} ${p.$3}'.contains(q))).toList();
          if (items.isEmpty && phs.isEmpty) return const SizedBox.shrink();
          anyVisible = true;
          final isOpen = open.contains(school) || q.isNotEmpty;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DlGroupHead(
              title: btafsirSchools[school]!,
              count: '${arabicDigits(items.length + phs.length)} تفسير',
              open: isOpen,
              onToggle: () {
                setState(() => open.contains(school) ? open.remove(school) : open.add(school));
                if (!isOpen) _estimateGroup(school);
              },
            ),
            if (isOpen)
              DlGroupBody([
                for (final b in items) _card(b),
                for (final p in phs) _ph(p),
              ]),
          ]);
        }),
    ];
    return DlColumn([
      DlIntro('تنزيلات التفاسير', [
        dlBadges([
          dlBadge('كل التفاسير: ${arabicDigits(all.length + btafsirPlaceholders.length)}'),
          dlBadge('تم تنزيلها: ${arabicDigits(have.length)}', accent: true),
        ]),
        dlPara('تُحفظ التفاسير على الجهاز وتُقرأ منها دون اتصال بعد اكتمال التنزيل.'),
        DlInput('ابحث عن تفسير أو مؤلف...', (v) => setState(() => q = v.trim())),
      ], titleWeight: 700),
      ...groupWidgets,
      if (!anyVisible)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: dlCardDeco(),
          child: Text('لا توجد نتائج.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
        ),
    ]);
  }

  Widget _card(BTafsirBook b) {
    final p = progress[b.id];
    final saved = have.containsKey(b.id);
    final busy = p != null;
    final est = estimate[b.id];
    String size;
    if (busy) {
      size = 'جارٍ حساب الحجم التقديري...';
    } else if (isBundled(b.id)) {
      size = 'مضمّن في ملف التطبيق؛ الحفظ المحلي: ≈${_fmt(htmlEstimates[b.id] ?? 0)}';
    } else if (b.source == 'aquifer') {
      size = 'الحجم المتوقع: ≈${_fmt(htmlEstimates[b.id] ?? 0)}';
    } else if (est != null) {
      size = 'حجم تقديري ≈${_fmt(est)} (من عينة ٤ فصول)';
    } else {
      size = 'جارٍ أخذ عينة لتقدير الحجم…';
    }
    return DlCard(
      pad: const EdgeInsets.all(12),
      lineGap: 4,
      actionsAlign: AlignmentDirectional.centerStart,
      title: [
        TextSpan(text: b.nameAr),
        dlTagSpan(btafsirSchools[b.school] ?? b.school),
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsetsDirectional.only(start: 4), child: dlBadge(btafsirCoverage(b.id)))),
      ],
      lines: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: btafsirMetaLine(b)),
            if (btafsirHasLicenseLink(b)) TextSpan(text: ' صفحة الترخيص', style: TextStyle(color: AsfarPalette.accentText)),
          ]),
          style: TextStyle(fontSize: 12.5, height: 1.65, color: AsfarPalette.muted),
        ),
        if (b.note.isNotEmpty) dlLine(b.note),
        if (failed.contains(b.id))
          const Text('تعذر التنزيل. تحقق من الاتصال وأعد المحاولة.', style: TextStyle(fontSize: 12.5, height: 1.65, color: Color(0xFFEF4444))),
        if (b.attribution.isNotEmpty) dlLine('الإسناد: ${b.attribution}'),
        if (busy) ...[
          dlProgress(p),
          dlLine('${arabicDigits(pcounts[b.id]?.$1 ?? 0)} / ${arabicDigits(pcounts[b.id]?.$2 ?? 0)} جارٍ التنزيل'),
          dlLine(size),
        ] else if (saved)
          Text('✓ محفوظة على هذا الجهاز · الحجم ${_fmt(have[b.id]!)}', style: TextStyle(fontSize: 12.5, height: 1.65, color: AsfarPalette.accentText))
        else
          dlLine(size),
      ],
      actions: [
        if (busy)
          DlBtn('إيقاف', fontSize: 12.5, onTap: () => BTafsirRepo.stop(b.id))
        else if (saved)
          DlBtn('حذف', fontSize: 12.5, onTap: () => _del(b))
        else
          DlBtn('تنزيل', accent: true, icon: true, fontSize: 12.5, onTap: () => _get(b)),
      ],
    );
  }

  /// The page's .asfar-card-unavailable: one row, text on one side, the badge on the other.
  Widget _ph((String, String, String) p) => Opacity(
        opacity: .55,
        child: Container(
          padding: const EdgeInsets.all(12.8),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(TextSpan(children: [TextSpan(text: p.$2), dlTagSpan(btafsirSchools[p.$1] ?? p.$1)]),
                    style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                const SizedBox(height: 4),
                dlLine(p.$3),
              ]),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('غير متوفرة حالياً', style: TextStyle(fontSize: 12.5, height: 1.65, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
          ]),
        ),
      );
}
