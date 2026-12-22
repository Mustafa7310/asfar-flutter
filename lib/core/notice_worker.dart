import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import 'notices_notify.dart';

/// فحص دوري في الخلفية لإشعارات المكتبة والتطبيق، فيصل الإشعار والتطبيق مغلق.
/// عمل دوري واحد كل ٦ ساعات، بلا استيقاظ قسري وبلا خدمة أمامية: إن أجّله النظام
/// ينفّذه في نافذته المناسبة. المنطق نفسه المستخدم داخل التطبيق (منع التكرار
/// بالمعرّف، ساعات الهدوء، سقف اليوم)، فلا تختلف النتيجة بين الحالتين.
class NoticeWorker {
  NoticeWorker._();

  static const taskName = 'asfar_notices_check';
  static const uniqueName = 'asfar-notices-periodic';

  /// نقطة دخول العامل: يجب أن تبقى دالة عليا ومعلَّمة كي يجدها النظام بعد الإغلاق.
  @pragma('vm:entry-point')
  static void dispatcher() {
    Workmanager().executeTask((task, inputData) async {
      WidgetsFlutterBinding.ensureInitialized();
      await NoticesNotify.check();
      return true;
    });
  }

  static Future<void> start() async {
    try {
      await Workmanager().initialize(dispatcher);
      // عمل دوري واحد فقط: keep يمنع تكرار التسجيل عند كل تشغيل للتطبيق.
      await Workmanager().registerPeriodicTask(
        uniqueName,
        taskName,
        frequency: const Duration(hours: 6),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        backoffPolicy: BackoffPolicy.linear,
        backoffPolicyDelay: const Duration(minutes: 30),
      );
    } catch (_) {
      // بلا خلفية يبقى الفحص عند فتح التطبيق يعمل.
    }
  }

  /// تشغيل مرة واحدة الآن (بعد التثبيت أو التحديث) بلا انتظار الدورة.
  static Future<void> once() async {
    try {
      await Workmanager().registerOneOffTask(
        '$uniqueName-once-${DateTime.now().millisecondsSinceEpoch}',
        taskName,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (_) {}
  }
}
