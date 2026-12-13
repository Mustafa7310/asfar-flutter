import 'dart:convert';

import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:shared_preferences/shared_preferences.dart';

/// أربع درجات جواب، كما في أنظمة المراجعة المتباعدة.
enum Grade { again, hard, good, easy }

/// مستويات الإتقان: دون ٧٠٪ محاولة، و٧٠–٩٩٪ مألوف، و١٠٠٪ متقن، ثم راسخ بعد استقرار طويل.
enum Mastery { attempted, familiar, proficient, mastered }

String masteryName(Mastery m) => switch (m) {
      Mastery.attempted => 'محاولة',
      Mastery.familiar => 'مألوف',
      Mastery.proficient => 'متقن',
      Mastery.mastered => 'راسخ',
    };

/// جدولة FSRS لكل عنصر (درس أو خطوة)، وسجل الأخطاء، والإتقان، والسلسلة.
/// كل شيء محلي في الجهاز، بلا شبكة وبلا حساب.
class LearnSrs {
  static const _key = 'learn.srs.v1';
  static const _streakKey = 'learn.streak.v1';
  static final _scheduler = fsrs.Scheduler(
    desiredRetention: 0.9,
    learningSteps: const [Duration(minutes: 1), Duration(minutes: 10)],
    relearningSteps: const [Duration(minutes: 10)],
  );

  static Map<String, dynamic> _items = {};
  static Map<String, dynamic> _streak = {};
  static bool _loaded = false;

