import 'notify.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import '../core/log.dart';

/// Reminder rules from the user's Nov 30 decision (built in, no settings screen):
/// - resume reading, naming the last position
/// - unfinished comparison / research
/// - review notes
/// - "we miss you" in Abd after 3 days away
/// Each one only when its condition holds, at most one per day, never between 22:00 and 08:00.
/// الشكل موحد مع باقي إشعارات التطبيق عبر Notify.reminderDetails.
class Reminders {
  static final _p = FlutterLocalNotificationsPlugin();

  static Future<void> markOpened() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt('asfar_last_open_v1', DateTime.now().millisecondsSinceEpoch);
    } catch (e) { quietCatch(e); }
  }

  static Future<void> setLastReading(String label) async =>
      (await SharedPreferences.getInstance()).setString('asfar_last_reading_label_v1', label);
  static Future<void> setUnfinishedCompare(bool v) async =>
      (await SharedPreferences.getInstance()).setBool('asfar_unfinished_compare_v1', v);
  static Future<void> setNotesCount(int n) async =>
      (await SharedPreferences.getInstance()).setInt('asfar_notes_count_v1', n);
  static Future<void> setAbdUsed(bool v) async =>
      (await SharedPreferences.getInstance()).setBool('asfar_abd_used_v1', v);

  /// Called when the app goes to the background: plans at most one reminder per coming day.
  static Future<void> plan() async {
    try {
      await Notify.init();
      tzdata.initializeTimeZones();
      await _p.cancelAll();
      final p = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final candidates = <(String, String, int)>[]; // title, body, delay in days
      final reading = p.getString('asfar_last_reading_label_v1');
      if (reading != null) candidates.add(('أكمل القراءة', 'توقفت عند $reading', 1));
      if (p.getBool('asfar_unfinished_compare_v1') ?? false) candidates.add(('مقارنة لم تكتمل', 'عندك مقارنة لم تنتهِ بعد', 2));
      if ((p.getInt('asfar_notes_count_v1') ?? 0) > 0) candidates.add(('مراجعة الملاحظات', 'راجع ملاحظاتك المحفوظة', 3));
      if (p.getBool('asfar_abd_used_v1') ?? false) candidates.add(('اشتقنا لك', 'العبد العبراني بانتظارك', 3));
      var id = 500;
      var day = 1;
      for (final c in candidates) {
        // one per day, always at 10:00 local time (outside 22:00-08:00)
        final local = DateTime(now.year, now.month, now.day, 10).add(Duration(days: day > c.$3 ? day : c.$3));
        final at = tz.TZDateTime.from(local, tz.UTC); // same instant as 10:00 local
        day = local.difference(DateTime(now.year, now.month, now.day)).inDays + 1;
        await _p.zonedSchedule(
          id++, c.$1, c.$2, at,
          Notify.reminderDetails(c.$2),
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        );
      }
    } catch (e) { quietCatch(e); }
  }
}
