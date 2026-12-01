import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../core/nav_target.dart';
import '../core/verse_marks.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/original_lang.dart' show bookCodes;
import '../data/btafsir_parse.dart' show canonBooks;
import 'commentary_panel.dart';
import 'interlinear.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;

class BibleScreen extends StatefulWidget {
  final VoidCallback onSourceBack;
  final VoidCallback? onDownloads;
  const BibleScreen({super.key, required this.onSourceBack, this.onDownloads});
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
  bool loading = true;
  String? error;
  double fontSize = 17;

  @override
  void initState() {
    super.initState();
    if (NavTarget.bibleBook != null) { bookIdx = NavTarget.bibleBook! - 1; chapter = NavTarget.bibleChapter ?? 1; NavTarget.clear(); }
    _load();
    _loadMarks();
  }

  Future<void> _loadMarks() async {
    final h = await VerseMarks.highlights();
    if (mounted) setState(() => highlights = h);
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
      Reminders.setLastReading('${books[bookIdx].name} ${arabicDigits(chapter)}');
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر تحميل النص. تحقق من الاتصال ثم أعد المحاولة.'; });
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

  Widget _round(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 32, height: 32, alignment: Alignment.center,
          decoration: const BoxDecoration(color: AsfarPalette.card, shape: BoxShape.circle),
          child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
      );

  Widget _navBtn(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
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
          const Text('الكتاب المقدس', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          _field('الترجمة: ${ver.shortName}', () async {
            final v = await _sheet<BibleVersion>([for (final x in bibleVersions) (x.name, x)]);
            if (v != null) { ver = v; _load(); }
          }),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _field(book?.name ?? '', () async {
              if (books.isEmpty) return;
              final i = await _sheet<int>([for (var k = 0; k < books.length; k++) (books[k].name, k)]);
              if (i != null) { bookIdx = i; chapter = 1; _load(); }
            })),
            const SizedBox(width: 10),
            _field('إصحاح ${arabicDigits(chapter)}', () async {
              if (book == null) return;
              final c = await _sheet<int>([for (var k = 1; k <= book.chapters; k++) ('إصحاح ${arabicDigits(k)}', k)]);
              if (c != null) { chapter = c; _load(); }
            }, w: 130),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            height: 38,
            child: Row(children: [
              Container(
                width: 177, height: 38, padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Row(children: [
                  const SizedBox(width: 6),
                  const Text('حجم الخط', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                  const Spacer(),
                  _round('−', () => setState(() => fontSize = (fontSize - 1).clamp(12, 40))),
                  SizedBox(width: 30, child: Center(child: Text(arabicDigits(fontSize.round()), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)))),
                  _round('＋', () => setState(() => fontSize = (fontSize + 1).clamp(12, 40))),
                ]),
              ),
              const Spacer(),
              GestureDetector(
                onTap: books.isEmpty ? null : () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => Scaffold(backgroundColor: AsfarPalette.bg, body: SafeArea(child: InterlinearScreen(code: bookCodes[bookIdx], chapter: chapter, onBack: () => Navigator.of(context).pop()))))),
                child: Container(
                  height: 38, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: const Text('اللغة الأصلية', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                ),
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
          if (!loading && error == null)
            Directionality(
              textDirection: dir,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final e in verses.entries)
                  Builder(builder: (context) {
                    final noteKey = '${ver.api}|${bookIdx + 1}|$chapter|${e.key}';
                    final hi = highlights[noteKey];
                    final refLabel = '${books.isEmpty ? '' : books[bookIdx].name} $chapter : ${e.key}';
                    // The page's «تفسير» verse action: opens the commentary panel on this verse.
                    final openCommentary = bookIdx < canonBooks.length
                        ? () => CommentaryPanel.show(context, bookNo: bookIdx + 1, chapter: chapter, verse: e.key, refLabel: refLabel, onGoDownloads: widget.onDownloads)
                        : null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GestureDetector(
                        onLongPress: () => VerseMarks.showActions(
                          context, noteKey, refLabel,
                          onChanged: _loadMarks,
                          onCommentary: openCommentary,
                        ),
                        child: Container(
                          decoration: BoxDecoration(
                            color: hi != null ? VerseMarks.colors[hi] : null,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
                          child: Text.rich(TextSpan(children: [
                            TextSpan(
                              text: '${ver.rtl ? arabicDigits(e.key) : e.key} ',
                              style: TextStyle(fontSize: fontSize * .7, color: AsfarPalette.accent, fontWeight: FontWeight.w700),
                              recognizer: TapGestureRecognizer()..onTap = () => VerseMarks.showActions(
                                context, noteKey, refLabel,
                                onChanged: _loadMarks,
                                onCommentary: openCommentary,
                              ),
                            ),
                            TextSpan(text: e.value, style: TextStyle(fontSize: fontSize, height: 1.9, color: AsfarPalette.text)),
                          ])),
                        ),
                      ),
                    );
                  }),
              ]),
            ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _navBtn('الإصحاح السابق', books.isEmpty || (bookIdx == 0 && chapter == 1) ? null : () => _step(-1))),
            const SizedBox(width: 6),
            Expanded(child: _navBtn('الإصحاح التالي', books.isEmpty || (bookIdx == books.length - 1 && chapter == books[bookIdx].chapters) ? null : () => _step(1))),
          ]),
        ]),
      ),
    ]);
  }
}
