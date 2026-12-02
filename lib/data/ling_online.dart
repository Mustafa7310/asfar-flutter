import 'dart:convert';
import 'package:http/http.dart' as http;

/// Online reader for the analysis packs (same protocol as the web build 0.11.0): small JSON chunks from
/// the Asfar content site instead of downloading a whole pack.
///
/// index.json maps pack id -> {mode, CH, B, shards}:
///  - mode "all":    /<id>/all.json
///  - mode "verses": /<id>/<verseKey>.json (verseKey is the shard name, e.g. a book or surah key)
///  - mode "rows":   keys look like 'i:G0014' (extended Strong's id) or 'w:<normalized word>'; each is hashed (FNV-1a 32 bit) into B buckets; /<id>/i/<bucket>.json maps key -> row ids;
///                   row i lives in /<id>/c/<i ~/ CH>.json at position i % CH.
class LingOnline {
  static const base = 'https://mustafa7310.github.io/asfar-content/api/ling';
  static final _cache = <String, Future<dynamic>>{};
  static http.Client Function() clientFactory = http.Client.new;

  /// Strong's key as the packs index it: no leading zeros after H/G, no trailing letters (H0430A -> H430).
  static String strip(String s) => s.replaceFirstMapped(RegExp(r'^([HG])0+'), (m) => m[1]!).replaceFirst(RegExp(r'[A-Z]+$'), '');

  /// FNV-1a 32 bit over UTF-16 code units (same as the web's charCodeAt loop).
  static int fnv(String s) {
    var h = 2166136261;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 16777619) & 0xFFFFFFFF;
    }
    return h;
  }

  static Future<dynamic> _get(String path) {
    final hit = _cache[path];
    if (hit != null) return hit;
    final f = () async {
      final c = clientFactory();
      try {
        final r = await c.get(Uri.parse('$base$path')).timeout(const Duration(seconds: 30));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        return jsonDecode(utf8.decode(r.bodyBytes));
      } finally {
        c.close();
      }
    }();
    if (_cache.length > 300) _cache.remove(_cache.keys.first);
    _cache[path] = f;
    f.catchError((_) { _cache.remove(path); return null; });
    return f;
  }

  /// Raw body of one verse shard, not kept in the cache (the big per-book position shards are only scanned once
  /// to count occurrences). Null on any failure.
  static Future<String?> fetchShardRaw(String id, String shard) async {
    final c = clientFactory();
    try {
      final r = await c.get(Uri.parse('$base/$id/${Uri.encodeComponent(shard)}.json')).timeout(const Duration(seconds: 60));
      return r.statusCode == 200 ? utf8.decode(r.bodyBytes) : null;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }

  /// Returns the pack's data (all / one verse shard) or, for row packs, `{'rows': [...]}` for the given keys.
  /// Null when the pack is unknown, the keys are missing or the network fails.
  static Future<dynamic> read(String id, {List<String>? keys, String? verse}) async {
    try {
      final idx = await _get('/index.json') as Map<String, dynamic>;
      final m = idx[id] as Map<String, dynamic>?;
      if (m == null) return null;
      final mode = m['mode'];
      if (mode == 'all') return await _get('/$id/all.json');
      if (mode == 'verses') return verse == null ? null : await _get('/$id/${Uri.encodeComponent(verse)}.json');
      if (mode != 'rows' || keys == null || keys.isEmpty) return null;
      final b = m['B'] as int, ch = m['CH'] as int;
      final buckets = {for (final k in keys) fnv(k) % b};
      final parts = await Future.wait([for (final x in buckets) _get('/$id/i/$x.json')]);
      final found = <int>{};
      for (final k in keys) {
        for (final o in parts) {
          for (final i in ((o as Map<String, dynamic>)[k] as List?) ?? const []) { found.add(i as int); }
        }
      }
      final ids = found.toList()..sort();
      final cs = {for (final i in ids) i ~/ ch};
      final chunks = <int, List<dynamic>>{};
      await Future.wait([for (final c in cs) _get('/$id/c/$c.json').then((v) { chunks[c] = v as List<dynamic>; })]);
      return {'rows': [for (final i in ids) chunks[i ~/ ch]![i % ch]]};
    } catch (_) {
      return null;
    }
  }
}
