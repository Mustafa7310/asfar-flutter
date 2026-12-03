import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/original_bridge.g.dart';
import '../data/original_lang.dart';
import '../data/quran_repo.dart' show arabicDigits;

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
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(c).size.height * .7,
          child: ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: bookCodes.length,
            itemBuilder: (_, i) => InkWell(
              onTap: () => Navigator.pop(c, i),
              borderRadius: BorderRadius.circular(14),
              child: Container(
                height: 46,
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Text(bookNamesAr[i], style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: i == _bi ? Theme.of(context).colorScheme.primary : AsfarPalette.text)),
              ),
            ),
          ),
        ),
      ),
    );
    if (picked != null) _go(bookCodes[picked], 1);
  }

  Future<void> _pickChapter() async {
    final n = bookChapters[_bi];
    final acc = Theme.of(context).colorScheme.primary;
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AsfarPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(c).size.height * .5,
          child: GridView.builder(
            padding: const EdgeInsets.all(14),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 6, mainAxisSpacing: 8, crossAxisSpacing: 8),
            itemCount: n,
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => Navigator.pop(c, i + 1),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(color: i + 1 == chapter ? acc : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Text(arabicDigits(i + 1), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: i + 1 == chapter ? AsfarPalette.onAccent : AsfarPalette.text)),
              ),
            ),
          ),
        ),
      ),
    );
    if (picked != null) _go(code, picked);
  }

  Widget _chipBtn(String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        ),
      );

  void _showWord(OrigWord w) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => _WordSheet(w: w, onGo: (code, ch, v) { Navigator.pop(c); _go(code, ch); }),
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
                                      child: Wrap(spacing: 6, runSpacing: 8, children: [for (final w in e.value) _wordTile(w, nt)]),
                                    ),
                                  ]),
                                ),
                            ],
                          ),
      ),
    ]);
  }

  Widget _wordTile(OrigWord w, bool nt) => GestureDetector(
        onTap: () => _showWord(w),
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

class _WordSheet extends StatefulWidget {
  final OrigWord w;
  final void Function(String code, int ch, int v) onGo;
  const _WordSheet({required this.w, required this.onGo});
  @override
  State<_WordSheet> createState() => _WordSheetState();
}

class _WordSheetState extends State<_WordSheet> {
  LexEntry? lex;
  List<String>? occ;
  double? occProgress;
  bool occOnline = false;

  @override
  void initState() {
    super.initState();
    final w = widget.w;
    OriginalLang.lookup(w.strongId).then((l) { if (mounted) setState(() => lex = l); });
    OriginalLang.ready().then((r) { if (mounted) setState(() => occOnline = !r); });
    OriginalLang.occurrences(w.strongId, onProgress: (f) { if (mounted) setState(() => occProgress = f); }).then((o) { if (mounted) setState(() => occ = o); });
  }

  Widget _row(String k, String v) => v.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            const SizedBox(height: 2),
            Text(v, style: TextStyle(fontSize: 14, height: 1.6, color: AsfarPalette.text)),
          ]),
        );

  @override
  Widget build(BuildContext context) {
    final w = widget.w;
    final acc = Theme.of(context).colorScheme.primary;
    final bridge = originalBridge[w.base] ?? originalBridge[w.rootId];
    final grammar = w.nt ? decodeGrk(w.morph) : decodeHeb(w.morph);
    final entry = lex;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .8),
        child: ListView(padding: const EdgeInsets.all(18), children: [
          Text(w.orig, style: TextStyle(fontFamily: w.nt ? null : 'AsfarHebrew', fontSize: 26, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 12),
          _row('النطق', w.translit),
          _row('المعنى (إنجليزي)', '${w.gloss}${entry != null && entry.gloss.isNotEmpty ? ' · ${entry.gloss}' : ''}'),
          _row('رقم سترونج', w.strongId),
          _row('المدخل المعجمي', '${entry?.lemma.isNotEmpty == true ? entry!.lemma : (w.nt ? w.root : w.rootId)} ${entry != null && entry.translit.isNotEmpty ? '(${entry.translit})' : ''}'),
          _row('التحليل الصرفي', grammar),
          _row('المعجم', entry?.def ?? ''),
          if (bridge != null) _row('مقابل عربي', '${bridge[1]} · ${bridge[2]}\n${bridge[3]}'),
          if (w.nt) _row('الطبعات', w.editions),
          if (w.nt) _row('قراءات مختلفة', w.variants),
          _row('الورود', occ == null ? (occProgress == null ? 'جارٍ العد...' : 'جارٍ العد... ${arabicDigits((occProgress! * 100).round())}٪') : '${arabicDigits(occ!.length)} آية فيها هذا الجذر (${w.base}) ${occOnline ? 'عبر القراءة من الإنترنت' : 'في الحزمة المنزّلة'}'),
          if (occ != null)
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final k in occ!.take(300))
                GestureDetector(
                  onTap: () {
                    final p = k.split('|');
                    final cv = p[1].split(':');
                    widget.onGo(p[0], int.parse(cv[0]), int.parse(cv[1]));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: Text('${bookNamesAr[bookCodes.indexOf(k.split('|').first)]} ${arabicDigits(int.parse(k.split('|')[1].split(':')[0]))}:${arabicDigits(int.parse(k.split('|')[1].split(':')[1]))}', style: TextStyle(fontSize: 12, color: acc)),
                  ),
                ),
            ]),
          if (occ != null && occ!.length > 300) Padding(padding: const EdgeInsets.only(top: 8), child: Text('+${arabicDigits(occ!.length - 300)}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        ]),
      ),
    );
  }
}
