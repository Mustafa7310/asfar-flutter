import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// تقدّم المتعلّم ومراجعة ما أخطأ فيه.
/// المراجعة المتباعدة: كل درس يُخطئ فيه يبدأ بفاصل يوم، ويتضاعف مع كل نجاح حتى سبعة عشر يومًا.
class LearnProgress {
  static const _key = 'learn.progress.v1';
  static Map<String, dynamic> _cache = {};
  static bool _loaded = false;

  static Future<void> _ensure() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw != null && raw.isNotEmpty) {
      try {
        _cache = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {
        _cache = {};
      }
    }
    _loaded = true;
  }

  static Future<void> _flush() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(_cache));
  }

  static Map<String, dynamic> _of(String lessonId) =>
      (_cache[lessonId] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};

  static Future<bool> isDone(String lessonId) async {
    await _ensure();
    return _of(lessonId)['done'] == true;
  }

  static Future<int> doneCount() async {
    await _ensure();
    return _cache.values.where((v) => v is Map && v['done'] == true).length;
  }

  /// يسجّل نتيجة درس: عدد التمارين، وعدد ما أخطأ فيه، وأول موعد مراجعة.
  static Future<void> finish(String lessonId, {required int total, required int missed}) async {
    await _ensure();
    final prev = _of(lessonId);
    final box = (prev['box'] as num?)?.toInt() ?? 0;
    final now = DateTime.now();
    final nextBox = missed == 0 ? (box + 1).clamp(0, 5) : 0;
    final days = const [1, 2, 4, 8, 17, 30][nextBox];
    _cache[lessonId] = {
      'done': true,
      'total': total,
      'missed': missed,
      'box': nextBox,
      'due': now.add(Duration(days: days)).toIso8601String(),
      'at': now.toIso8601String(),
    };
    await _flush();
  }

  /// الدروس المستحقة للمراجعة الآن.
  static Future<List<String>> due() async {
    await _ensure();
    final now = DateTime.now();
    final out = <String>[];
    _cache.forEach((id, v) {
      if (v is! Map) return;
      final d = DateTime.tryParse('${v['due'] ?? ''}');
      if (d != null && d.isBefore(now)) out.add(id);
    });
    return out;
  }

  static Future<void> reset() async {
    await _ensure();
    _cache = {};
    await _flush();
  }
}
