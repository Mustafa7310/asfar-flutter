import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../core/log.dart';
import 'refs.dart';
import '../core/num_safe.dart';

/// شاهد على مفهوم: مرجع فقط، ونصه يُقرأ من مصادر التطبيق عند العرض.
/// لا يُكتب نص كتابي داخل الحزمة، فلا يمكن أن يخالف النص الذي يقرأه المستخدم.
class ConceptEvidence {
  final String ref;
  final String note;
  final Ref? parsed;
  const ConceptEvidence(this.ref, {this.note = '', this.parsed});
}

/// رأي طائفة أو مذهب، منسوب إلى صاحبه، ومعه مصدره المسمّى.
/// و[sourceRef] مرجع مقروء داخل التطبيق حين أمكن، فيُراجع القارئ بنفسه.
class ConceptView {
  final String holder, position, source, status; // status: adopted | solid | needs_verification
  final String sourceRef;
  final Ref? parsedRef;
  const ConceptView(this.holder, this.position, this.source, this.status, {this.sourceRef = '', this.parsedRef});
}

class ReligionConcept {
  final String id, religion, category, title, summary, status;
  final List<ConceptEvidence> evidences;
  final List<ConceptView> views;
  final List<ConceptEvidence> refutations;

  /// معرّفات مفاهيم ذات صلة. حقل اختياري: غيابه أو فراغه لا يُسقط شيئًا،
  /// والمعرّف غير الموجود في الحزمة يُتجاهل عند العرض بلا رسالة.
  final List<String> related;
  const ReligionConcept({
    required this.id, required this.religion, required this.category, required this.title, required this.summary,
    required this.status, required this.evidences, required this.views, required this.refutations,
    this.related = const [],
  });
}

/// رابط على مستوى الشاهد: توافق بين شاهد وشاهد من دين آخر، أو تعارض مع نص
/// إسلامي ردّ عليه. بيانات لا كود: تُزاد في الحزمة بلا إصدار تطبيق.
/// [a] الشاهد الذي يحمل الوسم، و[b] الطرف الآخر. ولا يُقبل رابط مرجعه غير مفهوم.
class WitnessLink {
  final String a, b, kind, by, note; // kind: concord | refute — by: quran | sunna
  final bool verified;
  final Ref? pa, pb;
  const WitnessLink({
    required this.a, required this.b, required this.kind, this.by = '', this.note = '',
    this.verified = false, this.pa, this.pb,
  });
  bool get isConcord => kind == 'concord';
  bool get isQuran => by == 'quran';
  /// الطرف المقابل للشاهد [ref] في هذا الرابط.
  String other(String ref) => a == ref ? b : a;
}

/// حزمة المفاهيم: بيانات لا كود، تُحدَّث بلا إصدار تطبيق.
class ConceptsPack {
  final int version;
  final List<ReligionConcept> concepts;
  final List<String> dropped;
  final String origin; // asset | remote
  /// فهرس الشواهد: توافقات وردود على مستوى الشاهد نفسه، لا على مستوى المفهوم.
  final List<WitnessLink> links;
  const ConceptsPack(this.version, this.concepts, this.dropped, {this.origin = 'asset', this.links = const []});

  static const religions = ['islam', 'christianity', 'judaism'];
  static const statusNames = {'solid': 'مكتمل', 'in_progress': 'قيد الإكمال', 'needs_work': 'يحتاج عمل'};
  int get completedCount => concepts.where((c) => c.status == 'solid').length;

  /// المفاهيم ذات الصلة الموجودة فعلًا، بلا تكرار وبلا المعرّف نفسه.
  List<ReligionConcept> relatedOf(ReligionConcept c) {
    final out = <ReligionConcept>[];
    for (final id in c.related) {
      if (out.any((x) => x.id == id)) continue;
      final hit = concepts.where((x) => x.id == id).toList();
      if (hit.isEmpty) continue;
      out.add(hit.first);
    }
    return out;
  }
  int get inProgressCount => concepts.where((c) => c.status != 'solid').length;
  static const religionNames = {'islam': 'الإسلام', 'christianity': 'المسيحية', 'judaism': 'اليهودية'};

  /// عنوان الحزمة المنشورة على فرع packs (خارج فروع البناء، فلا يُشغّل إصدارًا):
  /// تُحدَّث هناك فتصل للتطبيق بلا إصدار جديد.
  static const remoteUrl = 'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/concepts.json';

  /// مفتاح مقارنة المراجع: بلا فراغات زائدة، فتُطابق الحزمة نفسها بنفسها.
  static String refKey(String ref) => ref.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// التوافقات المسجّلة للشاهد [ref] مع شواهد من أديان أخرى.
  List<WitnessLink> concordOf(String ref) {
    final k = refKey(ref);
    return [for (final l in links) if (l.isConcord && refKey(l.a) == k) l];
  }

  /// الردود المسجّلة على الشاهد [ref] من نص إسلامي (قرآن أو سنة).
  List<WitnessLink> refutesOf(String ref) {
    final k = refKey(ref);
    return [for (final l in links) if (!l.isConcord && refKey(l.a) == k) l];
  }

