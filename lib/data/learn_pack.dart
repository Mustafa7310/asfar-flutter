import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

/// خطوة في درس: شرح، أو تمرين من أنواع عدة.
/// كل خطوة تحمل مرجعها حين تحتاج نصًّا، ويُقرأ النص من مصادر التطبيق.
class LearnStep {
  final String kind; // explain | choice | order | match | fill | compare | produce
  final String title, text, prompt, why, note;
  final List<String> options, items, answers, refs;
  final List<List<String>> pairs;
  final int answer;
  const LearnStep({
    required this.kind,
    this.title = '',
    this.text = '',
    this.prompt = '',
    this.why = '',
    this.note = '',
    this.options = const [],
    this.items = const [],
    this.answers = const [],
    this.refs = const [],
    this.pairs = const [],
    this.answer = 0,
  });

  static const kinds = ['explain', 'choice', 'order', 'match', 'fill', 'compare', 'produce'];

  /// يُرجع null إذا كانت الخطوة ناقصة البيانات.
  static LearnStep? fromJson(Map j) {
    String s(String k) => '${j[k] ?? ''}'.trim();
    List<String> ls(String k) => [for (final x in (j[k] as List? ?? const [])) '$x'.trim()].where((x) => x.isNotEmpty).toList();
    final kind = s('kind');
    if (!kinds.contains(kind)) return null;
    final pairs = <List<String>>[];
    for (final p in (j['pairs'] as List? ?? const [])) {
      if (p is List && p.length >= 2) pairs.add(['${p[0]}'.trim(), '${p[1]}'.trim()]);
    }
    final st = LearnStep(
      kind: kind,
      title: s('title'), text: s('text'), prompt: s('prompt'), why: s('why'), note: s('note'),
      options: ls('options'), items: ls('items'), answers: ls('answers'), refs: ls('refs'),
      pairs: pairs, answer: (j['answer'] as num?)?.toInt() ?? 0,
    );
    return st.isValid ? st : null;
  }

  bool get isValid {
    switch (kind) {
      case 'explain':
        return text.isNotEmpty;
      case 'choice':
        return prompt.isNotEmpty && options.length >= 2 && answer >= 0 && answer < options.length;
      case 'order':
        return prompt.isNotEmpty && items.length >= 3;
      case 'match':
        return prompt.isNotEmpty && pairs.length >= 2;
      case 'fill':
        return prompt.isNotEmpty && answers.isNotEmpty;
      case 'compare':
        return prompt.isNotEmpty && refs.isNotEmpty;
      case 'produce':
        // خطوة إنتاج: يُطلب من المتعلّم أن يكتب من ذاكرته، ولا يُعرض له نصٌّ ينسخه.
        return prompt.isNotEmpty && answers.isNotEmpty;
    }
    return false;
  }
}

class LearnLesson {
  final String id, title, summary, source, sourceRef;
  final List<LearnStep> steps;
  const LearnLesson({required this.id, required this.title, required this.summary, required this.source, required this.sourceRef, required this.steps});
  int get exercises => steps.where((s) => s.kind != 'explain').length;
}

class LearnUnit {
  final String id, title, summary;
  final List<LearnLesson> lessons;
  const LearnUnit({required this.id, required this.title, required this.summary, required this.lessons});
}

class LearnCourse {
  final String id, title, subtitle, kind, language;
  final List<LearnUnit> units;
  const LearnCourse({required this.id, required this.title, required this.subtitle, required this.kind, required this.language, required this.units});
  int get lessons => units.fold(0, (a, u) => a + u.lessons.length);
}

/// حزمة التعلّم: بيانات لا كود، تُحدَّث من المستودع بلا إصدار تطبيق.
class LearnPack {
  final int version;
  final List<LearnCourse> courses;
  final List<String> dropped;
  final String origin;
  const LearnPack(this.version, this.courses, this.dropped, {this.origin = 'asset'});

  static const remoteUrl = 'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/learn.json';

