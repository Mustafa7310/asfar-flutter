/// تطبيع الحروف العربية وأصول الكلمات للبحث — منطق نقي بلا Flutter،
/// يستعمله محرك البحث في التطبيق ويُختبر بأداة `tool/search_norm_check.dart`.
///
/// الغرض: أن يجد المستخدم النص حين يكتبه بطريقته (بلا تشكيل، بهمزة أو بلا همزة،
/// بتاء مربوطة أو هاء، بألف مقصورة أو ياء)، وأن يجد الصيغ المشتقة حين لا يجد
/// المطابقة الحرفية.
library;

/// التشكيل والعلامات القرآنية والتطويل والعلامات غير المرئية.
final _marks = RegExp(
  '[\u0300-\u036F\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u08D3-\u08FF\u0640\u200C\u200D\uFEFF]',
);

/// تطبيع كامل: يُطبَّق على السؤال وعلى النص المخزَّن معًا.
/// تمريرة واحدة على المحارف (أسرع من سلسلة replaceAll) تحذف التشكيل والتطويل
/// وتوحّد الهمزات والتاء المربوطة والألف المقصورة والأرقام.
String arNorm(String value) {
  final b = StringBuffer();
  for (final r in value.runes) {
    if ((r >= 0x0300 && r <= 0x036F) ||
        (r >= 0x0610 && r <= 0x061A) ||
        (r >= 0x064B && r <= 0x065F) ||
        r == 0x0670 ||
        (r >= 0x06D6 && r <= 0x06ED) ||
        (r >= 0x08D3 && r <= 0x08FF) ||
        r == 0x0640 ||
        r == 0x200C ||
        r == 0x200D ||
        r == 0xFEFF) {
      continue;
    }
    switch (r) {
      case 0x0623:
      case 0x0625:
      case 0x0622:
      case 0x0671:
      case 0x0672:
      case 0x0673:
      case 0x0675:
        b.writeCharCode(0x0627);
      case 0x0624:
        b.writeCharCode(0x0648);
      case 0x0626:
        b.writeCharCode(0x064A);
      case 0x0621:
        break;
      case 0x0629:
        b.writeCharCode(0x0647);
      case 0x0649:
        b.writeCharCode(0x064A);
      default:
        if (r >= 0x0660 && r <= 0x0669) {
          b.writeCharCode(0x30 + (r - 0x0660));
        } else if (r >= 0x41 && r <= 0x5A) {
          b.writeCharCode(r + 32);
        } else {
          b.writeCharCode(r);
        }
    }
  }
  var s = b.toString().replaceAll('\u0648\u0629', '\u0627\u0629').replaceAll('\u0648\u0647', '\u0627\u0629');
  s = s.replaceAll('\u0629', '\u0647');
  s = s.replaceAll(RegExp('\u064A{2,}'), '\u064A').replaceAll(RegExp('\u0627{2,}'), '\u0627');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// النسخة القديمة كما كانت في `searchNormalize` قبل هذه الجولة — تُستعمل في أداة
/// القياس فقط لمقارنة «قبل/بعد»، وليست مستعملة في التطبيق.
String arNormLegacy(String value) => value
    .replaceAll(RegExp('[\u0300-\u036F\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u08D3-\u08FF]'), '')
    .toLowerCase()
    .replaceAll(RegExp('[\u0623\u0625\u0622\u0671]'), '\u0627')
    .replaceAll('\u0640', '')
    .replaceAll('\u0649', '\u064A');

const _prefixes = ['وال', 'بال', 'كال', 'فال', 'ولل', 'ال', 'و', 'ف', 'ب', 'ك', 'ل', 'ت', 'ي', 'ن', 'م'];
const _suffixes = ['هما', 'هم', 'هن', 'كما', 'كم', 'كن', 'نا', 'ها', 'ات', 'ون', 'ين', 'ان', 'يه', 'ه', 'ي', 'ا'];

/// كلمات وظيفية لا تُوسَّع (توسيعها يطابق كل نص).
const _stop = {
  'الله', 'كان', 'كانت', 'الذي', 'التي', 'هذا', 'هذه', 'ذلك', 'علي', 'على', 'في', 'من', 'الى',
  'عن', 'مع', 'ما', 'لا', 'لم', 'لن', 'هو', 'هي', 'هم', 'انا', 'انت', 'كل', 'بعد', 'قبل', 'بين',
};

/// أصول مقترحة لكلمة سؤال: تُزال سابقة واحدة ولاحقة واحدة (لا أكثر)،
/// ويُشترط أن يبقى أصل بطول أربعة أحرف على الأقل حتى لا يتوسّع البحث بلا داعٍ.
List<String> arStems(String token) {
  final t = arNorm(token).trim();
  if (t.length < 4 || _stop.contains(t)) return const [];
  final out = <String>{};
  for (final p in _prefixes) {
    if (!t.startsWith(p) || t.length - p.length < 4) continue;
    final body = t.substring(p.length);
    out.add(body);
    for (final s in _suffixes) {
      if (body.endsWith(s) && body.length - s.length >= 4) out.add(body.substring(0, body.length - s.length));
    }
  }
  for (final s in _suffixes) {
    if (t.endsWith(s) && t.length - s.length >= 4) out.add(t.substring(0, t.length - s.length));
  }
  out.remove(t);
  return out.toList();
}

/// أصول سؤال كامل (كل كلمة على حدة).
List<String> arQueryStems(String query) {
  final out = <String>{};
  for (final w in arNorm(query).split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))) {
    if (w.length < 4) continue;
    out.addAll(arStems(w));
  }
  return out.toList();
}

/// صور السؤال التي تُقبل حرفيًا: الصورة المطبَّعة، ومعها صور بحذف ألف واحدة من
/// كل كلمة طويلة. السبب: الرسم العثماني يحذف ألفًا تكتبها أنت («إسرٰءيل» تُطبَّع
/// إلى «اسريل» وسؤالك «اسرايل»)، وحذف الألف من السؤال يجعله يصل إلى النص.
List<String> arQueryVariants(String query) {
  final q = arNorm(query);
  final out = <String>{q};
  final words = q.split(' ');
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    if (w.length < 5) continue;
    for (var k = 0; k < w.length; k++) {
      if (w.codeUnitAt(k) != 0x0627) continue;
      final v = w.substring(0, k) + w.substring(k + 1);
      if (v.length < 4) continue;
      out.add(([...words]..[i] = v).join(' '));
    }
  }
  return out.toList();
}