  /// المفهوم الذي ورد فيه هذا الشاهد، لعرض سياقه في نافذة الروابط.
  ReligionConcept? conceptOfRef(String ref) {
    final k = refKey(ref);
    for (final c in concepts) {
      if (c.evidences.any((e) => refKey(e.ref) == k) || c.refutations.any((e) => refKey(e.ref) == k)) return c;
    }
    return null;
  }

  List<ReligionConcept> of(String religion) => [for (final c in concepts) if (c.religion == religion) c];

  /// المفاهيم بحسب أبوابها بترتيب ظهورها في الحزمة.
  Map<String, List<ReligionConcept>> byCategory(List<ReligionConcept> list) {
    final out = <String, List<ReligionConcept>>{};
    for (final c in list) {
      out.putIfAbsent(c.category.isEmpty ? 'عام' : c.category, () => []).add(c);
    }
    return out;
  }

  List<ReligionConcept> search(String q) {
    final t = q.trim();
    if (t.isEmpty) return concepts;
    return [
      for (final c in concepts)
        if (c.title.contains(t) ||
            c.summary.contains(t) ||
            c.evidences.any((e) => e.ref.contains(t)) ||
            c.views.any((v) => v.holder.contains(t) || v.source.contains(t)))
          c
    ];
  }

  /// الحزمة المرفقة مع التطبيق، ثم الأحدث من المستودع إن وُجد وأصحّ.
  /// لا يُقبل البعيد إلا إذا كان رقم إصداره أعلى وخلا من الإسقاط، وإلا بقي المرفق.
  static Future<ConceptsPack> load({http.Client? client}) async {
    // الحزمة المرفقة قد تغيب من بناء ما (نقص إعلان في pubspec)؛ فلا يسقط القسم
    // كله: نجرّب المرفق، ثم الشبكة، ثم نُظهر الخطأ فقط إن فشل الاثنان.
    ConceptsPack? local;
    try {
      local = parse(await rootBundle.loadString('assets/concepts.json'));
    } catch (e) {
      quietCatch(e);
    }
    if (local == null) {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse(remoteUrl)).timeout(const Duration(seconds: 12));
      if (client == null) c.close();
      if (r.statusCode == 200) return parse(utf8.decode(r.bodyBytes), origin: 'remote');
      throw Exception('حزمة المفاهيم غير متاحة (المرفق ناقص والشبكة لم تُجب).');
    }
    try {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse(remoteUrl)).timeout(const Duration(seconds: 8));
      if (client == null) c.close();
      if (r.statusCode == 200) {
        final remote = parse(utf8.decode(r.bodyBytes), origin: 'remote');
        if (remote.version > local.version && remote.concepts.isNotEmpty && remote.dropped.isEmpty) return remote;
      }
    } catch (_) {
      // بلا اتصال: يبقى المرفق.
    }
    return local;
  }

  static ConceptsPack parse(String raw, {String origin = 'asset'}) {
    final dropped = <String>[];
    final doc = jsonDecode(raw) as Map<String, dynamic>;
    final version = asInt(doc['version']);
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
        final sref = '${v['source_ref'] ?? ''}'.trim();
        final parsed = sref.isEmpty ? null : parseRef(sref);
        if (sref.isNotEmpty && parsed == null) {
          dropped.add('مصدر رأي غير مفهوم في «${c['title']}»: $holder — $sref');
          continue;
        }
        views.add(ConceptView(holder, '${v['position'] ?? ''}', source, '${v['status'] ?? 'needs_verification'}',
            sourceRef: sref, parsedRef: parsed));
      }

      final refutations = religion == 'islam' ? <ConceptEvidence>[] : readRefs(c['refutations'] as List?, 'نفي');

      list.add(ReligionConcept(
        id: '${c['id']}', religion: religion, category: '${c['category'] ?? ''}', title: '${c['title']}', summary: '${c['summary']}',
        status: '${c['status'] ?? 'needs_work'}',
        evidences: readRefs(c['evidences'] as List?, 'شاهد'),
        views: views, refutations: refutations,
        related: [
          for (final r in (c['related'] as List? ?? const []))
            if ('$r'.trim().isNotEmpty && '$r'.trim() != '${c['id']}') '$r'.trim()
        ],
      ));
    }
    final links = <WitnessLink>[];
    for (final l in (doc['witness_links'] as List? ?? const [])) {
      if (l is! Map) continue;
      final a = '${l['a'] ?? ''}'.trim(), b = '${l['b'] ?? ''}'.trim();
      final kind = '${l['kind'] ?? ''}'.trim();
      final by = '${l['by'] ?? ''}'.trim();
      final pa = parseRef(a), pb = parseRef(b);
      if (a.isEmpty || b.isEmpty || pa == null || pb == null || (kind != 'concord' && kind != 'refute')) {
        dropped.add('رابط شاهد غير مفهوم: $a ↔ $b');
        continue;
      }
      if (kind == 'refute' && by != 'quran' && by != 'sunna') {
        dropped.add('ردّ بلا مصدر إسلامي معروف: $a — $b');
        continue;
      }
      links.add(WitnessLink(
        a: a, b: b, kind: kind, by: by, note: '${l['note'] ?? ''}',
        verified: l['verified'] == true, pa: pa, pb: pb,
      ));
    }
    return ConceptsPack(version, list, dropped, origin: origin, links: links);
  }
}
