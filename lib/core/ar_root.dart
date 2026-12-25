/// جذر تقريبي للكلمة العربية بلا معجم صرفي كامل: تطبيع الحروف، ثم إزالة
/// السوابق واللواحق الشائعة، ثم حذف حروف العلة، فيبقى هيكل الحروف الصحيحة
/// (ثلاثة حروف في الغالب). الغرض مطابقة الموضوع بكلمة من جذره لا بشكله وحده.
library;

// لا تُحذف حروف المضارعة المفردة (ت، ي، ن، ا): حذفها يخلط أسماء بجذور أخرى
// («نبات» تصير «بات» فتلتبس بـ«بيت»). الفعل المضارع يُطابق بالاحتواء أصلًا
// («يكتب» تحوي «كتب»).
const _prefixes = <String>[
  'است', 'مست', 'تست', 'نست', 'وال', 'بال', 'كال', 'فال', 'ولل',
  'ال', 'لل', 'و', 'ف', 'ب', 'ك', 'ل',
];

const _suffixes = <String>[
  'هما', 'هم', 'هن', 'ها', 'كم', 'كن', 'نا', 'ات', 'ون', 'ين',
  'ان', 'تين', 'تان', 'تم', 'تن', 'وا', 'ي', 'ه', 'ك', 'ت',
];

/// تطبيع حروف الكلمة: بلا تشكيل ولا تطويل، أ/إ/آ ← ا، ى ← ي، ة ← ه، وبلا رموز.
String arRootNormalize(String word) => word
    .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'[^\u0600-\u06FF]'), '')
    .toLowerCase();

/// هيكل الحروف الصحيحة للكلمة. يعيد نصًا فارغًا إذا لم يبقَ ما يصلح للمطابقة.
String arSkeleton(String word) {
  var w = arRootNormalize(word);
  if (w.length < 3) return '';
  for (var pass = 0; pass < 2; pass++) {
    for (final p in _prefixes) {
      if (w.startsWith(p) && w.length - p.length >= 3) {
        w = w.substring(p.length);
        break;
      }
    }
  }
  for (var pass = 0; pass < 2; pass++) {
    for (final s in _suffixes) {
      if (w.endsWith(s) && w.length - s.length >= 3) {
        w = w.substring(0, w.length - s.length);
        break;
      }
    }
  }
  final tight = w.replaceAll(RegExp('[اويى]'), '');
  if (tight.length >= 3) return tight;
  // جذور معتلة (قال، يقول، بيع): حذف حرف العلة يقصّر الكلمة، فنوحّده ألفًا بدل حذفه.
  final loose = w.replaceAll(RegExp('[ويى]'), 'ا');
  return loose.length >= 3 ? loose : '';
}

/// هل الكلمتان من جذر واحد؟ مطابقة الهيكل نفسه أو احتواء أحدهما الآخر
/// (مرحوم ← مرحم يحوي رحم).
bool arSameRoot(String a, String b) {
  final x = arSkeleton(a), y = arSkeleton(b);
  if (x.length < 3 || y.length < 3) return false;
  return x == y || x.contains(y) || y.contains(x);
}
