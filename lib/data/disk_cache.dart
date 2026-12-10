import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/log.dart';

/// كاش المصادر (أصحاحات التوراة، سور التفسير والقرآن، نصوص bolls) على القرص
/// بدل SharedPreferences: كل SharedPreferences يُقرأ كاملًا عند الإقلاع ويُعاد
/// كتابته كاملًا عند كل حفظ، فتراكم مئات الأصحاحات فيه يُبطئ التطبيق ويكبّر
/// النسخ الاحتياطية. هنا ملف واحد لكل مفتاح داخل مجلد الدعم، بسقف عددي يُحذف
/// عنده الأقدم كتابةً (الكاش يُنزَّل من جديد عند الحاجة، ولا يمس بيانات المستخدم).
class DiskCache {
  DiskCache._();

  /// سقف عدد الملفات؛ عند تجاوزه يُحذف الأقدم كتابةً.
  static const int maxFiles = 400;
  static const int _pruneBatch = 80;

  /// بادئات المفاتيح التي كانت تُحفظ في SharedPreferences وتُنقل مرة واحدة.
  static const legacyPrefixes = <String>[
    'asfar_bible_',
    'asfar_bolls_',
    'asfar_qtafsir_',
    'asfar_quran_surahs',
    'asfar_quran_hafs_',
  ];

  static Directory? _dir;
  static int _writes = 0;

  /// بادئات محميّة: ما نزّله المستخدم صراحةً (كتاب تفسير كامل) لا يُقلَّم.
  static const _pinKey = 'asfar_cache_pin_v1';

  static Future<Set<String>> pins() async {
    try {
      final p = await SharedPreferences.getInstance();
      return (p.getStringList(_pinKey) ?? const <String>[]).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> pinPrefix(String prefix) async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = (p.getStringList(_pinKey) ?? const <String>[]).toSet()..add(prefix);
      await p.setStringList(_pinKey, s.toList());
    } catch (_) {}
  }

  static Future<void> unpinPrefix(String prefix) async {
    try {
      final p = await SharedPreferences.getInstance();
      final s = (p.getStringList(_pinKey) ?? const <String>[]).toSet()..remove(prefix);
      await p.setStringList(_pinKey, s.toList());
    } catch (_) {}
  }

  static Future<Directory> _ensureDir() async {
    final c = _dir;
    if (c != null) return c;
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/asfar_cache');
    if (!await d.exists()) await d.create(recursive: true);
    return _dir = d;
  }

  /// اسم ملف آمن للمفتاح؛ المفاتيح الطويلة تُختصر مع بصمة FNV-1a لتفادي التصادم.
  static String fileName(String key) {
    final safe = key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (safe.length <= 80) return safe;
    var h = 0x811c9dc5;
    for (final u in key.codeUnits) {
      h ^= u;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return '${safe.substring(0, 60)}_${h.toRadixString(16)}';
  }

  static Future<String?> read(String key) async {
    try {
      final d = await _ensureDir();
      final f = File('${d.path}/${fileName(key)}');
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String key, String value) async {
    try {
      final d = await _ensureDir();
      await File('${d.path}/${fileName(key)}').writeAsString(value);
      if (++_writes % 20 == 0) await prune(d);
    } catch (e) { quietCatch(e); }
  }

  static Future<void> prune([Directory? dir]) async {
    try {
      final d = dir ?? await _ensureDir();
      final pinned = [for (final k in await pins()) fileName(k)];
      final files = <FileSystemEntity>[];
      await for (final e in d.list()) {
        if (e is! File) continue;
        final n = e.uri.pathSegments.last;
        if (pinned.any(n.startsWith)) continue; // تنزيل صريح من المستخدم
        files.add(e);
      }
      if (files.length <= maxFiles) return;
      final stamped = <(DateTime, File)>[];
      for (final e in files) {
        final f = e as File;
        try {
          stamped.add(((await f.stat()).modified, f));
        } catch (e) { quietCatch(e); }
      }
      stamped.sort((a, b) => a.$1.compareTo(b.$1));
      final drop = files.length - maxFiles + _pruneBatch;
      for (var i = 0; i < drop && i < stamped.length; i++) {
        try {
          await stamped[i].$2.delete();
        } catch (e) { quietCatch(e); }
      }
    } catch (e) { quietCatch(e); }
  }

  /// عدد الملفات التي يبدأ اسمها ببادئة المفتاح [prefix] (لعدّ السور المنزّلة).
  static Future<int> countPrefix(String prefix) async {
    try {
      final d = await _ensureDir();
      final head = fileName(prefix);
      var n = 0;
      await for (final e in d.list()) {
        if (e is File && e.uri.pathSegments.last.startsWith(head)) n++;
      }
      return n;
    } catch (_) {
      return 0;
    }
  }

  /// حذف كل ملفات بادئة [prefix] (تنزيل/حذف تفسير كامل).
  static Future<void> removePrefix(String prefix) async {
    try {
      final d = await _ensureDir();
      final head = fileName(prefix);
      await for (final e in d.list()) {
        if (e is File && e.uri.pathSegments.last.startsWith(head)) {
          try {
            await e.delete();
          } catch (e) { quietCatch(e); }
        }
      }
    } catch (e) { quietCatch(e); }
  }

  /// نقل مفاتيح الكاش القديمة من SharedPreferences إلى الملفات مرة واحدة.
  /// لا يُحذف مفتاح إلا بعد التأكد أن محتواه صار في ملف، ولا يُمس أي مفتاح
  /// آخر (ملاحظات، تظليل، دفتر...).
  static Future<int> migrateLegacyPrefs() async {
    var moved = 0;
    try {
      final p = await SharedPreferences.getInstance();
      final keys = p.getKeys().where((k) => legacyPrefixes.any(k.startsWith)).toList();
      if (keys.isEmpty) return 0;
      for (final k in keys) {
        final v = p.get(k);
        if (v is! String) continue;
        if (await read(k) == null) await write(k, v);
        if (await read(k) != null) {
          await p.remove(k);
          moved++;
        }
      }
    } catch (e) { quietCatch(e); }
    return moved;
  }
}
