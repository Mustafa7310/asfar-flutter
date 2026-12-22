import 'package:shared_preferences/shared_preferences.dart';

import '../data/notifications_feed.dart';
import 'notify.dart';

/// يوصل إشعارات المكتبة والتطبيق إلى إشعارات أندرويد الحقيقية، لا داخل التطبيق فقط.
/// بلا خادم: يُفحص الملف المنشور عند فتح التطبيق وعند العودة إليه، مع منع التكرار
/// بالمعرّف، واحترام ساعات الهدوء (٢٢:٠٠–٠٨:٠٠)، وسقف ثلاثة إشعارات في اليوم.
class NoticesNotify {
  NoticesNotify._();

  static const _seenKey = 'asfar_notices_seen_v1';
  static const _sinceKey = 'asfar_notices_since_v1';
  static const _perDay = 3;

  static Future<void> check() async {
    try {
      final p = await SharedPreferences.getInstance();
      final now = DateTime.now();
      // أول تشغيل: ما قبل اليوم لا يُشعر به، فلا يصل المستخدمَ تاريخٌ قديم.
      final since = p.getInt(_sinceKey);
      if (since == null) {
        await p.setInt(_sinceKey, now.millisecondsSinceEpoch);
        return;
      }
      final seen = (p.getStringList(_seenKey) ?? const []).toSet();
      final read = await NotificationsFeed.readIds();
      final items = await NotificationsFeed.load();
      final fresh = <AppNotice>[];
      for (final n in items) {
        if (seen.contains(n.id) || read.contains(n.id)) continue;
        final t = DateTime.tryParse(n.date);
        if (t != null && t.millisecondsSinceEpoch < since) {
          seen.add(n.id);
          continue;
        }
        fresh.add(n);
      }
      if (fresh.isEmpty) {
        await p.setStringList(_seenKey, seen.toList());
        return;
      }
      final quiet = now.hour >= 22 || now.hour < 8;
      if (quiet) return; // تبقى جديدة حتى ينتهي وقت الهدوء
      final dayKey = 'asfar_notices_day_${now.toIso8601String().substring(0, 10)}';
      final today = p.getInt(dayKey) ?? 0;
      final room = _perDay - today;
      if (room <= 0) return;
      var sent = 0;
      for (final n in fresh) {
        if (sent >= room) break;
        await Notify.news(n.title, n.body.isEmpty ? n.title : n.body, id: n.id.hashCode & 0x7fffffff);
        seen.add(n.id);
        sent++;
      }
      await p.setStringList(_seenKey, seen.toList());
      await p.setInt(dayKey, today + sent);
    } catch (_) {
      // لا شيء: الإشعار داخل التطبيق يبقى يعمل.
    }
  }
}