  static Future<void> _ensure() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    for (final entry in [(_key, (m) => _items = m), (_streakKey, (m) => _streak = m)]) {
      final raw = p.getString(entry.$1);
      if (raw != null && raw.isNotEmpty) {
        try {
          entry.$2(jsonDecode(raw) as Map<String, dynamic>);
        } catch (_) {}
      }
    }
    _loaded = true;
  }

  static Future<void> _flush() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(_items));
    await p.setString(_streakKey, jsonEncode(_streak));
  }

  static Map<String, dynamic> _row(String id) =>
      (_items[id] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};

  static fsrs.Card _card(String id) {
    final m = _row(id)['card'];
    if (m is Map) {
      try {
        return fsrs.Card.fromMap(m.cast<String, dynamic>());
      } catch (_) {}
    }
    return fsrs.Card(cardId: id.hashCode, due: DateTime.now().toUtc());
  }

  static Mastery masteryOf(Map<String, dynamic> r) {
    final seen = (r['seen'] as num?)?.toInt() ?? 0;
    final ok = (r['correct'] as num?)?.toInt() ?? 0;
    if (seen == 0) return Mastery.attempted;
    final acc = ok / seen;
    Mastery base;
    if (acc < 0.7) {
      base = Mastery.attempted;
    } else if (acc < 1.0) {
      base = Mastery.familiar;
    } else {
      final stab = (r['stability'] as num?)?.toDouble() ?? 0;
      base = stab >= 21 ? Mastery.mastered : Mastery.proficient;
    }
    // هبوط درجة واحدة عن كل خطأ في مجموعة مختلطة، ولا يهبط تحت «محاولة».
    final drop = (r['demoted'] as num?)?.toInt() ?? 0;
    final i = (base.index - drop).clamp(0, Mastery.values.length - 1);
    return Mastery.values[i];
  }

  /// يسجّل جوابًا واحدًا على عنصر، ويعيد موعده القادم.
  static Future<DateTime> grade(String id, Grade g, {DateTime? at, bool mixed = false}) async {
    await _ensure();
    final now = (at ?? DateTime.now()).toUtc();
    final r = _row(id);
    final card = _card(id);
    final res = _scheduler.reviewCard(card, switch (g) {
      Grade.again => fsrs.Rating.again,
      Grade.hard => fsrs.Rating.hard,
      Grade.good => fsrs.Rating.good,
      Grade.easy => fsrs.Rating.easy,
    }, reviewDateTime: now);

    final seen = (r['seen'] as num?)?.toInt() ?? 0;
    final correct = (r['correct'] as num?)?.toInt() ?? 0;
    final misses = (r['misses'] as num?)?.toInt() ?? 0;
    var consecutive = (r['consecutive'] as num?)?.toInt() ?? 0;
    final ok = g != Grade.again;
    consecutive = ok ? consecutive + 1 : 0;

    final next = <String, dynamic>{
      'card': res.card.toMap(),
      'seen': seen + 1,
      'correct': correct + (ok ? 1 : 0),
      'misses': misses + (ok ? 0 : 1),
      'consecutive': consecutive,
      'stability': res.card.stability ?? 0,
      'due': res.card.due.toIso8601String(),
      'at': now.toIso8601String(),
      'ignored': r['ignored'] == true,
      'manual': r['manual'] == true,
      'last': g.name,
      'lastAt': now.toIso8601String(),
      // خطأ في مجموعة مختلطة يهبط بالمستوى درجة واحدة، كما في البند ٤.
      'demoted': ((r['demoted'] as num?)?.toInt() ?? 0) + (mixed && !ok ? 1 : 0),
    };
    _items[id] = next;
    if (!ok) await _touchStreak(broke: true);
    await _flush();
    return res.card.due;
  }

  /// كل ما أخطأ فيه المتعلّم ولم يصل فيه إلى نجاحين متتاليين.
  static Future<List<String>> mistakes({int limit = 10}) async {
    await _ensure();
    final rows = <(String, DateTime)>[];
    _items.forEach((id, v) {
      if (v is! Map) return;
      if (v['ignored'] == true) return;
      final misses = (v['misses'] as num?)?.toInt() ?? 0;
      final cons = (v['consecutive'] as num?)?.toInt() ?? 0;
      if (misses > 0 && cons < 2) {
        rows.add((id, DateTime.tryParse('${v['due'] ?? ''}') ?? DateTime.now()));
      }
    });
    rows.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final r in rows.take(limit)) r.$1];
  }

  /// المستحقّ الآن، الأقدم موعدًا أولًا.
  static Future<List<String>> due({int limit = 30}) async {
    await _ensure();
    final now = DateTime.now();
    final rows = <(String, DateTime)>[];
    _items.forEach((id, v) {
      if (v is! Map || v['ignored'] == true) return;
      final d = DateTime.tryParse('${v['due'] ?? ''}');
      if (d != null && d.isBefore(now)) rows.add((id, d));
    });
    rows.sort((a, b) => a.$2.compareTo(b.$2));
    return [for (final r in rows.take(limit)) r.$1];
  }

  /// مراجعة اليوم: المستحقّ أولًا، ثم عنصران من وحدات أقدم لئلا يُنسى القديم.
  static Future<List<String>> todayReview({int limit = 12}) async {
    final d = await due(limit: limit);
    if (d.length >= limit) return d;
    await _ensure();
    final older = <(String, DateTime)>[];
    _items.forEach((id, v) {
      if (v is! Map || v['ignored'] == true) return;
      if (d.contains(id)) return;
      final due = DateTime.tryParse('${v['due'] ?? ''}');
      if (due != null) older.add((id, due));
    });
    older.sort((a, b) => a.$2.compareTo(b.$2));
    return [...d, ...older.take(2).map((e) => e.$1)];
  }

  /// عنصر «صعب»: أخطأ فيه المتعلّم أربع مرات، وعلاجه تغيير الخطوة لا تكرارها.
  static Future<List<String>> hard() async {
    await _ensure();
    return [
      for (final e in _items.entries)
        if (e.value is Map && ((e.value['misses'] as num?)?.toInt() ?? 0) >= 4 && e.value['ignored'] != true) e.key
    ];
  }

  static Future<void> setIgnored(String id, bool ignored) async {
    await _ensure();
    final r = _row(id);
    r['ignored'] = ignored;
    _items[id] = r;
    await _flush();
  }

  static Future<void> setManual(String id, bool manual) async {
    await _ensure();
    final r = _row(id);
    r['manual'] = manual;
    _items[id] = r;
    await _flush();
  }

  /// لوحة الحالة: كل عنصر بموعده ومستوى إتقانه.
  static Future<List<Map<String, dynamic>>> table() async {
    await _ensure();
    final out = <Map<String, dynamic>>[];
    _items.forEach((id, v) {
      if (v is! Map) return;
      final m = v.cast<String, dynamic>();
      out.add({
        'id': id,
        'due': m['due'],
        'seen': m['seen'] ?? 0,
        'misses': m['misses'] ?? 0,
        'mastery': masteryName(masteryOf(m)),
        'ignored': m['ignored'] == true,
        'hard': ((m['misses'] as num?)?.toInt() ?? 0) >= 4,
      });
    });
    out.sort((a, b) => '${a['due']}'.compareTo('${b['due']}'));
    return out;
  }

  static Future<Map<Mastery, int>> masteryCounts() async {
    await _ensure();
    final out = {for (final m in Mastery.values) m: 0};
    _items.forEach((_, v) {
      if (v is! Map) return;
      out[masteryOf(v.cast<String, dynamic>())] = out[masteryOf(v.cast<String, dynamic>())]! + 1;
    });
    return out;
  }

  // ---------- السلسلة: تجميد يُكتسب بعد سبعة أيام نظيفة، وإصلاح ثلاثة أيام ----------

  static Future<void> _touchStreak({bool broke = false}) async {
    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day).toIso8601String();
    final last = '${_streak['day'] ?? ''}';
    if (last == day) return;
    final count = (_streak['count'] as num?)?.toInt() ?? 0;
    _streak['count'] = broke ? count : count + 1;
    _streak['day'] = day;
    if (broke) _streak['repair'] = ((_streak['repair'] as num?)?.toInt() ?? 0) + 1;
    if ((_streak['count'] as num? ?? 0) >= 7 && _streak['freeze'] != true) _streak['freeze'] = true;
  }

  static Future<Map<String, dynamic>> streak() async {
    await _ensure();
    return {
      'count': (_streak['count'] as num?)?.toInt() ?? 0,
      'freeze': _streak['freeze'] == true,
      'repair': (_streak['repair'] as num?)?.toInt() ?? 0,
    };
  }

  static Future<void> reset() async {
    await _ensure();
    _items = {};
    _streak = {};
    await _flush();
  }
}

/// امتداد: المحاور والمجموعة المختلطة وبوابة الوحدة.
/// المحور هو الوحدة، والعنصر يُنسب إليها عبر معرّف درسه.
extension LearnSrsTopics on LearnSrs {
  static Future<Map<String, Map<Mastery, int>>> topicMastery(Map<String, String> itemTopic) async {
    final t = await LearnSrs.table();
    final out = <String, Map<Mastery, int>>{};
    for (final row in t) {
      final id = '${row['id']}';
      final lesson = id.split('#').first;
      final topic = itemTopic[lesson];
      if (topic == null) continue;
      final m = Mastery.values.firstWhere((x) => masteryName(x) == row['mastery'], orElse: () => Mastery.attempted);
      out.putIfAbsent(topic, () => {for (final k in Mastery.values) k: 0});
      out[topic]![m] = out[topic]![m]! + 1;
    }
    return out;
  }
}
