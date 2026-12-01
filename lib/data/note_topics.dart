import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'refs.dart' show ParallelsData;

/// Note topics in the page's storage format, so notes made in the app and in the page share topics.
///  - asfar_verse_note_topics_v1: { noteKey: topic }   (the single topic of a note; concept counts read this)
///  - asfar_notes_meta_v45:       { drafts, history, topics: { noteKey: [tags] }, groups }  (multi tags; other fields preserved)
///  - asfar_custom_note_topics_v1: [topic, ...]        (topics the user added)
/// noteKey is "version|book|chapter|verse" (book is the page's 1..66 id), see [noteKey].
class NoteTopics {
  static const topicsKey = 'asfar_verse_note_topics_v1';
  static const metaKey = 'asfar_notes_meta_v45';
  static const customKey = 'asfar_custom_note_topics_v1';

  static String noteKey(String version, int book, int chapter, int verse) => [version, book, chapter, verse].join('|');

  static Future<Map<String, dynamic>> _map(String key) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return {};
    try {
      final d = jsonDecode(raw);
      return d is Map ? Map<String, dynamic>.from(d) : {};
    } catch (_) {
      return {};
    }
  }

  /// The built-in topics (the 30 concept topics) followed by the user's own, no duplicates.
  static Future<List<String>> all() async {
    final out = [...ParallelsData.instance.concepts.keys];
    for (final t in await customTopics()) {
      if (!out.contains(t)) out.add(t);
    }
    return out;
  }

  static Future<List<String>> customTopics() async {
    final raw = (await SharedPreferences.getInstance()).getString(customKey);
    if (raw == null) return [];
    try {
      return [for (final t in jsonDecode(raw) as List) t.toString()];
    } catch (_) {
      return [];
    }
  }

  static Future<void> addCustomTopic(String name) async {
    final n = name.trim();
    if (n.isEmpty) return;
    final l = await customTopics();
    if (l.contains(n) || ParallelsData.instance.concepts.containsKey(n)) return;
    await (await SharedPreferences.getInstance()).setString(customKey, jsonEncode([...l, n]));
  }

  /// Deletes a custom topic from the list, from every note's tags and from the single-topic map.
  static Future<void> deleteCustomTopic(String name) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(customKey, jsonEncode((await customTopics()).where((t) => t != name).toList()));
    final meta = await _map(metaKey);
    final tags = Map<String, dynamic>.from((meta['topics'] as Map?) ?? {});
    for (final k in tags.keys.toList()) {
      tags[k] = [for (final t in tags[k] as List) if (t != name) t];
    }
    meta['topics'] = tags;
    await p.setString(metaKey, jsonEncode(meta));
    final single = await _map(topicsKey)..removeWhere((_, v) => v == name);
    await p.setString(topicsKey, jsonEncode(single));
  }

  /// Tags of a note: the multi list if there is one, else its single topic.
  static Future<List<String>> tags(String noteKey) async {
    final meta = await _map(metaKey);
    final m = (meta['topics'] as Map?)?[noteKey];
    if (m is List) return [for (final t in m) t.toString()];
    final s = (await _map(topicsKey))[noteKey];
    return s is String && s.isNotEmpty ? [s] : [];
  }

  /// Sets the tags of a note. The first tag is also written as the note's single topic, so concept counts see it.
  static Future<void> setTags(String noteKey, List<String> tags) async {
    final p = await SharedPreferences.getInstance();
    final meta = await _map(metaKey);
    final all = Map<String, dynamic>.from((meta['topics'] as Map?) ?? {});
    all[noteKey] = tags;
    meta['topics'] = all;
    meta.putIfAbsent('drafts', () => {});
    meta.putIfAbsent('history', () => {});
    meta.putIfAbsent('groups', () => {});
    await p.setString(metaKey, jsonEncode(meta));
    final single = await _map(topicsKey);
    if (tags.isEmpty) {
      single.remove(noteKey);
    } else {
      single[noteKey] = tags.first;
    }
    await p.setString(topicsKey, jsonEncode(single));
  }

  static Future<void> toggle(String noteKey, String topic) async {
    final t = await tags(noteKey);
    await setTags(noteKey, t.contains(topic) ? [for (final x in t) if (x != topic) x] : [...t, topic]);
  }

  /// Removes everything stored for a deleted note.
  static Future<void> removeNote(String noteKey) async => setTags(noteKey, []).then((_) async {
        final p = await SharedPreferences.getInstance();
        final meta = await _map(metaKey);
        (meta['topics'] as Map?)?.remove(noteKey);
        await p.setString(metaKey, jsonEncode(meta));
      });

  /// Note keys filed under a topic (single topic or any tag), for the notes screen's topic filter.
  static Future<List<String>> noteKeysFor(String topic) async {
    final keys = <String>{};
    (await _map(topicsKey)).forEach((k, v) {
      if (v == topic) keys.add(k);
    });
    final tags = (await _map(metaKey))['topics'];
    if (tags is Map) {
      tags.forEach((k, v) {
        if (v is List && v.contains(topic)) keys.add(k.toString());
      });
    }
    return keys.toList();
  }
}
