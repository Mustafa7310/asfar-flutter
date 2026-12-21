import 'package:flutter/material.dart';

import '../core/hl_text.dart';
import '../core/theme.dart';
import '../data/quran_repo.dart' show arabicDigits;

/// لقطة مقارنة محفوظة مع مرفق الرسالة، بنفس بيانات صفحة المقارنة:
/// ترجمات، وأعداد، وكلمات كل عدد مع علامة الاختلاف، وتمييزات المستخدم.
///
/// البنية (JSON):
/// {
///   'v': 1, 'book': 'تكوين', 'chapter': 1, 'verses': [1],
///   'versions': [
///     {'name': 'SVD', 'lang': 'ar', 'rtl': true,
///      'verses': [{'n': 1, 'words': [['في', 0], ...], 'hl': {'0': 'yellow'}}]}
///   ]
/// }
class CompareSnapshot {
  final String book;
  final int chapter;
  final List<int> verses;
  final List<CompareSnapVersion> versions;

  const CompareSnapshot({required this.book, required this.chapter, required this.verses, required this.versions});

  static CompareSnapshot? from(Object? raw) {
    if (raw is! Map) return null;
    final vs = raw['versions'];
    if (vs is! List || vs.isEmpty) return null;
    return CompareSnapshot(
      book: '${raw['book'] ?? ''}',
      chapter: int.tryParse('${raw['chapter'] ?? ''}') ?? 0,
      verses: [for (final n in (raw['verses'] as List? ?? const [])) int.tryParse('$n') ?? 0],
      versions: [for (final v in vs) if (v is Map) CompareSnapVersion.from(v)],
    );
  }

  /// عدد الترجمات في المرفق (بند: بطاقة المرفق تكتب عدد الترجمات).
  int get count => versions.length;

  String get label {
    final ns = verses.length == 1 ? '${verses.first}' : verses.join(',');
    return 'مقارنة $book $chapter:$ns';
  }
}

class CompareSnapVersion {
  final String name;
  final String lang;
  final bool rtl;
  final List<CompareSnapVerse> verses;

  const CompareSnapVersion({required this.name, required this.lang, required this.rtl, required this.verses});

  static CompareSnapVersion from(Map m) => CompareSnapVersion(
        name: '${m['name'] ?? ''}',
        lang: '${m['lang'] ?? ''}',
        rtl: m['rtl'] == true,
        verses: [for (final v in (m['verses'] as List? ?? const [])) if (v is Map) CompareSnapVerse.from(v)],
      );
}

class CompareSnapVerse {
  final int n;
  final List<(String, bool)> words;
  final Map<int, String> hl;

  const CompareSnapVerse({required this.n, required this.words, required this.hl});

  static CompareSnapVerse from(Map m) => CompareSnapVerse(
        n: int.tryParse('${m['n'] ?? ''}') ?? 0,
        words: [
          for (final w in (m['words'] as List? ?? const []))
            if (w is List && w.isNotEmpty) ('${w[0]}', w.length > 1 && '${w[1]}' == '1')
        ],
        hl: {
          for (final e in ((m['hl'] as Map?) ?? const {}).entries)
            if (int.tryParse('${e.key}') != null) int.parse('${e.key}'): '${e.value}'
        },
      );
}

/// تعرض لقطة المقارنة بنفس تصميم صفحة المقارنة: بطاقة لكل ترجمة بلون الحاشية،
/// اسم الترجمة بلون التمييز، الأعداد بأرقام عربية، وكلمات الاختلاف بخلفية
/// برتقالية خفيفة ونص فاتح، وتمييزات المستخدم بألوانها.
class CompareSnapshotView extends StatelessWidget {
  final CompareSnapshot snap;
  final double fontSize;

  const CompareSnapshotView({super.key, required this.snap, this.fontSize = 19});

  static const hlColors = {'yellow': Color(0xFFFACC15), 'red': Color(0xFFEF4444), 'green': Color(0xFF22C55E), 'blue': Color(0xFF3B82F6)};
  static const diffBg = Color(0x2EFF6B00);
  static const diffFg = Color(0xFFFFB380);

  Widget _verse(CompareSnapVersion v, CompareSnapVerse row) {
    final style = TextStyle(fontSize: asfarBody(fontSize), height: 1.75, color: AsfarPalette.text);
    // نفس رسّام التمييز المستخدم في الشاشة (HlText) بدل نسخة ثانية:
    // مدى كل كلمة على حروف النص، ولون كلمات الاختلاف في النص نفسه.
    final spans = <InlineSpan>[];
    final runs = <({int start, int end, Color color})>[];
    var pos = 0;
    for (var k = 0; k < row.words.length; k++) {
      final w = row.words[k].$1;
      final isDiff = row.words[k].$2;
      final col = hlColors[row.hl[k]];
      if (col != null) runs.add((start: pos, end: pos + w.length, color: col));
      spans.add(TextSpan(text: w, style: isDiff ? style.copyWith(color: diffFg) : style));
      pos += w.length;
      if (k != row.words.length - 1) {
        spans.add(TextSpan(text: ' ', style: style));
        pos += 1;
      }
    }
    return HlText(spans: spans, style: style, runs: runs, align: TextAlign.start);
  }

  Widget _card(CompareSnapVersion v) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 9, 16, 8),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(v.name, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
          const SizedBox(height: 6),
          Directionality(
            textDirection: v.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: SizedBox(
              width: double.infinity,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final row in v.verses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Padding(padding: const EdgeInsetsDirectional.only(end: 8, top: 2), child: Text(arabicDigits(row.n), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText))),
                      Expanded(child: _verse(v, row)),
                    ]),
                  ),
              ]),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final v in snap.versions) _card(v),
      ]);
}
