import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/nav_target.dart';
import '../core/reading_positions.dart';
import '../core/verse_marks.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/original_lang.dart' show bookCodes;
import '../data/btafsir_parse.dart' show canonBooks;
import 'commentary_panel.dart';
import 'interlinear.dart';
import 'witnesses.dart';
import 'parallels.dart';
import '../data/refs.dart';
import '../data/related_refs.g.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;

class BibleScreen extends StatefulWidget {
  final VoidCallback onSourceBack;
  final VoidCallback? onDownloads, onCompare;
  const BibleScreen({super.key, required this.onSourceBack, this.onDownloads, this.onCompare});
  @override
  State<BibleScreen> createState() => _BibleScreenState();
}

class _BibleScreenState extends State<BibleScreen> {
  final repo = BibleRepo();
  BibleVersion ver = bibleVersions.firstWhere((v) => v.api == 'arb_gna');
  List<BibleBook> books = [];
  int bookIdx = 0;
  int chapter = 1;
  Map<int, String> verses = {};
  Map<String, String> highlights = {};
  Map<String, String> notes = {};
  bool loading = true;
  String? error;
  // The page's asfar_read_font_size_v1: default ٢٠, steps of 1, clamped ١٢–٣٤.
  double fontSize = 20;
  bool focusMode = false;
  final scroll = ScrollController();
  final verseKeys = <int, GlobalKey>{};
  // حفظ موضع القراءة (قراره، دفعة ٢ بند ٧).
  late final ReadingPositionSaver _pos = ReadingPositionSaver(
    section: 'bible',
    controller: scroll,
    label: () => books.isEmpty ? 'الكتاب المقدس' : '${books[bookIdx].name} ${arabicDigits(chapter)} · ${ver.name}',
    state: () => {'v': ver.api, 'b': bookIdx + 1, 'c': chapter},
    anchor: () => books.isEmpty ? '' : '${books[bookIdx].name} $chapter',
  );

  bool _hadTarget = false;
  Timer? _posDebounce;

  @override
  void initState() {
    super.initState();
    _hadTarget = NavTarget.bibleBook != null;
    if (_hadTarget) { bookIdx = NavTarget.bibleBook! - 1; chapter = NavTarget.bibleChapter ?? 1; NavTarget.clear(); }
    _loadFont();
    scroll.addListener(() {
      _posDebounce?.cancel();
      _posDebounce = Timer(const Duration(milliseconds: 600), _pos.saveNow);
    });
    _restorePos();
    _loadMarks();
  }

  /// يستعيد آخر موضع قراءة (ترجمة+سفر+إصحاح ثم موضع التمرير) إلا لو جاء هدف صريح.
  Future<void> _restorePos() async {
    if (!_hadTarget) {
      final r = await ReadingPositions.load('bible');
      if (r != null && mounted) {
        final st = r['state'];
        if (st is Map) {
          final api = '${st['v'] ?? ''}';
          final match = bibleVersions.where((x) => x.api == api);
          if (match.isNotEmpty) ver = match.first;
          bookIdx = ((st['b'] as num?)?.toInt() ?? 1) - 1;
          chapter = (st['c'] as num?)?.toInt() ?? 1;
        }
      }
    }
    await _load();
    if (!_hadTarget) _pos.restore();
  }

  @override
  void dispose() {
    _posDebounce?.cancel();
    _pos.dispose();
    super.dispose();
  }

