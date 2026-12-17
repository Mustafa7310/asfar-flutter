import '../core/num_safe.dart';

// Pure parsing for Sefaria data (no Flutter imports, so it can be tested with the plain Dart VM).

/// One readable leaf of a work: a simple work has one leaf, a complex one (Tanya, Mishnah Berurah) has many.
class JLeaf {
  final String ref; // Sefaria ref without a section, e.g. "Berakhot" or "Tanya, Part III; Iggeret HaTeshuvah"
  final String label; // title shown in the leaf picker
  final int depth;
  final List<String> address; // addressTypes
  final int? count; // number of top-level sections, null when Sefaria gives no lengths
  const JLeaf(this.ref, this.label, this.depth, this.address, this.count);

  bool get talmud => address.isNotEmpty && address.first == 'Talmud';

  /// Section ref suffix for top-level section index i (0-based).
  String sectionRef(int i) {
    if (depth <= 1) return ref;
    return '$ref ${sectionLabel(i)}';
  }

  String sectionLabel(int i) {
    if (talmud) return '${i ~/ 2 + 1}${i % 2 == 0 ? 'a' : 'b'}';
    return '${i + 1}';
  }

  /// First index to show (Talmud sheets start at 2a).
  int get firstIndex => talmud ? 2 : 0;
}

List<JLeaf> parseLeaves(Map<String, dynamic> index) {
  final schema = index['schema'] as Map<String, dynamic>;
  final out = <JLeaf>[];
  void walk(Map<String, dynamic> n, String ref, String label, bool top) {
    final nodes = n['nodes'];
    if (nodes is List && nodes.isNotEmpty) {
      for (final c in nodes) {
        final m = c as Map<String, dynamic>;
        final isDefault = m['default'] == true || (m['title'] ?? '') == '';
        final t = _primaryTitle(m);
        walk(m, isDefault ? ref : '$ref, $t', isDefault ? label : (top ? t : '$label، $t'), false);
      }
      return;
    }
    final depth = asNumOrNull(n['depth'])?.toInt() ?? 1;
    final lengths = n['lengths'];
    final count = depth >= 2 && lengths is List && lengths.isNotEmpty ? asInt(lengths.first) : null;
    out.add(JLeaf(ref, label, depth, [for (final a in (n['addressTypes'] as List? ?? [])) '$a'], count));
  }

  final title = '${schema['title'] ?? index['title']}';
  walk(schema, title, title, true);
  return out;
}

String _primaryTitle(Map<String, dynamic> m) {
  final ts = m['titles'];
  if (ts is List) {
    for (final t in ts) {
      if (t is Map && t['primary'] == true && t['lang'] == 'en') return '${t['text']}';
    }
  }
  return '${m['title'] ?? m['key'] ?? ''}';
}

class JVersion {
  final String lang, familyName, title, license, source, direction;
  final bool isSource;
  const JVersion(this.lang, this.familyName, this.title, this.license, this.source, this.direction, this.isSource);
  String get key => '$lang|$title';
}

List<JVersion> parseVersions(dynamic j) {
  final out = <JVersion>[];
  if (j is! List) return out;
  for (final v in j) {
    if (v is! Map) continue;
    final title = '${v['versionTitle'] ?? ''}';
    if (title.isEmpty) continue;
    out.add(JVersion('${v['language'] ?? 'he'}', '${v['languageFamilyName'] ?? ''}', title, '${v['license'] ?? ''}', '${v['versionSource'] ?? ''}',
        '${v['direction'] ?? 'ltr'}', v['isSource'] == true));
  }
  // Hebrew source first, then other Hebrew, then English, then the rest.
  int rank(JVersion v) => v.isSource ? 0 : v.lang == 'he' ? 1 : v.lang == 'en' ? 2 : 3;
  out.sort((a, b) => rank(a).compareTo(rank(b)));
  return out;
}

class JSeg {
  final String n; // label such as "3" or "2.5"
  final String text;
  const JSeg(this.n, this.text);
}

final _fnA = RegExp(r'<sup[^>]*class="footnote-marker"[^>]*>.*?</sup>\s*<i[^>]*class="footnote"[^>]*>.*?</i>', dotAll: true);
final _fnB = RegExp(r'<i[^>]*class="footnote"[^>]*>.*?</i>', dotAll: true);
final _br = RegExp(r'<br\s*/?>', caseSensitive: false);
final _tag = RegExp(r'<[^>]+>');

String cleanSefaria(String s) {
  var t = s.replaceAll(_fnA, '').replaceAll(_fnB, '').replaceAll(_br, '\n').replaceAll(_tag, '');
  t = t
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&thinsp;', '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
  return t.replaceAll(RegExp(r'[ \t]+'), ' ').trim();
}

/// Flattens the nested arrays Sefaria returns for one section into numbered segments.
/// A string is one segment; a list of strings numbers them; deeper lists get "a.b" labels.
List<JSeg> flattenSection(dynamic text) {
  final out = <JSeg>[];
  void walk(dynamic v, List<int> path) {
    if (v is String) {
      final c = cleanSefaria(v);
      if (c.isNotEmpty) out.add(JSeg(path.isEmpty ? '' : path.join('.'), c));
    } else if (v is List) {
      for (var i = 0; i < v.length; i++) {
        walk(v[i], [...path, i + 1]);
      }
    } else if (v is Map) {
      for (final e in v.values) {
        walk(e, path);
      }
    }
  }

  walk(text, []);
  return out;
}

/// Pulls the text of a v3 response's first version.
dynamic v3Text(dynamic j) {
  if (j is Map) {
    final vs = j['versions'];
    if (vs is List && vs.isNotEmpty && vs.first is Map) return (vs.first as Map)['text'];
  }
  return null;
}
