import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// إشعار واحد: تعديل في المكتبة، أو تحديث في التطبيق، أو مستجدّات نسخة.
class AppNotice {
  /// مكتبة: أُضيف/عُدّل في الكتالوج. تطبيق: تحديث أو مستجدّات نسخة.
  final String id, kind, title, body, date;
  /// وجهة الانتقال: مكتبة أو مجلد في الكتالوج (فارغ إن لم يكن).
  final String libraryId, folderId;
  /// رقم النسخة لإشعارات التطبيق (فارغ لغيره).
  final String version;
  final String url;
  const AppNotice({
    required this.id, required this.kind, required this.title, required this.body,
    required this.date, this.libraryId = '', this.folderId = '', this.version = '',
    this.url = '',
  });
  bool get isApp => kind == 'app' || kind == 'version' || kind == 'update';
}

/// تغذية الإشعارات: تُقرأ من المستودع وتُخزَّن، فتُعرض بلا إنترنت بآخر ما عُرف.
class NotificationsFeed {
  static const remoteUrl =
      'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/notifications.json';

  static Future<File> _cache() async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory('${d.path}/packs');
    await dir.create(recursive: true);
    return File('${dir.path}/notifications.json');
  }

  static List<AppNotice> parse(String raw) {
    final j = jsonDecode(raw);
    final list = j is Map ? (j['notifications'] ?? j['items'] ?? j['entries']) : j;
    final out = <AppNotice>[];
    for (final e in (list is List ? list : const [])) {
      if (e is! Map) continue;
      final title = '${e['title'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      final kind = '${e['type'] ?? e['kind'] ?? 'library'}'.trim();
      final date = '${e['date'] ?? e['at'] ?? e['published_at'] ?? ''}'.trim();
      final id = '${e['id'] ?? ''}'.trim();
      out.add(AppNotice(
        id: id.isEmpty ? '$kind|$date|$title' : id,
        kind: kind,
        title: title,
        body: '${e['body'] ?? e['summary'] ?? e['text'] ?? ''}'.trim(),
        date: date,
        libraryId: '${e['library'] ?? e['library_id'] ?? ''}'.trim(),
        folderId: '${e['folder'] ?? e['folder_id'] ?? ''}'.trim(),
        version: '${e['version'] ?? ''}'.trim(),
        url: '${e['url'] ?? ''}'.trim(),
      ));
    }
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  /// المخزّن أولًا (يعمل بلا إنترنت)، ثم الشبكة تحدّثه إن وصلت.
  static Future<List<AppNotice>> load() async {
    final c = await _cache();
    List<AppNotice> local = const [];
    if (await c.exists()) {
      try {
        local = parse(await c.readAsString());
      } catch (_) {}
    }
    try {
      final r = await http.get(Uri.parse(remoteUrl)).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200 && r.bodyBytes.isNotEmpty) {
        final fresh = parse(utf8.decode(r.bodyBytes));
        await c.writeAsString(utf8.decode(r.bodyBytes));
        return fresh;
      }
    } catch (_) {}
    return local;
  }

  /// المعرّفات المقروءة: تُحفظ على الجهاز، ومنها يُحسب عدّاد غير المقروء.
  static const _readKey = 'asfar_notices_read_v1';

  static Future<Set<String>> readIds() async {
    final p = await SharedPreferences.getInstance();
    return (p.getStringList(_readKey) ?? const []).toSet();
  }

  static Future<void> markRead(Iterable<String> ids) async {
    final p = await SharedPreferences.getInstance();
    final s = (p.getStringList(_readKey) ?? const []).toSet()..addAll(ids);
    await p.setStringList(_readKey, s.toList());
  }
}
