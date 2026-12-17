import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'jewish_parse.dart';
import '../core/num_safe.dart';

const _sefaria = 'https://www.sefaria.org/api';
const _headers = {'Accept': 'application/json'};

class JSaved {
  final String title, lang, versionTitle, family, license, file;
  final int bytes;
  const JSaved(this.title, this.lang, this.versionTitle, this.family, this.license, this.file, this.bytes);
  Map<String, dynamic> toJson() => {'t': title, 'l': lang, 'v': versionTitle, 'f': family, 'c': license, 'file': file, 'b': bytes};
  static JSaved from(Map<String, dynamic> m) =>
      JSaved('${m['t']}', '${m['l']}', '${m['v']}', '${m['f']}', '${m['c']}', '${m['file']}', asInt(m['b']));
}

/// Jewish tradition from Sefaria: versions and structure are read live, sections one at a time (cached in memory);
/// a whole work can be downloaded once and is then read from the device.
class JewishRepo {
  static final _versions = <String, List<JVersion>>{};
  static final _leaves = <String, List<JLeaf>>{};
  static final _sections = <String, dynamic>{};
  static String? _localKey;
  static dynamic _localText;

  static String _enc(String title) => Uri.encodeComponent(title.replaceAll(' ', '_'));

  static Future<dynamic> _getJson(String url, {int tries = 3}) async {
    Object? last;
    for (var a = 0; a < tries; a++) {
      try {
        final r = await http.get(Uri.parse(url), headers: _headers).timeout(const Duration(seconds: 40));
        if (r.statusCode == 404) return null;
        if (r.statusCode == 429 || r.statusCode >= 500) {
          last = Exception('HTTP ${r.statusCode}');
          await Future.delayed(Duration(seconds: 2 * (a + 1)));
          continue;
        }
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        return jsonDecode(utf8.decode(r.bodyBytes));
      } catch (e) {
        last = e;
        if (a < tries - 1) await Future.delayed(Duration(seconds: 2 * (a + 1)));
      }
    }
    throw last ?? Exception('network');
  }

  Future<List<JVersion>> versions(String title) async {
    final c = _versions[title];
    if (c != null) return c;
    final j = await _getJson('$_sefaria/texts/versions/${_enc(title)}');
    return _versions[title] = parseVersions(j);
  }

  Future<List<JLeaf>> leaves(String title) async {
    final c = _leaves[title];
    if (c != null) return c;
    final j = await _getJson('$_sefaria/v2/index/${_enc(title)}');
    if (j is! Map<String, dynamic> || j['schema'] == null) return _leaves[title] = [];
    return _leaves[title] = parseLeaves(j);
  }

  static String _versionParam(JVersion v) {
    final fam = v.familyName.isNotEmpty ? v.familyName : (v.lang == 'he' ? 'hebrew' : v.lang == 'en' ? 'english' : v.lang);
    return '$fam|${Uri.encodeComponent(v.title)}';
  }

  /// Text of one section (online, or from the saved whole work when [saved] is given).
  Future<List<JSeg>> section(JLeaf leaf, int index, JVersion v, {JSaved? saved, String? workTitle}) async {
    if (saved != null && workTitle != null) {
      final all = await _local(saved);
      final dynamic t = leaf.depth <= 1 ? all : (all is List && index < all.length ? all[index] : null);
      return flattenSection(t);
    }
    final ref = leaf.sectionRef(index);
    final key = '$ref#${v.key}';
    if (_sections.containsKey(key)) return flattenSection(_sections[key]);
    final j = await _getJson('$_sefaria/v3/texts/${Uri.encodeComponent(ref)}?version=${_versionParam(v)}&return_format=text_only');
    final t = v3Text(j);
    if (t != null) _sections[key] = t;
    return flattenSection(t);
  }

  static Future<dynamic> _local(JSaved s) async {
    if (_localKey == s.file && _localText != null) return _localText;
    final dir = await getApplicationSupportDirectory();
    final raw = await File('${dir.path}/downloads/${s.file}').readAsString();
    _localText = await compute(jsonDecode, raw);
    _localKey = s.file;
    return _localText;
  }

  // ---- downloads -------------------------------------------------------

  static const _prefKey = 'asfar_jewish_saved';

  static Future<List<JSaved>> saved() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_prefKey);
    if (raw == null) return [];
    return [for (final m in jsonDecode(raw) as List) JSaved.from(m as Map<String, dynamic>)];
  }

  static Future<JSaved?> savedFor(String title, JVersion v) async {
    for (final s in await saved()) {
      if (s.title == title && s.lang == v.lang && s.versionTitle == v.title) return s;
    }
    return null;
  }

  static String fileName(String title, JVersion v) {
    final slug = title.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
    final h = md5.convert(utf8.encode('${v.lang}|${v.title}')).toString().substring(0, 8);
    return 'jewish_${slug}__${v.lang}_$h.json';
  }

  /// Fetches the whole work for one version (Sefaria v3, "text_only"), checks it holds text, then saves it.
  Future<JSaved> download(String title, JVersion v, {void Function(double? f)? onProgress}) async {
    final url = '$_sefaria/v3/texts/${Uri.encodeComponent(title)}?version=${_versionParam(v)}&return_format=text_only';
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(url))..headers.addAll(_headers)).timeout(const Duration(seconds: 90));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final total = res.contentLength ?? 0;
      final buf = BytesBuilder(copy: false);
      var got = 0;
      await for (final c in res.stream.timeout(const Duration(seconds: 60))) {
        buf.add(c);
        got += c.length;
        onProgress?.call(total > 0 ? got / total : null);
      }
      final j = jsonDecode(utf8.decode(buf.takeBytes()));
      final t = v3Text(j);
      if (t == null || flattenSection(t).isEmpty) throw Exception('empty');
      final dir = await getApplicationSupportDirectory();
      final name = fileName(title, v);
      final f = File('${dir.path}/downloads/$name');
      await f.parent.create(recursive: true);
      final body = jsonEncode(t);
      await f.writeAsString(body);
      final rec = JSaved(title, v.lang, v.title, v.familyName, v.license, name, utf8.encode(body).length);
      final all = await saved();
      all.removeWhere((s) => s.file == name);
      all.add(rec);
      final p = await SharedPreferences.getInstance();
      await p.setString(_prefKey, jsonEncode([for (final s in all) s.toJson()]));
      return rec;
    } finally {
      client.close();
    }
  }

  static Future<void> delete(JSaved s) async {
    final dir = await getApplicationSupportDirectory();
    final f = File('${dir.path}/downloads/${s.file}');
    if (await f.exists()) await f.delete();
    final all = await saved();
    all.removeWhere((x) => x.file == s.file);
    final p = await SharedPreferences.getInstance();
    await p.setString(_prefKey, jsonEncode([for (final x in all) x.toJson()]));
    if (_localKey == s.file) { _localKey = null; _localText = null; }
  }
}
