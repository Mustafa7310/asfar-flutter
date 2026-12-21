import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../data/lexical.dart';
import '../data/original_lang.dart' show OriginalLang, bookCodes, bookNamesAr;
import '../data/quran_repo.dart' show arabicDigits;
import 'abd.dart' show AbdBridge;
import '../core/log.dart';

/// يحسب فهرس الكلمة المنقورة داخل LexicalService.tokens(fullText):
/// نرتّب ظهور الكلمة بين الكلمات المعروضة ثم نأخذ الظهور الموازي له بين الرموز.
int? lexicalWordIndex(String fullText, List<String> shownWords, int tappedIndex) {
  if (tappedIndex < 0 || tappedIndex >= shownWords.length) return null;
  final clean = RegExp(r"[\p{L}\p{M}]+(?:['’־-][\p{L}\p{M}]+)*", unicode: true);
  String cl(String s) => clean.firstMatch(s)?.group(0) ?? s;
  final target = cl(shownWords[tappedIndex]);
  if (target.isEmpty) return null;
  var ordinal = 0;
  for (var i = 0; i < tappedIndex; i++) {
    if (cl(shownWords[i]) == target) ordinal++;
  }
  final toks = LexicalService.tokens(fullText);
  var seen = -1;
  for (var i = 0; i < toks.length; i++) {
    final w = toks[i][0]!;
    if (w == target || LexicalService.norm(w) == LexicalService.norm(target)) {
      seen++;
      if (seen == ordinal) return i;
    }
  }
  return null;
}