  static Future<LearnPack> load({http.Client? client}) async {
    final local = parse(await rootBundle.loadString('assets/learn.json'));
    try {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse(remoteUrl)).timeout(const Duration(seconds: 8));
      if (client == null) c.close();
      if (r.statusCode == 200) {
        final remote = parse(utf8.decode(r.bodyBytes), origin: 'remote');
        if (remote.version > local.version && remote.courses.isNotEmpty && remote.dropped.isEmpty) return remote;
      }
    } catch (_) {}
    return local;
  }

  static LearnPack parse(String raw, {String origin = 'asset'}) {
    final dropped = <String>[];
    final doc = jsonDecode(raw) as Map<String, dynamic>;
    final version = (doc['version'] as num?)?.toInt() ?? 0;
    final courses = <LearnCourse>[];
    for (final c in (doc['courses'] as List? ?? const [])) {
      if (c is! Map) continue;
      final units = <LearnUnit>[];
      for (final u in (c['units'] as List? ?? const [])) {
        if (u is! Map) continue;
        final lessons = <LearnLesson>[];
        for (final l in (u['lessons'] as List? ?? const [])) {
          if (l is! Map) continue;
          final steps = <LearnStep>[];
          for (final s in (l['steps'] as List? ?? const [])) {
            if (s is! Map) {
              dropped.add('خطوة غير مفهومة في «${l['title']}»');
              continue;
            }
            final st = LearnStep.fromJson(s);
            if (st == null) {
              dropped.add('خطوة ناقصة في «${l['title']}»: ${s['kind']}');
              continue;
            }
            steps.add(st);
          }
          if (steps.isEmpty) {
            dropped.add('درس بلا خطوات: ${l['title']}');
            continue;
          }
          // فراغ مولَّد آليًا من نص الدرس نفسه إن لم يكن في الحزمة فراغ.
          if (!steps.any((x) => x.kind == 'fill' && x.title.contains('مولَّد'))) {
            final explain = steps.where((x) => x.kind == 'explain' && x.text.isNotEmpty).toList();
            final g = explain.isEmpty
                ? null
                : ClozeGen.fromText(explain.first.text, ref: '${l['source_ref'] ?? ''}');
            if (g != null) steps.add(g);
          }
          final src = '${l['source'] ?? ''}'.trim();
          if (src.isEmpty) dropped.add('درس بلا مصدر مسمّى: ${l['title']}');
          lessons.add(LearnLesson(
            id: '${l['id']}', title: '${l['title']}', summary: '${l['summary'] ?? ''}',
            source: src, sourceRef: '${l['source_ref'] ?? ''}', steps: steps,
          ));
        }
        if (lessons.isNotEmpty) {
          units.add(LearnUnit(id: '${u['id']}', title: '${u['title']}', summary: '${u['summary'] ?? ''}', lessons: lessons));
        }
      }
      if (units.isNotEmpty) {
        courses.add(LearnCourse(
          id: '${c['id']}', title: '${c['title']}', subtitle: '${c['subtitle'] ?? ''}',
          kind: '${c['kind'] ?? 'researcher'}', language: '${c['language'] ?? ''}', units: units,
        ));
      }
    }
    return LearnPack(version, courses, dropped, origin: origin);
  }

  LearnLesson? lesson(String id) {
    for (final c in courses) {
      for (final u in c.units) {
        for (final l in u.lessons) {
          if (l.id == id) return l;
        }
      }
    }
    return null;
  }
}


/// توليد فراغات تلقائية من نصوص التطبيق نفسها: تُحسب الكلمات المتكررة في النص،
/// ثم يُفرغ أعلاها تكرارًا بعد استثناء أدوات الربط.
class ClozeGen {
  static const stop = {
    'في','من','على','إلى','عن','أن','إن','ما','لا','هو','هي','هم','كان','كانت','قد','ثم','أو','و','التي','الذي',
    'هذا','هذه','ذلك','تلك','بين','بعد','قبل','كل','بعض','حتى','إذا','كما','لكن','عند','لدى','مع','وهو','ومن',
  };

  static List<String> tokens(String text) => text
      .split(RegExp(r'[^\u0621-\u064A\u05D0-\u05EA\u0590-\u05FF]+'))
      .map((w) => w.trim())
      .where((w) => w.isNotEmpty)
      .toList();

  static Map<String, int> freq(String text) {
    final out = <String, int>{};
    for (final t in tokens(text)) {
      final k = _norm(t);
      if (k.length < 3 || stop.contains(k)) continue;
      out[k] = (out[k] ?? 0) + 1;
    }
    return out;
  }

  /// الكلمات المفتاحية: الأعلى تكرارًا، والأطول عند التساوي.
  static List<String> keywords(String text, {int n = 3}) {
    final f = freq(text);
    final keys = f.keys.toList()
      ..sort((a, b) {
        final c = f[b]!.compareTo(f[a]!);
        return c != 0 ? c : b.length.compareTo(a.length);
      });
    return keys.take(n).toList();
  }

  static String _norm(String s) => s
      .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي');

  /// يبني خطوة «فراغ» من نص جاهز، بلا نص خارج التطبيق.
  static LearnStep? fromText(String text, {String ref = '', String title = ''}) {
    final keys = keywords(text, n: 1);
    if (keys.isEmpty) return null;
    final target = keys.first;
    final body = text.replaceFirst(RegExp(RegExp.escape(target), caseSensitive: false), '⬚');
    if (body == text) return null;
    return LearnStep(
      kind: 'fill',
      title: title.isEmpty ? 'فراغ مولَّد من النص' : title,
      prompt: body,
      answers: [target],
      refs: [if (ref.isNotEmpty) ref],
      why: 'الكلمة المطلوبة هي أكثر كلمات النص تكرارًا بعد أدوات الربط.',
    );
  }
}
