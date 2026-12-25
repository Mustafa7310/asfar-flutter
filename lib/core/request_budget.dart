import 'model_errors.dart';

/// ميزانية النص المرفق في الطلب: قبل الإرسال يُقلَّم نص الصفحات/الكتاب/الاقتباسات
/// ليتناسب مع حد الخدمة، بأولوية للنص القريب من السؤال، مع إعلام المستخدم بسطر
/// عربي واحد أنه اختُصر (لا خطأ).
///
/// الحدود بالحروف لا بالتوكينات (لا نعرف مُرمِّز كل مزوّد محليًا)، والحساب محافظ:
/// الحرف العربي ≈ توكين إلى توكينين، فالحد الافتراضي يترك هامشًا لسؤال المستخدم
/// والتعليمات وردّ النموذج.
class RequestBudget {
  RequestBudget._();

  /// الحد الافتراضي بالحروف لكل مزوّد (يمكن للمستخدم تغييره من الإعدادات المتقدمة).
  static int defaultCharsFor(String provider) {
    switch (provider) {
      case 'gemini':
        return 60000; // سياق مليون توكين
      case 'anthropic':
        return 40000;
      default:
        return 12000; // حدود الطلبات في المزوّدين المتوافقين مع OpenAI أضيق بكثير
    }
  }

  /// الحد الفعلي: ما اختاره المستخدم إن كان موجبًا، وإلا الافتراضي للمزوّد.
  static int limitFor(String provider, int userChars) =>
      userChars > 0 ? userChars : defaultCharsFor(provider);

  /// تقليم نص واحد: يبقي الفقرات الأقرب لكلمات السؤال حتى [maxChars].
  /// يرجع (النص، هل اختُصر).
  static (String, bool) trim(String text, {required int maxChars, String focus = ''}) {
    final t = text.trim();
    if (maxChars <= 0 || t.length <= maxChars) return (t, false);
    final paras = t.split(RegExp(r'\n\s*\n')).where((p) => p.trim().isNotEmpty).toList();
    if (paras.length <= 1) {
      // نص واحد طويل: نأخذ أوله (غالبًا بداية الفصل/الصفحة) ونشير إلى الاختصار.
      return ('${t.substring(0, maxChars)}\n…', true);
    }
    final words = focus
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.trim().length > 2)
        .take(10)
        .toList();
    var center = 0;
    if (words.isNotEmpty) {
      final hit = paras.indexWhere((p) {
        final l = p.toLowerCase();
        return words.any(l.contains);
      });
      if (hit >= 0) center = hit;
    }
    // ترتيب الفقرات: الأقرب لمكان السؤال أولًا، ثم نعيدها لترتيبها الأصلي.
    final order = List<int>.generate(paras.length, (i) => i)
      ..sort((a, b) => (a - center).abs().compareTo((b - center).abs()));
    final picked = <int>{};
    var used = 0;
    for (final i in order) {
      final len = paras[i].length;
      if (used + len > maxChars && picked.isNotEmpty) continue;
      picked.add(i);
      used += len;
      if (used >= maxChars) break;
    }
    final kept = picked.toList()..sort();
    final head = kept.first > 0 ? '…\n' : '';
    final tail = kept.last < paras.length - 1 ? '\n…' : '';
    return (head + [for (final i in kept) paras[i]].join('\n\n') + tail, true);
  }

  /// سطر الإعلام الذي يُعرض للمستخدم (ليس خطأ).
  static String notice(int before, int after) =>
      'اختُصر النص المرفق ليتناسب مع حد الخدمة ($before ← $after حرفًا). النص الكامل يبقى في المرفق.';

  /// هل هذا العطل من نوع «الطلب أكبر من الحد»؟ (لتفسير رسالة المزوّد)
  static bool looksTooLarge(Object e) => ModelErrors.classify(e) == ModelFailure.requestTooLarge;
}
