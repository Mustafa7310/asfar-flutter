import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'refs.dart';

/// Same keys as the web page, so a backup from the page restores into the app.
const parallelsUserKey = 'asfar_parallels_user_v1';
const conceptsUserKey = 'asfar_concepts_user_v1';
const verseNoteTopicsKey = 'asfar_verse_note_topics_v1';

class ParallelSet {
  final String id, title, topic, note, rel;
  final List<Ref> items;
  final bool curated, edited;
  const ParallelSet({required this.id, required this.title, this.topic = '', this.note = '', this.rel = '', required this.items, this.curated = false, this.edited = false});

  factory ParallelSet.fromJson(Map j, {bool curated = false, bool edited = false}) => ParallelSet(
        id: j['id'].toString(),
        title: (j['title'] ?? '').toString(),
        topic: (j['topic'] ?? '').toString(),
        note: (j['note'] ?? '').toString(),
        rel: (j['rel'] ?? '').toString(),
        items: [for (final x in (j['items'] as List? ?? [])) Ref.fromJson(x as Map)],
        curated: curated,
        edited: edited,
      );

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'topic': topic, 'note': note, 'rel': rel, 'items': [for (final i in items) i.toJson()], 'updated': DateTime.now().millisecondsSinceEpoch};

  String get relLabel => ParallelsData.instance.relations[rel] ?? 'مجموعة خاصة';
}

class ConceptCustom {
  final List<Ref>? anchors;
  final List<(String, String)>? texts;
  const ConceptCustom({this.anchors, this.texts});
  bool get any => anchors != null || texts != null;
}

class ParallelsStore {
  static Future<List<Map<String, dynamic>>> _userRaw() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(parallelsUserKey);
    if (raw == null) return [];
    try {
      return [for (final x in jsonDecode(raw) as List) Map<String, dynamic>.from(x as Map)];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveUser(List<Map<String, dynamic>> l) async => (await SharedPreferences.getInstance()).setString(parallelsUserKey, jsonEncode(l));

  /// Curated sets (with the user's edit laid over them) followed by the user's own sets.
  static Future<List<ParallelSet>> all() async {
    final user = await _userRaw();
    final cur = ParallelsData.instance.sets;
    final ids = {for (final u in user) u['id'].toString()};
    return [
      for (final c in cur)
        if (ids.contains(c['id'])) ParallelSet.fromJson(user.firstWhere((u) => u['id'] == c['id']), curated: true, edited: true) else ParallelSet.fromJson(c, curated: true),
      for (final u in user)
        if (!cur.any((c) => c['id'] == u['id'])) ParallelSet.fromJson(u),
    ];
  }

  static Future<void> save(ParallelSet s) async {
    final l = await _userRaw();
    final at = l.indexWhere((x) => x['id'] == s.id);
    if (at >= 0) {
      l[at] = s.toJson();
    } else {
      l.add(s.toJson());
    }
    await _saveUser(l);
  }

  /// Delete a user set, or restore a curated set to its original.
  static Future<void> remove(String id) async => _saveUser((await _userRaw())..removeWhere((x) => x['id'] == id));

  static String newId() => 'u-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';

  static Future<Map<String, dynamic>> _customRaw() async {
    final raw = (await SharedPreferences.getInstance()).getString(conceptsUserKey);
    if (raw == null) return {};
    try {
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<ConceptCustom> concept(String topic) async {
    final m = (await _customRaw())[topic];
    if (m is! Map) return const ConceptCustom();
    return ConceptCustom(
      anchors: m['anchors'] is List ? [for (final x in m['anchors'] as List) Ref.fromJson(x as Map)] : null,
      texts: m['texts'] is List ? [for (final x in m['texts'] as List) ((x['title'] ?? '').toString(), (x['text'] ?? '').toString())] : null,
    );
  }

  static Future<void> saveConcept(String topic, List<Ref> anchors, List<(String, String)> texts) async {
    final all = await _customRaw();
    all[topic] = {'anchors': [for (final a in anchors) a.toJson()], 'texts': [for (final t in texts) {'title': t.$1, 'text': t.$2}]};
    await (await SharedPreferences.getInstance()).setString(conceptsUserKey, jsonEncode(all));
  }

  static Future<void> resetConcept(String topic) async {
    final all = await _customRaw();
    all.remove(topic);
    await (await SharedPreferences.getInstance()).setString(conceptsUserKey, jsonEncode(all));
  }

  static Future<List<Ref>> anchors(String topic) async => (await concept(topic)).anchors ?? ParallelsData.instance.concepts[topic] ?? [];

  /// Number of notes filed under a topic (web key asfar_verse_note_topics_v1: note id -> topic).
  static Future<int> noteCount(String topic) async {
    final raw = (await SharedPreferences.getInstance()).getString(verseNoteTopicsKey);
    if (raw == null) return 0;
    try {
      return (jsonDecode(raw) as Map).values.where((t) => t == topic).length;
    } catch (_) {
      return 0;
    }
  }

  /// Topic names: the curated concept topics, plus any topic the user used in the notes.
  static Future<List<String>> topics() async {
    final out = [...ParallelsData.instance.concepts.keys];
    final raw = (await SharedPreferences.getInstance()).getString(verseNoteTopicsKey);
    if (raw != null) {
      try {
        for (final t in (jsonDecode(raw) as Map).values) {
          if (t is String && t.isNotEmpty && !out.contains(t)) out.add(t);
        }
      } catch (_) {}
    }
    return out;
  }
}
