import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'theme.dart';
import '../core/log.dart';

/// شكل إشعارات أسفار: تصميم موحد مع هوية التطبيق الداكنة وتمييزها البرتقالي.
/// لون التمييز يتبع الثيم الحالي، أيقونة خطية واحدة (ic_notification)،
/// قناة هادئة لتقدم التنزيل وقناة لنتيجته، وتجميع التنزيلات المتزامنة في مجموعة واحدة.
/// Built-in notifications (no settings screen). Download progress shows a progress bar.
class Notify {
  static final _p = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  /// أرقام القنوات ثابتة حتى لا تضيع إعدادات المستخدم عند التحديث.
  static const _chProgress = 'downloads';
  static const _chResult = 'download_result';
  static const _chReminders = 'reminders';
  static const _groupDownloads = 'asfar_downloads';
  static const _summaryId = 90;

  /// التنزيلات الجارية الآن، لبناء ملخص المجموعة.
  static final Map<int, String> _active = {};

  /// لون تمييز الإشعارات من ثيم التطبيق الحالي؛ البرتقالي FF5100 هو الافتراضي.
  static Color accentColor() {
    try {
      final t = ThemeController.instance;
      final dark = switch (t.mode) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark,
      };
      return accentFor(t.palette, dark);
    } catch (_) {
      return const Color(0xFFFF5100);
    }
  }

  /// لون التمييز لثيم معين (دالة نقية لتسهيل الاختبار).
  static Color accentFor(String palette, bool dark) =>
      AsfarPalettes.of(palette, dark).accent;

  /// نص نسبة تقدم التنزيل الموحد (دالة نقية لتسهيل الاختبار).
  static String progressText(double fraction) =>
      'جارٍ التنزيل ${(fraction * 100).round()}٪';

  static Future<void> init() async {
    if (_ready) return;
    try {
      await _p.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('@drawable/ic_notification'),
        ),
        onDidReceiveNotificationResponse: _onResponse,
      );
      await _p
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      _ready = true;
    } catch (e) { quietCatch(e); }
  }

  /// الضغط على الإشعار أو على زر «فتح أسفار» يعيد فتح التطبيق.
  static void _onResponse(NotificationResponse response) {}

  /// إشعار المستخدم بإضافة أو تعديل في المكتبة أو بتحديث التطبيق.
  /// قناة مستقلة «أخبار المكتبة» حتى يستطيع إسكاتها وحدها.
  static Future<void> news(String title, String body, {int id = 0}) async {
    await init();
    try {
      await _p.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            'library_news', 'أخبار المكتبة',
            channelDescription: 'إشعارات ما أُضيف أو عُدّل في المكتبة وتحديثات التطبيق',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
            color: accentColor(),
            category: AndroidNotificationCategory.recommendation,
            largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
            styleInformation: BigTextStyleInformation(body),
            subText: 'أسفار',
          ),
        ),
      );
    } catch (e) {
      quietCatch(e);
    }
  }

  /// إشعار التقدم: قناة هادئة بلا صوت مع شريط تقدم، ضمن مجموعة التنزيلات.
  static AndroidNotificationDetails _progressDetails(int progress) =>
      AndroidNotificationDetails(
        _chProgress, 'التنزيلات',
        channelDescription: 'شريط تقدم تنزيل الكتب والمصادر',
        importance: Importance.low,
        priority: Priority.low,
        onlyAlertOnce: true,
        ongoing: true,
        autoCancel: false,
        showProgress: true,
        maxProgress: 100,
        progress: progress,
        color: accentColor(),
        category: AndroidNotificationCategory.progress,
        groupKey: _groupDownloads,
        subText: 'أسفار',
      );

  /// إشعار نتيجة التنزيل: تنبيه خفيف مع أيقونة التطبيق ونص ممتد.
  static AndroidNotificationDetails _resultDetails(String body,
          {required bool ok}) =>
      AndroidNotificationDetails(
        _chResult, 'نتيجة التنزيل',
        channelDescription: 'اكتمال التنزيل أو تعذره',
        importance: Importance.defaultImportance,
        priority: Priority.defaultPriority,
        color: accentColor(),
        category: ok
            ? AndroidNotificationCategory.status
            : AndroidNotificationCategory.error,
        largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        styleInformation: BigTextStyleInformation(body),
        groupKey: _groupDownloads,
        subText: 'أسفار',
        actions: ok
            ? null
            : const [
                AndroidNotificationAction(
                  'open_app',
                  'فتح أسفار',
                  showsUserInterface: true,
                  cancelNotification: true,
                ),
              ],
      );

  /// تصميم إشعار التذكيرات، يستخدمه Reminders حتى تبقى الهوية واحدة.
  static NotificationDetails reminderDetails(String body) =>
      NotificationDetails(
        android: AndroidNotificationDetails(
          _chReminders, 'التذكيرات',
          channelDescription:
              'تذكير واحد في اليوم وفق نشاطك: متابعة القراءة، مقارنة غير مكتملة، مراجعة الملاحظات، والعبد العبراني',
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          color: accentColor(),
          category: AndroidNotificationCategory.reminder,
          largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
          styleInformation: BigTextStyleInformation(body),
          subText: 'أسفار',
          ticker: 'تذكير من أسفار',
        ),
      );

  /// ملخص مجموعة التنزيلات: يظهر فقط مع أكثر من تنزيل جارٍ في نفس الوقت.
  static Future<void> _syncSummary() async {
    if (_active.length < 2) {
      await _p.cancel(_summaryId);
      return;
    }
    final titles = _active.values.toList();
    await _p.show(
      _summaryId,
      'التنزيلات',
      '${titles.length} ملفات جارٍ تنزيلها',
      NotificationDetails(
        android: AndroidNotificationDetails(
          _chProgress, 'التنزيلات',
          channelDescription: 'شريط تقدم تنزيل الكتب والمصادر',
          importance: Importance.low,
          priority: Priority.low,
          onlyAlertOnce: true,
          color: accentColor(),
          groupKey: _groupDownloads,
          setAsGroupSummary: true,
          styleInformation: InboxStyleInformation(titles),
          subText: 'أسفار',
        ),
      ),
    );
  }

  static Future<void> downloadProgress(int id, String title, double f) async {
    if (!_ready) return;
    _active[id] = title;
    await _p.show(id, title, progressText(f),
        NotificationDetails(android: _progressDetails((f * 100).round())));
    await _syncSummary();
  }

  static Future<void> downloadDone(int id, String title) async {
    if (!_ready) return;
    _active.remove(id);
    const body = 'اكتمل التنزيل، جاهز للفتح الآن';
    await _p.show(id, title, body,
        NotificationDetails(android: _resultDetails(body, ok: true)));
    await _syncSummary();
  }

  static Future<void> downloadFailed(int id, String title) async {
    if (!_ready) return;
    _active.remove(id);
    const body = 'تعذر اكتمال التنزيل، افتح أسفار وحاول مرة أخرى';
    await _p.show(id, title, body,
        NotificationDetails(android: _resultDetails(body, ok: false)));
    await _syncSummary();
  }
}
