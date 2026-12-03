import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/btafsir.g.dart';
import '../data/btafsir_html.dart';
import '../data/btafsir_parse.dart';
import '../data/btafsir_repo.dart';

/// One Jewish-tradition record that has text for the verse (the page's `jewish:<catalogId>:<lang>`
/// options: verse-anchored records only). The caller supplies them through [JewishCommentaryLoader]
/// because the Jewish store lives outside this file.
class JewishCommentaryEntry {
  final String id; // "jewish:<catalogId>:<lang>"
  final String nameAr; // the catalogue's Arabic name (def.nameAr)
  final String html; // the verse's text, array parts already joined with <br>
  final String lang; // record language: he, en, ...
  final String versionTitle, versionSource, license;
  const JewishCommentaryEntry({required this.id, required this.nameAr, required this.html, this.lang = 'he', this.versionTitle = '', this.versionSource = 'Sefaria', this.license = ''});
}

/// Returns the Jewish records covering (bookNo 1..66 canon order, chapter, verse); empty when none.
typedef JewishCommentaryLoader = Future<List<JewishCommentaryEntry>> Function(int bookNo, int chapter, int verse);

const _jewishSchool = 'jewish';

class _Avail {
  final BTafsirBook? def; // null for a Jewish record
  final JewishCommentaryEntry? jewish;
  final List<HItem> items; // HTML-item commentaries: ranges covering the verse
  final String? direct; // HelloAO commentaries: the verse's own entry
  final String chapterIntro, bookIntro;
  const _Avail(BTafsirBook this.def, this.items, this.direct, this.chapterIntro, this.bookIntro) : jewish = null;
  const _Avail.jewish(JewishCommentaryEntry this.jewish)
      : def = null,
        items = const [],
        direct = null,
        chapterIntro = '',
        bookIntro = '';
  bool get isJewish => jewish != null;
  bool get html => isJewish || isHtmlItem(def!.id);
  String get name => isJewish ? jewish!.nameAr : def!.nameAr;
  String get school => isJewish ? _jewishSchool : def!.school;
  String get lang => isJewish ? jewish!.lang : def!.lang;
}

/// The page's commentary-reader modal (openCommentaryPanel): every catalogue commentary is checked
/// for this verse, downloaded ones from the device and the rest online (kept in memory only),
/// then one is picked from a list grouped by school. Content is the matching items, or the verse's
/// direct entry, with collapsible chapter/book introductions and the attribution line.
class CommentaryPanel extends StatefulWidget {
  final int bookNo; // 1..66 (canon order)
  final int chapter, verse;
  final String refLabel;
  final VoidCallback? onGoDownloads;
  /// Supplies the Jewish-tradition records for the verse (the page lists them with the commentaries).
  final JewishCommentaryLoader? jewishLoader;
  const CommentaryPanel({super.key, required this.bookNo, required this.chapter, required this.verse, required this.refLabel, this.onGoDownloads, this.jewishLoader});

  static Future<void> show(BuildContext context, {required int bookNo, required int chapter, required int verse, required String refLabel, VoidCallback? onGoDownloads, JewishCommentaryLoader? jewishLoader}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AsfarPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => SizedBox(
        height: MediaQuery.of(context).size.height * .85,
        child: CommentaryPanel(bookNo: bookNo, chapter: chapter, verse: verse, refLabel: refLabel, onGoDownloads: onGoDownloads, jewishLoader: jewishLoader),
      ),
    );
  }

  @override
  State<CommentaryPanel> createState() => _CommentaryPanelState();
}

class _CommentaryPanelState extends State<CommentaryPanel> {
  bool loading = true;
  List<_Avail> available = [];
  int selected = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final code = canonBooks[widget.bookNo - 1];
    final repo = BTafsirRepo();
    final found = <_Avail>[];
    await Future.wait(btafsirBooks.map((b) async {
      try {
        if (isHtmlItem(b.id)) {
          final hb = await repo.htmlBook(b.id, code);
          if (hb == null) return;
          final items = hb.chapters.values
              .expand((l) => l)
              .where((it) =>
                  (it.fromCh < widget.chapter || (it.fromCh == widget.chapter && it.fromV <= widget.verse)) &&
                  (it.toCh > widget.chapter || (it.toCh == widget.chapter && it.toV >= widget.verse)))
              .toList()
            ..sort((a, b) => ((a.toCh - a.fromCh) * 100000 + a.toV - a.fromV).compareTo((b.toCh - b.fromCh) * 100000 + b.toV - b.fromV));
          if (items.isNotEmpty) found.add(_Avail(b, items, null, '', hb.intro));
        } else {
          final d = await repo.chapter(b.id, code, widget.chapter);
          final direct = d.verses[widget.verse];
          if (direct != null && direct.trim().isNotEmpty) found.add(_Avail(b, const [], direct, d.intro, ''));
        }
      } catch (_) {}
    }));
    found.sort((a, b) => btafsirBooks.indexOf(a.def!).compareTo(btafsirBooks.indexOf(b.def!)));
    // The page appends verse-anchored Jewish records after the commentaries (the «التقليد اليهودي» group).
    final jl = widget.jewishLoader;
    if (jl != null) {
      try {
        for (final e in await jl(widget.bookNo, widget.chapter, widget.verse)) {
          if (e.html.trim().isNotEmpty) found.add(_Avail.jewish(e));
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      available = found;
      loading = false;
    });
  }