/// البطاقة اللغوية المشتركة (renderLexical في الموقع): تُفتح فورًا وتتحدّث بعد كل مرحلة جلب.
/// هي نفسها في القرآن والمقارنة واللغة الأصلية، و«الورود» ينقلك إلى الآية حين يعرف المستدعي كيف.
Future<void> showLexicalInspect(
  BuildContext context, {
  required String word,
  required String language,
  required String label,
  required String contextText,
  String section = '',
  String? bookCode,
  int? chapter,
  int? verse,
  int? surah,
  String? versionApi,
  String? fullText,
  int? wordIndex,
  List<String>? strongIds,
  String? morphCode,
  String? gloss,
  String? arabicCounterpart,
  VoidCallback? onSendToAbd,
  /// يُستدعى حين تكون الترجمة المفتوحة غير موسومة: يفتح الموضع نفسه في ترجمة موسومة.
  VoidCallback? onOpenTagged,
  void Function(String code, int chapter, int verse)? onGoVerse,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void toast(String t) => messenger.showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 1)));

  LexicalEntry? latest;
  void Function(void Function())? sheetSet;
  final expanded = <String>{};
  List<String>? occurrences;
  double? occProgress;
  // يبدأ الجلب فورًا؛ البطاقة تعرض «جارٍ جلب المعجم…» ثم تتحدث مع onUpdate.
  final fut = LexicalService.inspect(
    word: word,
    language: language,
    label: label,
    context: contextText,
    section: section,
    bookCode: bookCode,
    chapter: chapter,
    verse: verse,
    surah: surah,
    versionApi: versionApi,
    fullText: fullText,
    wordIndex: wordIndex,
    presetIds: strongIds,
    morphCode: morphCode,
    gloss: gloss,
    arabicCounterpart: arabicCounterpart,
    onUpdate: (e) {
      latest = e;
      final s = sheetSet;
      if (s != null) s(() {});
    },
  );

  Widget pill(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: IntrinsicWidth(child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        )),
      );

  // النص العربي والعبراني من اليمين، واليوناني واللاتيني من اليسار.
  TextDirection dirOf(String v) {
    final latin = RegExp(r'[A-Za-z]').allMatches(v).length;
    final semitic = RegExp(r'[\u0590-\u05ff\u0600-\u06ff]').allMatches(v).length;
    return latin > semitic ? TextDirection.ltr : TextDirection.rtl;
  }

  String verseLabel(String key) {
    final p = key.split('|');
    if (p.length < 2) return key;
    final cv = p[1].split(':');
    final bi = bookCodes.indexOf(p[0]);
    final name = bi >= 0 ? bookNamesAr[bi] : p[0];
    return '$name ${arabicDigits(int.tryParse(cv[0]) ?? 0)}:${arabicDigits(int.tryParse(cv[1]) ?? 0)}';
  }

  await showModalBottomSheet(
    context: context,
    backgroundColor: AsfarPalette.card,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (c) => StatefulBuilder(
      builder: (c, setS) {
        sheetSet = setS;
        final e = latest;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .8),
            child: ListView(padding: const EdgeInsets.all(18), children: [
              Text('البطاقة اللغوية', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              const SizedBox(height: 12),
              if (e == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent)),
                )
              else ...[
                for (final f in e.fields())
                  Builder(builder: (_) {
                    const limit = 1200;
                    final open = expanded.contains(f.key);
                    final long = f.value.length > limit;
                    final shown = long && !open ? '${f.value.substring(0, limit)}…' : f.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(f.key, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                        const SizedBox(height: 2),
                        Directionality(
                          textDirection: dirOf(shown),
                          child: SizedBox(width: double.infinity, child: Text(shown, style: TextStyle(fontSize: 14, height: 1.6, color: AsfarPalette.text))),
                        ),
                        if (long)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: pill(open ? 'أقل' : 'المزيد', () {
                              setS(() {
                                if (open) {
                                  expanded.remove(f.key);
                                } else {
                                  expanded.add(f.key);
                                }
                              });
                            }),
                          ),
                      ]),
                    );
                  }),
                if (e.untaggedTranslation) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 4, bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AsfarPalette.inset,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AsfarPalette.border),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('هذه الترجمة لا تحمل بيانات موضعية لكل كلمة، فلا مادة معجمية لهذا اللفظ فيها. لا تُخمَّن المحاذاة: الموضع يُنسب إلى الكلمة في ترجمة موسومة فقط.',
                          style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
                      if (onOpenTagged != null) ...[
                        const SizedBox(height: 8),
                        pill('افتح الموضع في فاندايك الموسومة (SVD)', () {
                          Navigator.pop(c);
                          onOpenTagged();
                        }),
                      ],
                    ]),
                  ),
                ],
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (onGoVerse != null && e.strongIds.isNotEmpty)
                    pill(occurrences == null ? 'الورود' : 'الورود (${arabicDigits(occurrences!.length)})', () async {
                      if (occurrences != null) return;
                      final id = e.strongIds.first;
                      setS(() => occProgress = 0);
                      final got = await OriginalLang.occurrences(id, onProgress: (f) {
                        if (c.mounted) setS(() => occProgress = f);
                      });
                      if (!c.mounted) return;
                      setS(() {
                        occurrences = got;
                        occProgress = null;
                      });
                    }),
                  pill('نسخ البطاقة', () async {
                    await Clipboard.setData(ClipboardData(text: e.text()));
                    toast('تم النسخ');
                  }),
                  pill('إضافة إلى الملاحظات', () async {
                    await LexicalService.saveNote(e);
                    toast('حُفظت البطاقة في الملاحظات البحثية.');
                  }),
                  pill('إرسال إلى المساعد · تجريبي', () {
                    Navigator.pop(c);
                    AbdBridge.ask(LexicalService.assistantDraft(e));
                    onSendToAbd?.call();
                  }),
                  pill(contextAnalysisButtonLabel, () async {
                    final yes = await showDialog<bool>(
                      context: c,
                      builder: (d) => AlertDialog(
                        backgroundColor: AsfarPalette.card,
                        title: Text(contextAnalysisDecisionTitle, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                        content: Text(contextAnalysisDecisionBody, style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.text)),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(d, false), child: Text('إلغاء', style: TextStyle(color: AsfarPalette.muted))),
                          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(contextAnalysisButtonLabel, style: TextStyle(color: AsfarPalette.accentText))),
                        ],
                      ),
                    );
                    if (yes == true) {
                      if (c.mounted) Navigator.pop(c);
                      AbdBridge.ask(LexicalService.contextAnalysisPrompt(e));
                      onSendToAbd?.call();
                    }
                  }),
                ]),
                if (occProgress != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text('جارٍ عدّ الورود… ${arabicDigits((occProgress! * 100).round())}٪',
                        style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                  ),
                if (occurrences != null) ...[
                  const SizedBox(height: 12),
                  Text('الورود', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final k in occurrences!.take(120))
                      GestureDetector(
                        onTap: onGoVerse == null
                            ? null
                            : () {
                                final p = k.split('|');
                                if (p.length < 2) return;
                                final cv = p[1].split(':');
                                final ch = int.tryParse(cv[0]) ?? 0;
                                final v = int.tryParse(cv[1]) ?? 0;
                                if (p[0].isEmpty || ch == 0) return;
                                Navigator.pop(c);
                                onGoVerse(p[0], ch, v);
                              },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                          child: Text(verseLabel(k), style: TextStyle(fontSize: 12, color: AsfarPalette.accentText)),
                        ),
                      ),
                    if (occurrences!.length > 120)
                      Text('+${arabicDigits(occurrences!.length - 120)}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  ]),
                ],
              ],
            ]),
          ),
        );
      },
    ),
  );
  sheetSet = null;
  await fut;
}

/// قسم «بطاقات لغوية محفوظة» في صفحة الملاحظات (renderResearchNotes في الموقع).
class LexicalNotesSection extends StatefulWidget {
  const LexicalNotesSection({super.key});
  @override
  State<LexicalNotesSection> createState() => _LexicalNotesSectionState();
}

class _LexicalNotesSectionState extends State<LexicalNotesSection> {
  List<LexicalNote> notes = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final n = await LexicalService.loadNotes();
      if (mounted) setState(() => notes = n);
    } catch (e) { quietCatch(e); }
  }

  @override
  Widget build(BuildContext context) {
    if (notes.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 18),
      Text('بطاقات لغوية محفوظة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      const SizedBox(height: 8),
      for (final n in notes)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(n.text, style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              GestureDetector(
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: n.text));
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم النسخ'), duration: Duration(seconds: 1)));
                },
                child: IntrinsicWidth(child: Container(
                  height: 32, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text('نسخ', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                )),
              ),
              GestureDetector(
                onTap: () async {
                  await LexicalService.deleteNote(n.id);
                  await _load();
                },
                child: IntrinsicWidth(child: Container(
                  height: 32, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text('حذف', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                )),
              ),
            ]),
          ]),
        ),
    ]);
  }
}
