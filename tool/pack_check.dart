// ignore_for_file: avoid_print, avoid_relative_lib_imports
// فحص منطق حزم الإضافات بلا Flutter: dart run tool/pack_check.dart
import '../lib/data/pack_schema.dart';

var _n = 0;
void ok(bool c, String what) {
  _n++;
  if (!c) {
    print('FAIL: $what');
    throw StateError(what);
  }
}

AbdPack pack({String id = 'usul-tafsir', bool enabled = true, List<String> tracks = const [], String body = 'التزم بترتيب: المسألة ثم الحكم ثم الدليل ثم الأثر، ولا تخرج عن حدود النص.'}) =>
    AbdPack(id: id, title: 'أصول التفسير', instructions: body, tracks: tracks, enabled: enabled);

void main() {
  const app = '0.16.1';

  // حزمة صحيحة
  final r = parsePack({
    'schema': kPackSchema,
    'id': 'naqd-nassi',
    'title': '  النقد النصي  ',
    'instructions': '  اذكر الشاهد والمخطوط قبل الحكم، ولا تجزم بما لا دليل عليه.  ',
    'version': '1.2',
    'tracks': ['variants', 'analysis'],
  }, appVersion: app);
  ok(r.error == null, 'حزمة صحيحة تُقبل: ${r.error}');
  ok(r.pack!.id == 'naqd-nassi', 'المعرف');
  ok(r.pack!.title == 'النقد النصي', 'العنوان يُقلَّم');
  ok(r.pack!.instructions.startsWith('اذكر'), 'التعليمات تُقلَّم');
  ok(r.pack!.tracks.join(',') == 'variants,analysis', 'المسارات');
  ok(r.pack!.enabled, 'مفعّلة افتراضيًا');

  // الأنواع: إضافة وظيفة واحدة، وصورة الإضافة
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-addon', 'title': 'موضع النص', 'instructions': 'x' * 40, 'kind': 'addon'}).pack?.kind == 'addon', 'نوع الإضافة يُقرأ');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-addon', 'title': 'موضع النص', 'instructions': 'x' * 40, 'kind': 'plugin'}).error!.contains('نوع حزمة غير معروف'), 'نوع مجهول مرفوض');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-addon', 'title': 'موضع النص', 'instructions': 'x' * 40, 'kind': 'addon', 'avatar': '📍'}).pack?.avatar == '📍', 'صورة الإضافة (إيموجي) تُقرأ');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-addon', 'title': 'موضع النص', 'instructions': 'x' * 40, 'kind': 'addon', 'avatar': 'كلمتان وأكثر'}).error!.contains('الصورة'), 'صورة غير صالحة مرفوضة');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-addon', 'title': 'موضع النص', 'instructions': 'x' * 40, 'kind': 'addon', 'avatar': 'data:image/png;base64,' + 'A' * (kPackAvatarMaxChars + 10)}).error!.contains('أكبر من المسموح'), 'صورة كبيرة مرفوضة');
  ok(addonSystem(AbdPack(id: 'ok-addon', title: 'موضع النص', instructions: 'حدد الموضع فقط.', kind: 'addon')).contains('وظيفة واحدة'), 'تعليمات الإضافة تفرض وظيفة واحدة');
  ok(!buildPackPrompt('أصل', [AbdPack(id: 'ok-addon', title: 'إضافة', instructions: 'وظيفة', kind: 'addon')], track: 'general').contains('وظيفة'), 'إضافة لا تدخل تعليمات العبد');

  // أيقونة الإضافة من مجموعة التطبيق
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-addon', 'title': 'موضع النص', 'instructions': 'x' * 40, 'kind': 'addon', 'iconName': 'add_locate'}).pack?.iconName == 'add_locate', 'أيقونة التطبيق تُقرأ');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-addon', 'title': 'موضع النص', 'instructions': 'x' * 40, 'kind': 'addon', 'iconName': 'Add-Icon'}).error!.contains('الأيقونة'), 'اسم أيقونة غير صالح مرفوض');

  // schema
  ok(parsePack({'id': 'abc-pack', 'title': 'عنوان', 'instructions': 'x' * 40}).error!.contains('schema'), 'schema مطلوب');
  ok(parsePack({'schema': 'asfar.pack/2', 'id': 'abc-pack', 'title': 'عنوان', 'instructions': 'x' * 40}).error!.contains('غير مدعومة'), 'صيغة غير مدعومة');

  // id
  ok(parsePack({'schema': kPackSchema, 'id': 'AB', 'title': 'عنوان', 'instructions': 'x' * 40}).error!.contains('id'), 'معرف قصير مرفوض');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40}).pack != null, 'معرف صالح');

  // تعليمات
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'قصير'}).error!.contains('قصيرة'), 'تعليمات قصيرة');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * (kPackMaxChars + 1)}).error!.contains('أطول'), 'تعليمات طويلة');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * kPackMaxChars}).pack != null, 'الحد الأقصى مقبول');

  // مسار
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'tracks': ['unknown']}).error!.contains('مسار غير معروف'), 'مسار مجهول');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'tracks': 'general'}).error!.contains('قائمة'), 'مسارات ليست قائمة');

  // minApp
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'minApp': '0.17.0'}, appVersion: app).error!.contains('أحدث'), 'minApp أحدث مرفوض');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'minApp': '0.16.0'}, appVersion: app).pack != null, 'minApp أقدم مقبول');
  ok(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'minApp': '0.17.0'}).pack != null, 'minApp لا يُفحص بلا نسخة');

  // JSON غير صالح
  ok(parsePack('{ليس JSON').error!.contains('JSON'), 'نص ليس JSON');
  ok(parsePack('[1,2]').error!.contains('كائن JSON'), 'مصفوفة مرفوضة');

  // تصدير ثم قراءة
  final p = pack(tracks: ['analysis']);
  final again = parsePack(p.exportText(), appVersion: app);
  ok(again.pack != null && again.pack!.id == p.id && again.pack!.tracks.join() == 'analysis', 'التصدير يعيد صيغة مقروءة');
  ok(!p.exportText().contains('"enabled"'), 'التصدير بلا حقول الجهاز');

  // مقارنة النسخ
  ok(versionAtLeast('0.16.1', '0.16.1'), 'نفس النسخة');
  ok(versionAtLeast('0.17.0', '0.16.9'), 'أحدث');
  ok(!versionAtLeast('0.16.0', '0.16.1'), 'أقدم');
  ok(versionAtLeast('1.0', '0.99.99'), '1.0 أحدث من 0.99.99');
  ok(versionAtLeast('0.16.1', '0.16'), 'ناقص جزء');

  // الحقن
  final all = [pack(id: 'all-on'), pack(id: 'off', enabled: false), pack(id: 'variants-only', tracks: ['variants'])];
  final general = buildPackPrompt('الأصل', all, track: 'general');
  ok(general.contains('الأصل'), 'التعليمات الأصلية باقية');
  ok(RegExp('## أصول التفسير').allMatches(general).length == 1, 'الموقوفة لا تُحقن، والبلا-مسارات تُحقن');
  final variants = buildPackPrompt('', all, track: 'variants');
  ok(RegExp('## أصول التفسير').allMatches(variants).length == 2, 'حزمة المسار تُحقن في مسارها فقط');
  final discussion = buildPackPrompt('', all, track: 'discussion');
  ok(RegExp('## أصول التفسير').allMatches(discussion).length == 1, 'حزمة مسار آخر لا تُحقن');

  final long = buildPackPrompt('', [pack(id: 'long-pack', body: 'ا' * kPackMaxChars)], track: 'general');
  ok(long.length < kPackPromptBudget + 500, 'الحد الأقصى للطلب: ${long.length}');
  ok(long.contains('لم يُرسل لضيق الحدّ'), 'يُذكر القطع');

  ok(buildPackPrompt('نص', const [], track: 'general') == 'نص', 'بلا حزم لا تغيير');

  // حزمة ثانية تتجاوز الحد لا تُلحق
  final two = buildPackPrompt('', [pack(id: 'a-pack', body: 'ب' * 3900), pack(id: 'b-pack', body: 'ج' * 3900)], track: 'general');
  ok(two.length < kPackPromptBudget + 700, 'حزمتان لا تتجاوزان الحد: ${two.length}');

  print('OK $_n checks');
}
