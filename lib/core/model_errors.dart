import 'log.dart';
import '../data/waraqa.dart' show WaraqaLog;

/// أعطال نداء النموذج كما تصل إلى المستخدم: رسالة عربية قصيرة موحّدة، بلا نص
/// مزوّد ولا لينكات ولا أكواد خطأ. التفاصيل التقنية تُسجَّل في سجل التطبيق فقط.
enum ModelFailure { requestTooLarge, modelUnavailable, quota, auth, network, unknown }

class ModelErrors {
  ModelErrors._();

  /// رسالة قصيرة لكل عطل، تُستعمل في أي شاشة تنادي نموذجًا.
  static String message(Object e) {
    switch (classify(e)) {
      case ModelFailure.requestTooLarge:
        return 'الطلب أكبر من حد الخدمة الحالي. قلّل النص المرفق أو اطرح سؤالًا أقصر.';
      case ModelFailure.modelUnavailable:
        return 'الموديل غير متاح للمفتاح الحالي. اختر موديلًا آخر من الإعدادات.';
      case ModelFailure.quota:
        return 'انتهت حصة الاستخدام الحالية. جرّب لاحقًا.';
      case ModelFailure.auth:
        return 'المفتاح غير صحيح أو ناقص. اضبطه من إعدادات العبد العبراني.';
      case ModelFailure.network:
        return 'تعذر الوصول إلى الخدمة. تحقق من الاتصال وأعد المحاولة.';
      case ModelFailure.unknown:
        return 'تعذر إكمال الطلب الآن. أعد المحاولة بعد قليل.';
    }
  }

  /// سطر يسبق الجواب المحلي حين يتعذّر النموذج.
  static String offlineLine(Object? e) {
    if (e == null) return 'الإجابة من دليل التطبيق بدون نموذج:';
    switch (classify(e)) {
      case ModelFailure.requestTooLarge:
        return 'الطلب أكبر من حد الخدمة الحالي، وهذا ملخص من دليل التطبيق بدون نموذج:';
      case ModelFailure.modelUnavailable:
        return 'الموديل غير متاح للمفتاح الحالي، وهذا ملخص من دليل التطبيق بدون نموذج:';
      case ModelFailure.quota:
        return 'انتهت حصة الاستخدام الحالية، وهذا ملخص من دليل التطبيق بدون نموذج:';
      case ModelFailure.auth:
        return 'المفتاح غير مضبوط، وهذا ملخص من دليل التطبيق بدون نموذج:';
      case ModelFailure.network:
        return 'تعذر الوصول إلى الخدمة، وهذا ملخص من دليل التطبيق بدون نموذج:';
      case ModelFailure.unknown:
        return 'تعذر إكمال الطلب الآن، وهذا ملخص من دليل التطبيق بدون نموذج:';
    }
  }

  static ModelFailure classify(Object e) {
    final t = e.toString().toLowerCase();
    // «الطلب أكبر من حد الخدمة» يُفحص قبل الحصة: رسالة ITPM/TPM تحتوي كلمة limit
    // وكثيرًا ما تعود مع 429، وهي في الحقيقة حجم طلب لا انتهاء حصة.
    if (t.contains('itpm') ||
        t.contains('tpm') ||
        t.contains('request too large') ||
        t.contains('too large') ||
        t.contains('context length') ||
        t.contains('context_length') ||
        t.contains('maximum context') ||
        t.contains('too many tokens') ||
        t.contains('token limit') ||
        t.contains('reduce your message') ||
        t.contains(' 413') ||
        t.contains('413:') ||
        t.contains('request entity too large')) {
      return ModelFailure.requestTooLarge;
    }
    // الموديل غير موجود/غير مدعوم للمفتاح: 404 أو نص صريح من المزوّد.
    if (t.contains('model not found') ||
        t.contains('is not found') ||
        t.contains('not found for api') ||
        t.contains('is not supported for') ||
        t.contains('listmodels') ||
        t.contains('model_not_found') ||
        t.contains('does not exist') ||
        t.contains('not supported') ||
        t.contains('unsupported model') ||
        t.contains('no such model') ||
        t.contains('invalid model') ||
        t.contains(' 404') ||
        t.contains('404:') ||
        t.contains('not_found')) {
      return ModelFailure.modelUnavailable;
    }
    if (t.contains('quota') || t.contains('rate limit') || t.contains('rate-limit') || t.contains('429') || t.contains('resource_exhausted') || t.contains('billing')) {
      return ModelFailure.quota;
    }
    if (t.contains('401') || t.contains('403') || t.contains('api key') || t.contains('api_key') || t.contains('unauthorized') || t.contains('permission') || t.contains('invalid key')) {
      return ModelFailure.auth;
    }
    if (t.contains('socketexception') || t.contains('timeoutexception') || t.contains('failed host lookup') || t.contains('connection') || t.contains('network') || t.contains('handshake')) {
      return ModelFailure.network;
    }
    return ModelFailure.unknown;
  }

  /// التفاصيل التقنية إلى سجل التطبيق وحده (بلا المفتاح).
  static Future<void> log(String where, Object e, {String key = ''}) async {
    var t = e.toString();
    if (key.isNotEmpty) t = t.split(key).join('[مفتاح محجوب]');
    quietCatch('$where: $t');
    try {
      await WaraqaLog.add('$where: $t');
    } catch (err) {
      quietCatch(err);
    }
  }
}
