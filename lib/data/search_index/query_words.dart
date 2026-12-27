/// كلمات السؤال بصيغها الثلاث وأوزان المطابقة — مشتركة بين الفهرسين
/// (الشاردات الأونلاين والحزم الأوفلاين) حتى يترتّب الاثنان بالمنطق نفسه.
library;

import 'ar_norm.dart';

/// كلمة سؤال بصيغها الثلاث: الحرفية والجذعية والجذرية.
class QueryWord {
  /// كما كتبها المستخدم، للعرض في سبب المطابقة.
  final String word;
  final String literal;
  final String stem;
  final String root;
  const QueryWord(this.word, {required this.literal, this.stem = '', this.root = ''});
}

/// سبب مطابقة كلمة داخل صفحة: الكلمة ونوع المطابقة.
class MatchReason {
  final String word;
  final String how; // حرفي / جذعي / جذري
  final double weight;
  const MatchReason(this.word, this.how, this.weight);
  @override
  String toString() => '$word ($how)';
}

/// أوزان الحقول: المطابقة الحرفية دليل، والجذرية توسّع لا دليل، فلا تسبقها.
const wLiteral = 1.0;
const wStem = 0.6;
const wRoot = 0.35;

/// كلمات وظيفية عربية (بعد التطبيع) لا تُحسب في تغطية السؤال.
const arStopWords = <String>{
  'ما', 'ماذا', 'هو', 'هي', 'هم', 'هن', 'في', 'من', 'علي', 'عن', 'الي',
  'كيف', 'هل', 'هذا', 'هذه', 'ذلك', 'تلك', 'التي', 'الذي', 'الذين', 'ثم',
  'او', 'و', 'ان', 'انه', 'انها', 'كان', 'كانت', 'لم', 'لن', 'لا', 'قد',
  'كل', 'بعض', 'بعد', 'قبل', 'بين', 'حتي', 'يا', 'اي', 'عند', 'لكن', 'بل',
  'منذ', 'نحو', 'حيث', 'اذا', 'اذ', 'لو', 'كما', 'هناك', 'هنا', 'عليه',
  'عليها', 'فيه', 'فيها', 'منه', 'منها', 'به', 'بها', 'له', 'لها', 'معه',
  'معها', 'ثانيا', 'اولا', 'ايضا', 'فقط', 'جدا',
};

/// كلمات السؤال بثلاث صيغ، بلا كلمات الوظيفة وبلا تكرار.
List<QueryWord> queryWordsOf(String query) {
  final out = <QueryWord>[];
  final seen = <String>{};
  for (final w in arTokens(query)) {
    final n = arNormalize(w);
    if (n.isEmpty || n.length < 2 || arStopWords.contains(n) || !seen.add(n)) continue;
    out.add(QueryWord(w, literal: n, stem: arStem(w), root: arRootKey(w)));
  }
  return out;
}

/// سطر السبب: «طابق: التثليث (حرفي)، الإنجيل (جذعي)».
String matchReasonLine(List<MatchReason> rs) =>
    rs.isEmpty ? '' : 'طابق: ${rs.take(4).map((r) => '${r.word} (${r.how})').join('، ')}';
