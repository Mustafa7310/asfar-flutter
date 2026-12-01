import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Built-in notifications (no settings screen). Download progress shows a progress bar.
class Notify {
  static final _p = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    if (_ready) return;
    try {
      await _p.initialize(const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      await _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      _ready = true;
    } catch (_) {}
  }

  static AndroidNotificationDetails _dl(int progress, bool ongoing) => AndroidNotificationDetails(
        'downloads', 'التنزيلات',
        channelDescription: 'تقدم تنزيل المصادر',
        importance: Importance.low, priority: Priority.low,
        onlyAlertOnce: true, ongoing: ongoing,
        showProgress: ongoing, maxProgress: 100, progress: progress,
      );

  static Future<void> downloadProgress(int id, String title, double f) async {
    if (!_ready) return;
    await _p.show(id, title, 'جارٍ التنزيل ${(f * 100).round()}٪', NotificationDetails(android: _dl((f * 100).round(), true)));
  }

  static Future<void> downloadDone(int id, String title) async {
    if (!_ready) return;
    await _p.show(id, title, 'اكتمل التنزيل', NotificationDetails(android: _dl(100, false)));
  }

  static Future<void> downloadFailed(int id, String title) async {
    if (!_ready) return;
    await _p.show(id, title, 'تعذر التنزيل', NotificationDetails(android: _dl(0, false)));
  }
}