  Future<void> _loadFont() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getDouble('asfar_read_font_size_v1');
    if (v != null && mounted) setState(() => fontSize = v);
  }

  Future<void> _setFont(double v) async {
    final c = v.clamp(12, 40).toDouble();
    setState(() => fontSize = c);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('asfar_read_font_size_v1', c);
  }

  Future<void> _loadMarks() async {
    final h = await VerseMarks.highlights();
    final n = await VerseMarks.notes();
    if (mounted) setState(() { highlights = h; notes = n; });
  }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      books = await repo.books(ver.bolls ? 'arb_gna' : ver.api);
      if (bookIdx >= books.length) bookIdx = 0;
      if (chapter > books[bookIdx].chapters) chapter = 1;
      final v = await repo.verses(ver, bookIdx, books[bookIdx].id, chapter);
      if (!mounted) return;
      setState(() { verses = v; loading = false; if (v.isEmpty) error = 'لا يوجد نص لهذا الإصحاح في هذه الترجمة.'; });
      _loadMarks();
      _pos.saveNow();
      Reminders.setLastReading('${books[bookIdx].name} ${arabicDigits(chapter)}');
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر تحميل النص. تحقق من الاتصال ثم أعد المحاولة.'; });
    }
  }

  /// The site's p91 «مراجع مرتبطة» overlay: lists cross-references for the verse
  /// (RelatedRefsData) with a فتح button that jumps the reader to that verse.
  void _showRelatedRefs(int book, int ch, int v) {
    final bookName = (int b) => (b >= 1 && b <= books.length) ? books[b - 1].name : 'سفر $b';
    showModalBottomSheet(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .6),
          child: FutureBuilder<List<RelatedRef>>(
            future: RelatedRefsData.forVerse(book, ch, v),
            builder: (c, snap) {
              final refs = snap.data ?? const <RelatedRef>[];
              return Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 10, 16, 6),
                  child: Row(children: [
                    Expanded(child: Text('مراجع مرتبطة بـ ${bookName(book)} $ch:$v', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
                    GestureDetector(
                      onTap: () => Navigator.pop(c),
                      child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.close, size: 18, color: AsfarPalette.muted)),
                    ),
                  ]),
                ),
                if (snap.connectionState != ConnectionState.done)
                  const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                else if (refs.isEmpty)
                  Padding(padding: const EdgeInsets.all(20), child: Text('لا توجد مراجع مرتبطة لهذه الآية.', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)))
                else
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: refs.length,
                      itemBuilder: (c, i) {
                        final r = refs[i];
                        return ListTile(
                          dense: true,
                          title: Text('${bookName(r.b)} ${r.ch}:${r.v1}${r.v2 > r.v1 ? '–${r.v2}' : ''}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                          trailing: TextButton(
                            onPressed: () {
                              Navigator.pop(c);
                              setState(() { bookIdx = r.b - 1; chapter = r.ch; });
                              _load().then((_) {
                                final key = verseKeys[r.v1];
                                if (key?.currentContext != null) {
                                  Scrollable.ensureVisible(key!.currentContext!, duration: const Duration(milliseconds: 250), alignment: .3);
                                }
                              });
                            },
                            child: const Text('فتح'),
                          ),
                        );
                      },
                    ),
                  ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  /// The page's asfar-option-sheet: anchored popover with a title bar (×), a
  /// "تصفية سريعة..." filter field and a list of rows (label + optional sub +
  /// ✓ on the selected one). Rendered as a bottom sheet in the app.
  Future<T?> _choiceSheet<T>(String title, List<(String, String, T)> items, T? selected) => showModalBottomSheet<T>(
        context: context,
        backgroundColor: AsfarPalette.card,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
        builder: (c) {
          var filter = '';
          return StatefulBuilder(builder: (c, setS) {
            final shown = [for (final i in items) if (filter.isEmpty || i.$1.contains(filter)) i];
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .6),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 10, 16, 6),
                    child: Row(children: [
                      Expanded(child: Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
                      GestureDetector(
                        onTap: () => Navigator.pop(c),
                        child: Padding(padding: EdgeInsets.all(6), child: Icon(Icons.close, size: 18, color: AsfarPalette.muted)),
                      ),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    child: TextField(
                      onChanged: (v) => setS(() => filter = v),
                      style: TextStyle(fontSize: 13, color: AsfarPalette.text),
                      decoration: const InputDecoration(hintText: 'تصفية سريعة...', isDense: true),
                    ),
                  ),
                  Flexible(
                    child: ListView(shrinkWrap: true, children: [
                      for (final i in shown)
                        InkWell(
                          onTap: () => Navigator.pop(c, i.$3),
                          child: Container(
                            color: i.$3 == selected ? AsfarPalette.accent.withValues(alpha: .18) : null,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                            child: Row(children: [
                              SizedBox(width: 20, child: i.$3 == selected ? Icon(Icons.check, size: 16, color: AsfarPalette.accent) : null),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(i.$1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                                  if (i.$2.isNotEmpty) Text(i.$2, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                    ]),
                  ),
                ]),
              ),
            );
          });
        },
      );

  /// A brick-layout dropdown field (neu-select ds-dd): rounded-14 inset box
  /// with a chevron, 38px tall like the page's pick buttons.
  Widget _field(String t, VoidCallback f, {double? w}) => GestureDetector(
        onTap: f,
        child: Container(
          width: w, height: 38, padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
          ]),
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

  /// ds-pager-btn with the arrow icon on the text's outer side, like the page.
  Widget _navBtn(String t, VoidCallback? f, {required bool arrowFirst}) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (arrowFirst) ...[svgIcon('back', f == null ? AsfarPalette.muted : AsfarPalette.text, 15), const SizedBox(width: 6)],
            Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
            if (!arrowFirst) ...[const SizedBox(width: 6), Transform.flip(flipX: true, child: svgIcon('back', f == null ? AsfarPalette.muted : AsfarPalette.text, 15))],
          ]),
        ),
      );

  void _step(int d) {
    var b = bookIdx, c = chapter + d;
    if (c < 1) {
      if (b == 0) return;
      b--; c = books[b].chapters;
    } else if (c > books[b].chapters) {
      if (b >= books.length - 1) return;
      b++; c = 1;
    }
    bookIdx = b; chapter = c;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final book = books.isEmpty ? null : books[bookIdx];
    final dir = ver.rtl ? TextDirection.rtl : TextDirection.ltr;
    return ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      SizedBox(
        height: 36,
        child: Row(children: [
          GestureDetector(
            onTap: widget.onSourceBack,
            child: Container(
              height: 36, padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                svgIcon('back', AsfarPalette.text, 16),
                const SizedBox(width: 8),
                Text('اختيار المصدر', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
              ]),
            ),
          ),
          const Spacer(),
          Text('الكتاب المقدس', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 12),
      if (!focusMode) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(children: [
            // The page's full-width primary translation button (ds-dd-primary).
            GestureDetector(
              onTap: () async {
                final v = await _choiceSheet<BibleVersion>('اختر ترجمة للقراءة المتصلة', [for (final x in bibleVersions) (x.name, '${x.api} • ${x.rtl ? "RTL" : "LTR"}', x)], ver);
                if (v != null) { ver = v; _load(); }
              },
              child: Container(
                height: 44, padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text(ver.name, textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
                  Icon(Icons.keyboard_arrow_down, size: 18, color: AsfarPalette.muted),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _field(book?.name ?? '', () async {
                if (books.isEmpty) return;
                final i = await _choiceSheet<int>('اختر السفر', [for (var k = 0; k < books.length; k++) (books[k].name, '${arabicDigits(books[k].chapters)} إصحاح', k)], bookIdx);
                if (i != null) { bookIdx = i; chapter = 1; _load(); }
              })),
              const SizedBox(width: 8),
              _field('إصحاح ${arabicDigits(chapter)}', () async {
                if (book == null) return;
                final c = await _choiceSheet<int>('اختر الإصحاح', [for (var k = 1; k <= book.chapters; k++) (arabicDigits(k), '', k)], chapter);
                if (c != null) { chapter = c; _load(); }
              }, w: 110),
              const SizedBox(width: 8),
              _field('اختر العدد (${arabicDigits(verses.length)})', () async {
                if (verses.isEmpty) return;
                final v = await _choiceSheet<int>('اختر العدد', [('الكل', '', 0), for (final k in verses.keys) (arabicDigits(k), '', k)], null);
                if (v != null && v > 0) {
                  final key = verseKeys[v];
                  if (key != null && key.currentContext != null) Scrollable.ensureVisible(key.currentContext!, duration: const Duration(milliseconds: 250), alignment: .3);
                }
              }, w: 118),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              // فحص لغوي pill (the page's data-asfar20-inspector button).
              GestureDetector(
                onTap: books.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => Scaffold(backgroundColor: AsfarPalette.bg, body: SafeArea(child: InterlinearScreen(code: bookCodes[bookIdx], chapter: chapter, onBack: () => Navigator.of(context).pop()))))),
                child: Container(
                  height: 38, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text('فحص لغوي', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  height: 38, padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Row(children: [
                    Text('حجم نص القراءة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    const Spacer(),
                    _round('−', fontSize <= 12 ? null : () => _setFont(fontSize - 1)),
                    SizedBox(width: 28, child: Center(child: Text(arabicDigits(fontSize.round()), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accent)))),
                    _round('＋', fontSize >= 40 ? null : () => _setFont(fontSize + 1)),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: () => setState(() => focusMode = !focusMode),
                child: Container(
                  width: 40, height: 40, alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Icon(Icons.center_focus_strong, size: 20, color: AsfarPalette.text),
                ),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 6),
        Text('اضغط على كل عدد تريد إضافته إلى مجموعة المقارنة، ويمكنك تحديد أعداد متعددة', style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
        const SizedBox(height: 10),
      ] else ...[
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
      ],
      Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (loading) Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
          if (error != null) Padding(padding: EdgeInsets.all(24), child: Text(error!, style: TextStyle(color: AsfarPalette.muted))),
          if (!loading && error == null) ...[
            Container(
              padding: const EdgeInsets.only(bottom: 12),
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
              child: Text('${book!.name} — الإصحاح ${arabicDigits(chapter)}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ),
            Directionality(
              textDirection: dir,
              child: Text.rich(
                TextSpan(children: [
                  for (final e in verses.entries) ...[
                    ...() {
                      final noteKey = '${ver.api}|${bookIdx + 1}|$chapter|${e.key}';
                      final refLabel = '${books.isEmpty ? '' : books[bookIdx].name} $chapter : ${e.key}';
                      final openCommentary = bookIdx < canonBooks.length
                          ? () => CommentaryPanel.show(context, bookNo: bookIdx + 1, chapter: chapter, verse: e.key, refLabel: refLabel, onGoDownloads: widget.onDownloads)
                          : null;
                      verseKeys[e.key] = verseKeys[e.key] ?? GlobalKey();
                      void openActions() => VerseMarks.showActions(
                            context, noteKey, refLabel,
                            bookName: books.isEmpty ? '' : books[bookIdx].name, chapter: chapter, verse: e.key,
                            versionName: ver.name,
                            onChanged: _loadMarks,
                            onCommentary: openCommentary,
                            onInterlinear: () => Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => Scaffold(backgroundColor: AsfarPalette.bg, body: SafeArea(child: InterlinearScreen(code: bookCodes[bookIdx], chapter: chapter, onBack: () => Navigator.of(context).pop()))))),
                            onWitnesses: () => Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => WitnessesScreen(bookIdx: bookIdx, osis: books[bookIdx].id, bookName: books[bookIdx].name, chapter: chapter, verse: e.key))),
                            onRelatedRefs: () => _showRelatedRefs(bookIdx + 1, chapter, e.key),
                            onParallelSet: () => showParallelSetEditor(context, refEditorText(Ref('bible', b: bookIdx + 1, ch: chapter, v1: e.key))),
                            onDiffTable: widget.onCompare == null ? null : () {
                              NavTarget.compareBook = bookIdx;
                              NavTarget.compareChapter = chapter;
                              NavTarget.compareVerse = e.key;
                              NavTarget.compareShowDiff = true;
                              widget.onCompare!();
                            });
                          final noted = (notes[noteKey] ?? '').isNotEmpty;
                          final hi = highlights[noteKey];
                          // نص متصل زي الموقع والقرآن (قراره، دفعة ٢ بند ٦): رقاقة الرقم والتمييز داخل التدفق.
                          return [
                            // مرساة صفرية تحمل مفتاح العدد للتمرير إليه (المرتبطة/اختيار العدد).
                            WidgetSpan(
                              alignment: PlaceholderAlignment.baseline,
                              baseline: TextBaseline.alphabetic,
                              child: SizedBox(width: 0, height: 0, key: verseKeys[e.key]),
                            ),
                            TextSpan(
                              text: '﴿${ver.rtl ? arabicDigits(e.key) : e.key}﴾ ',
                              style: TextStyle(fontSize: fontSize * .78, height: 2.2, color: noted ? VerseMarks.noteIndicator(AsfarPalette.accent) : AsfarPalette.accent, fontWeight: noted ? FontWeight.w800 : FontWeight.w400),
                              recognizer: TapGestureRecognizer()..onTap = openActions,
                            ),
                            TextSpan(
                              text: e.value.endsWith(' ') ? e.value : '${e.value} ',
                              style: TextStyle(fontSize: fontSize, height: 2.2, color: AsfarPalette.text, backgroundColor: hi != null ? VerseMarks.colors[hi] : null),
                            ),
                          ];
                    }(),
                  ],
                ]),
                textAlign: TextAlign.justify,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.only(top: 16),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: AsfarPalette.border))),
              child: Row(children: [
                Expanded(child: _navBtn('الإصحاح السابق', (bookIdx == 0 && chapter == 1) ? null : () => _step(-1), arrowFirst: true)),
                const SizedBox(width: 6),
                Expanded(child: _navBtn('الإصحاح التالي', (bookIdx == books.length - 1 && chapter == books[bookIdx].chapters) ? null : () => _step(1), arrowFirst: false)),
              ]),
            ),
          ],
        ]),
      ),
    ]);
 }
}
