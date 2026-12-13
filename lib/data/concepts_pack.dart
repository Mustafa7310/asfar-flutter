import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'refs.dart';

/// شاهد على مفهوم: مرجع فقط، ونصه يُقرأ من مصادر التطبيق عند العرض.
/// لا يُكتب نص كتابي داخل الحزمة، فلا يمكن أن يخالف النص الذي يقرأه المستخدم.
class ConceptEvidence {
  final String ref;
  final String note;
  final Ref? parsed;
  const ConceptEvidence(this.ref, {this.note = '', this.parsed});
}

/// رأي طائفة أو مذهب، منسوب إلى صاحبه، ومعه مصدره المسمّى.
class ConceptView {
  final String holder, position, source, status; // status: adopted | solid | needs_verification
  const ConceptView(this.holder, this.position, this.source, this.status);
}

class ReligionConcept {
  final String id, religion, title, summary, status;
  final List<ConceptEvidence> evidences;
  final List<ConceptView> views;
  final List<ConceptEvidence> refutations;
  const ReligionConcept({
    required this.id, required this.religion, required this.title, required this.summary,
    required this.status, required this.evidences, required this.views, required this.refutations,
  });
}

/// حزمة المفاهيم: بيانات لا كود، تُحدَّث بلا إصدار تطبيق.
class ConceptsPack {
  final int version;
  final List<ReligionConcept> concepts;
  final List<String> dropped;
  const ConceptsPack(this.version, this.concepts, this.dropped);

  static const religions = ['islam', 'christianity', 'judaism'];
  static const religionNames = {'islam': 'الإسلام', 'christianity': 'المسيحية', 'judaism': 'اليهودية'};

  List<ReligionConcept> of(String religion) => [for (final c in concepts) if (c.religion == religion) c];

  List<ReligionConcept> search(String q) {
    final t = q.trim();
    if (t.isEmpty) return concepts;
    return [
      for (final c in concepts)
        if (c.title.contains(t) || c.summary.contains(t) || c.evidences.any((e) => e.ref.contains(t)) || c.views.any((v) => v.holder.contains(t)))
          c
    ];
  }

  /// تحميل الحزمة مع تحقّق: كل شاهد أو نفي لا يُفهم مرجعه يُسقط ويُذكر في [dropped]،
  /// وكل رأي بلا مصدر مسمّى يُسقط، ولا نفي في الإسلام.
  static Future<ConceptsPack> load() async {
    final raw = await rootBundle.loadString('assets/concepts.json');
    return parse(raw);
  }

  static ConceptsPack parse(String raw) {
    final dropped = <String>[];
    final doc = jsonDecode(raw) as Map<String, dynamic>;
    final version = (doc['version'] as num?)?.toInt() ?? 0;
    final list = <ReligionConcept>[];
    for (final c in (doc['concepts'] as List? ?? const [])) {
      if (c is! Map) continue;
      final religion = '${c['religion'] ?? ''}';
      if (!religions.contains(religion)) {
        dropped.add('مفهوم بدين غير معروف: ${c['title'] ?? c['id']}');
        continue;
      }
      List<ConceptEvidence> readRefs(List? src, String kind) {
        final out = <ConceptEvidence>[];
        for (final e in src ?? const []) {
          final ref = '${(e as Map)['ref'] ?? ''}';
          final parsed = parseRef(ref);
          if (parsed == null) {
            dropped.add('$kind بلا مرجع مفهوم في «${c['title']}»: $ref');
            continue;
          }
          out.add(ConceptEvidence(ref, note: '${e['note'] ?? ''}', parsed: parsed));
        }
        return out;
      }

      final views = <ConceptView>[];
      for (final v in (c['views'] as List? ?? const [])) {
        final source = '${(v as Map)['source'] ?? ''}'.trim();
        final holder = '${v['holder'] ?? ''}'.trim();
        if (source.isEmpty || holder.isEmpty) {
          dropped.add('رأي بلا مصدر في «${c['title']}»: $holder');
          continue;
        }
        views.add(ConceptView(holder, '${v['position'] ?? ''}', source, '${v['status'] ?? 'needs_verification'}'));
      }

      final refutations = religion == 'islam' ? <ConceptEvidence>[] : readRefs(c['refutations'] as List?, 'نفي');

      list.add(ReligionConcept(
        id: '${c['id']}', religion: religion, title: '${c['title']}', summary: '${c['summary']}',
        status: '${c['status'] ?? 'needs_work'}',
        evidences: readRefs(c['evidences'] as List?, 'شاهد'),
        views: views, refutations: refutations,
      ));
    }
    return ConceptsPack(version, list, dropped);
  }
}
