import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import '../core/theme.dart';
import '../data/original_bridge.g.dart';
import '../data/original_lang.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'lexical_card.dart' show showLexicalInspect;

/// Original-language interlinear (Hebrew OT / Greek NT) from the downloaded pack.
/// Open it from a verse action with InterlinearScreen(code: 'Gen', chapter: 1, verse: 1).
class InterlinearScreen extends StatefulWidget {
  final String code;
  final int chapter;
  final int? verse;
  final VoidCallback? onBack;
  const InterlinearScreen({super.key, this.code = 'Gen', this.chapter = 1, this.verse, this.onBack});
  @override
  State<InterlinearScreen> createState() => _InterlinearScreenState();
}

class _InterlinearScreenState extends State<InterlinearScreen> {
  // Opened without a valid reference: always Genesis 1 (web showOverlay default), never a leftover position.
  late String code = bookCodes.contains(widget.code) ? widget.code : 'Gen';
  late int chapter = (bookCodes.contains(widget.code) && widget.chapter >= 1 && widget.chapter <= bookChapters[bookCodes.indexOf(widget.code)]) ? widget.chapter : 1;
  Map<int, List<OrigWord>>? verses;
  bool? ready;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { ready = null; verses = null; });
    final r = await OriginalLang.ready();
    // Not downloaded: read the shards online (web 0.11.0 behaviour) before giving up.
    final v = await OriginalLang.chapter(code, chapter);
    if (!mounted) return;
    setState(() { ready = r || v.isNotEmpty; verses = v; });
  }

  int get _bi => bookCodes.indexOf(code);

  void _go(String c, int ch) {
    setState(() { code = c; chapter = ch; });
    _load();
  }

  Future<void> _pickBook() async {
    final picked = await showLightMenuAtTap<int>(context, [for (var i = 0; i < bookCodes.length; i++) (bookNamesAr[i], i)], selected: _bi, search: true);
    if (picked != null) _go(bookCodes[picked], 1);
  }

  Future<void> _pickChapter() async {
    final n = bookChapters[_bi];
    final picked = await showLightMenuAtTap<int>(context, [for (var i = 1; i <= n; i++) (arabicDigits(i), i)], selected: chapter, width: 120);
    if (picked != null) _go(code, picked);
  }

  Widget _chipBtn(String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: IntrinsicWidth(child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        )),
      );

  /// الكلمة تفتح البطاقة اللغوية المشتركة نفسها التي تفتح من القرآن والمقارنة،
  /// مع رقم سترونج ورمز الصرف المثبتين في الحزمة، فلا حاجة إلى محاذاة تخمينية.
  void _showWord(OrigWord w, int verseNo, List<OrigWord> words) {
    showLexicalInspect(
      context,
      word: w.orig,
      language: w.nt ? 'grc' : 'he',
      label: '${bookNamesAr[_bi]} ${arabicDigits(chapter)} : ${arabicDigits(verseNo)}',
      contextText: words.map((x) => x.orig).join(' '),
      section: 'original',
      fullText: words.map((x) => x.orig).join(' '),
      wordIndex: words.indexOf(w),
      strongIds: [if (w.strongId.isNotEmpty) w.strongId],
      morphCode: w.morph,
      gloss: w.gloss,
      arabicCounterpart: () {
        final b = originalBridge[w.base] ?? originalBridge[w.rootId];
        if (b == null) return null;
        return '${b[1]} · ${b[2]}\n${b[3]}';
      }(),
      onGoVerse: (code, ch, v) => _go(code, ch),
    );
  }

  @override
  Widget build(BuildContext context) {
    final acc = Theme.of(context).colorScheme.primary;
    final nt = isNt(code);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Row(children: [
          Expanded(child: _chipBtn(bookNamesAr[_bi], _pickBook)),
          const SizedBox(width: 8),
          _chipBtn('الإصحاح ${arabicDigits(chapter)}', _pickChapter),
        ]),
      ),
      Expanded(
        child: ready == null
            ? const Center(child: CircularProgressIndicator())
            : ready == false
                ? Center(child: Padding(padding: EdgeInsets.all(28), child: Text('حزمة اللغة الأصلية غير منزّلة وتعذّرت قراءتها عبر الإنترنت. نزّلها من التنزيلات ← التحليل اللغوي.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.8, color: AsfarPalette.muted))))
                : verses == null
                    ? const Center(child: CircularProgressIndicator())
                    : verses!.isEmpty
                        ? Center(child: Text('لا توجد بيانات لهذا الإصحاح في الحزمة (قد يختلف الترقيم في النص الأصلي).', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)))
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                            children: [
                              for (final e in (verses!.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
                                Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: AsfarPalette.card,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: e.key == widget.verse && code == widget.code && chapter == widget.chapter ? acc : AsfarPalette.border),
                                  ),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text('${arabicDigits(chapter)}:${arabicDigits(e.key)}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: acc)),
                                    const SizedBox(height: 8),
                                    Directionality(
                                      textDirection: nt ? TextDirection.ltr : TextDirection.rtl,
                                      child: Wrap(spacing: 6, runSpacing: 8, children: [for (final w in e.value) _wordTile(w, nt, e.key, e.value)]),
                                    ),
                                  ]),
                                ),
                            ],
                          ),
      ),
    ]);
  }

  Widget _wordTile(OrigWord w, bool nt, int verseNo, List<OrigWord> words) => GestureDetector(
        onTap: () => _showWord(w, verseNo, words),
        child: Container(
          constraints: const BoxConstraints(minWidth: 54),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(w.orig, style: TextStyle(fontFamily: nt ? null : 'AsfarHebrew', fontSize: 18, color: AsfarPalette.text)),
            Text(w.translit, style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
            Text(w.gloss, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
          ]),
        ),
      );
}
