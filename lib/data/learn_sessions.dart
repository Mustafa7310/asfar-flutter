import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'learn_pack.dart';
import 'learn_srs.dart';

/// جلسات المراجعة: مجموعة مختلطة بين المحاور، وبوابة الوحدة، واختبار تحديد المستوى.
/// كلها محلية، وتعمل بلا شبكة، وتُبنى من عناصر سُجّلت فعلًا.
class LearnSessions {
  static const _key = 'learn.sessions.v1';
  static Map<String, dynamic> _c = {};
  static bool _loaded = false;

  static Future<void> _ensure() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        _c = (jsonDecode(raw) as Map).cast<String, dynamic>();
      } catch (_) {}
    }
    _loaded = true;
  }

  static Future<void> _flush() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(_c));
  }

  /// نسبة كل درس إلى وحدته: الوحدة هي المحور.
  static Map<String, String> topicOf(LearnPack pack) {
    final out = <String, String>{};
    for (final c in pack.courses) {
      for (final u in c.units) {
        for (final l in u.lessons) {
          out[l.id] = u.id;
        }
      }
    }
    return out;
  }

  /// شرط فتح المجموعة المختلطة: ثلاثة محاور مألوفة على الأقل، ومحور متقن، ومضيّ ١٢ ساعة.
  static Future<({bool open, int topicsFamiliar, int topicsProficient, Duration wait})> mixedGate(LearnPack pack) async {
    final map = topicOf(pack);
    final tm = await LearnSrsTopics.topicMastery(map);
    var familiar = 0, proficient = 0;
    tm.forEach((_, counts) {
      final f = counts[Mastery.familiar]! + counts[Mastery.proficient]! + counts[Mastery.mastered]!;
      final p = counts[Mastery.proficient]! + counts[Mastery.mastered]!;
      if (f > 0) familiar++;
      if (p > 0) proficient++;
    });
    // الشرط الزمني على وقت آخر مراجعة فعلية، لا على موعد الاستحقاق.
    final rows = await LearnSrs.table();
    DateTime? newest;
    for (final r in rows) {
      final at = DateTime.tryParse('${r['lastAt'] ?? ''}');
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }
    final since = newest == null ? const Duration(days: 365) : DateTime.now().difference(newest);
    final wait = const Duration(hours: 12) - since;
    return (
      open: familiar >= 3 && proficient >= 1 && wait <= Duration.zero,
      topicsFamiliar: familiar,
      topicsProficient: proficient,
      wait: wait.isNegative ? Duration.zero : wait,
    );
  }

  /// مجموعة مختلطة: ستة عناصر من ثلاثة محاور مختلفة على الأقل، ولا يُكرَّر آخر ما عُرض.
  static Future<List<String>> mixedSet(LearnPack pack, {int count = 6, int minTopics = 3}) async {
    final map = topicOf(pack);
    final rows = await LearnSrs.table();
    final byTopic = <String, List<String>>{};
    for (final r in rows) {
      if (r['ignored'] == true) continue;
      final lesson = '${r['id']}'.split('#').first;
      final t = map[lesson];
      if (t == null) continue;
      byTopic.putIfAbsent(t, () => []).add('${r['id']}');
    }
    if (byTopic.length < minTopics) return const [];
    await _ensure();
    final last = ((_c['mixedLast'] as List?) ?? const []).map((e) => '$e').toSet();
    final topics = byTopic.keys.toList()..sort((a, b) => byTopic[b]!.length.compareTo(byTopic[a]!.length));
    final out = <String>[];
    var i = 0;
    while (out.length < count && i < count * 4) {
      final t = topics[i % topics.length];
      final pool = byTopic[t]!.where((id) => !out.contains(id) && !last.contains(id)).toList();
      if (pool.isNotEmpty) out.add(pool[i % pool.length]);
      i++;
      if (i > 200) break;
    }
    _c['mixedLast'] = out;
    await _flush();
    return out;
  }

  /// بوابة الوحدة: فحص مختلط من دروس الوحدة، والتصحيح يعطي عناصر أخرى.
  static Future<List<String>> unitCheckpoint(LearnPack pack, String unitId, {int count = 6}) async {
    final map = topicOf(pack);
    final rows = await LearnSrs.table();
    await _ensure();
    final lastKey = 'unitLast:$unitId';
    final last = ((_c[lastKey] as List?) ?? const []).map((e) => '$e').toSet();
    final pool = [
      for (final r in rows)
        if (r['ignored'] != true && map['${r['id']}'.split('#').first] == unitId && !last.contains('${r['id']}')) '${r['id']}'
    ];
    final out = pool.take(count).toList();
    _c[lastKey] = out;
    await _flush();
    return out;
  }

  /// اختبار تحديد المستوى: حالة «تم الاختبار» غير «مكتمل»، والعناصر تدخل المراجعة مع ذلك.
  static Future<void> markTested(String lessonId) async {
    await _ensure();
    final list = ((_c['tested'] as List?) ?? const []).map((e) => '$e').toList();
    if (!list.contains(lessonId)) list.add(lessonId);
    _c['tested'] = list;
    await _flush();
  }

  static Future<bool> isTested(String lessonId) async {
    await _ensure();
    return ((_c['tested'] as List?) ?? const []).map((e) => '$e').contains(lessonId);
  }

  static Future<Set<String>> testedAll() async {
    await _ensure();
    return ((_c['tested'] as List?) ?? const []).map((e) => '$e').toSet();
  }
}