  Future<void> _pick() async {
    final schools = <String, List<int>>{};
    for (var i = 0; i < available.length; i++) {
      schools.putIfAbsent(available[i].school, () => []).add(i);
    }
    final v = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AsfarPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .6),
          child: ListView(shrinkWrap: true, children: [
            for (final e in schools.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
                child: Text(e.key == _jewishSchool ? 'التقليد اليهودي' : (btafsirSchools[e.key] ?? e.key), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AsfarPalette.muted)),
              ),
              for (final i in e.value)
                ListTile(
                  dense: true,
                  title: Text(available[i].name, style: TextStyle(fontSize: 14, color: AsfarPalette.text)),
                  trailing: i == selected ? Icon(Icons.check, size: 18, color: AsfarPalette.accentText) : null,
                  onTap: () => Navigator.pop(c, i),
                ),
            ],
          ]),
        ),
      ),
    );
    if (v != null && mounted) setState(() => selected = v);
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
                  style: TextStyle(fontSize: 15, height: 1.85, color: muted ? AsfarPalette.muted : AsfarPalette.text),
                ),
              ),
            ),
          ),
      ];

  Widget _introBox(String title, String content, bool html, bool ltr) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            title: Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            iconColor: AsfarPalette.muted,
            collapsedIconColor: AsfarPalette.muted,
            children: [
              if (html) ..._html(content, ltr, muted: true) else Directionality(textDirection: ltr ? TextDirection.ltr : TextDirection.rtl, child: SizedBox(width: double.infinity, child: Text(content, style: TextStyle(fontSize: 14, height: 1.8, color: AsfarPalette.muted)))),
            ],
          ),
        ),
      );

  String _credit(_Avail a) {
    if (a.isJewish) {
      final j = a.jewish!;
      final base = [j.versionTitle, j.versionSource.isEmpty ? 'Sefaria' : j.versionSource].where((x) => x.isNotEmpty).join(' · ');
      return j.license.isEmpty ? base : '$base · ${j.license}';
    }
    final def = a.def!;
    final src = def.source == 'aquifer' ? 'Aquifer' : def.source == 'sword' ? 'SWORD' : 'HelloAO';
    final base = def.attribution.isNotEmpty ? def.attribution : '${def.author.isEmpty ? 'المؤلف غير محدد في بيانات المصدر' : def.author} · $src';
    final lic = def.source == 'aquifer' ? ' · CC BY-SA 4.0' : '';
    return '$base$lic';
  }

  @override
  Widget build(BuildContext context) {
    final a = available.isEmpty ? null : available[selected.clamp(0, available.length - 1)];
    final ltr = a != null && a.lang != 'ar' && a.lang != 'he';
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('التفسير · ${widget.refLabel}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
              GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                  child: Text('إغلاق', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            if (loading)
              Expanded(child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent)))
            else if (a == null)
              Expanded(
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('لا توجد تفاسير تشرح هذه الآية', style: TextStyle(color: AsfarPalette.muted)),
                    const SizedBox(height: 14),
                    GestureDetector(
                      onTap: () {
                        Navigator.pop(context);
                        widget.onGoDownloads?.call();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                        decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(12)),
                        child: Text('الانتقال إلى تنزيلات التفسير', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.onAccent)),
                      ),
                    ),
                  ]),
                ),
              )
            else ...[
              GestureDetector(
                onTap: _pick,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a.name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                        Text(a.isJewish ? 'التقليد اليهودي' : (btafsirSchools[a.def!.school] ?? ''), style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
                      ]),
                    ),
                    Icon(Icons.keyboard_arrow_down, size: 18, color: AsfarPalette.muted),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(children: [
                  if (!a.isJewish && a.def!.note.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(8)),
                      child: Text(a.def!.note, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    ),
                  if (a.chapterIntro.isNotEmpty) _introBox('مقدمة الفصل', a.chapterIntro, a.html, ltr),
                  if (a.bookIntro.isNotEmpty) _introBox('مقدمة السفر', a.bookIntro, a.html, ltr),
                  if (a.isJewish)
                    ..._html(a.jewish!.html, ltr)
                  else if (a.html)
                    for (var i = 0; i < a.items.length; i++) ...[
                      if (i > 0) Divider(height: 26, color: AsfarPalette.border),
                      if (a.items[i].title.isNotEmpty)
                        Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(a.items[i].title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.muted))),
                      ..._html(a.items[i].html, ltr),
                    ]
                  else
                    Directionality(
                      textDirection: ltr ? TextDirection.ltr : TextDirection.rtl,
                      child: SizedBox(width: double.infinity, child: Text(a.direct!, style: TextStyle(fontSize: 15, height: 1.85, color: AsfarPalette.text))),
                    ),
                  const SizedBox(height: 14),
                  Text(_credit(a), style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
                  const SizedBox(height: 10),
                ]),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
