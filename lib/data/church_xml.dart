import 'dart:convert';
import 'church_entities.dart';

/// Small tolerant XML/HTML tree used to turn the church sources (ThML, TEI, HTML) into paragraphs.
class XNode {
  final String tag;
  final Map<String, String> attrs;
  final List<Object> kids = [];
  XNode? parent;
  XNode(this.tag, this.attrs);

  Iterable<XNode> get children sync* {
    for (final k in kids) {
      if (k is XNode) yield k;
    }
  }

  String? attr(String n) => attrs[n];

  String get text {
    final b = StringBuffer();
    void walk(XNode n) {
      for (final k in n.kids) {
        if (k is String) {
          b.write(k);
        } else if (k is XNode) {
          walk(k);
        }
      }
    }
    walk(this);
    return b.toString();
  }

  Iterable<XNode> descendants() sync* {
    for (final c in children) {
      yield c;
      yield* c.descendants();
    }
  }
}

const _voidTags = {'br', 'hr', 'img', 'meta', 'link', 'input', 'col', 'area', 'base', 'wbr', 'source', 'track', 'embed', 'param'};
const _named = {
  'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", 'nbsp': '\u00a0', 'mdash': '\u2014', 'ndash': '\u2013',
  'lsquo': '\u2018', 'rsquo': '\u2019', 'ldquo': '\u201c', 'rdquo': '\u201d', 'hellip': '\u2026', 'copy': '\u00a9',
  'eacute': 'é', 'egrave': 'è', 'agrave': 'à', 'aacute': 'á', 'uuml': 'ü', 'ouml': 'ö', 'auml': 'ä', 'iuml': 'ï', 'ccedil': 'ç',
};
final _ent = RegExp(r'&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]*);');
final _attr = RegExp(r'''([^\s=/>]+)(?:\s*=\s*("[^"]*"|'[^']*'|[^\s>]+))?''');

String decodeEntities(String s) {
  if (!s.contains('&')) return s;
  return s.replaceAllMapped(_ent, (m) {
    final g = m.group(1)!;
    if (g.startsWith('#x')) return String.fromCharCode(int.tryParse(g.substring(2), radix: 16) ?? 0xFFFD);
    if (g.startsWith('#')) return String.fromCharCode(int.tryParse(g.substring(1)) ?? 0xFFFD);
    final c = htmlEntities[g];
    return _named[g] ?? (c != null ? String.fromCharCode(c) : m.group(0)!);
  });
}

String _local(String n, bool html) {
  final i = n.indexOf(':');
  final l = i >= 0 ? n.substring(i + 1) : n;
  return html ? l.toLowerCase() : l;
}

/// Parses [s]; returns the root pseudo-node (tag '#root'). Lenient about unclosed or stray tags.
XNode parseMarkup(String s, {bool html = false}) {
  final root = XNode('#root', {});
  var cur = root;
  var i = 0;
  final n = s.length;
  void text(String t) {
    if (t.isEmpty) return;
    cur.kids.add(decodeEntities(t));
  }
  while (i < n) {
    final lt = s.indexOf('<', i);
    if (lt < 0) {
      text(s.substring(i));
      break;
    }
    if (lt > i) text(s.substring(i, lt));
    if (s.startsWith('<!--', lt)) {
      final e = s.indexOf('-->', lt + 4);
      i = e < 0 ? n : e + 3;
      continue;
    }
    if (s.startsWith('<![CDATA[', lt)) {
      final e = s.indexOf(']]>', lt + 9);
      cur.kids.add(s.substring(lt + 9, e < 0 ? n : e));
      i = e < 0 ? n : e + 3;
      continue;
    }
    if (s.startsWith('<?', lt)) {
      final e = s.indexOf('?>', lt + 2);
      i = e < 0 ? n : e + 2;
      continue;
    }
    if (s.startsWith('<!', lt)) {
      // DOCTYPE, possibly with an internal subset in brackets.
      var j = lt + 2, depth = 0;
      while (j < n) {
        final c = s.codeUnitAt(j);
        if (c == 0x5B) depth++;
        if (c == 0x5D) depth--;
        if (c == 0x3E && depth <= 0) break;
        j++;
      }
      i = j + 1;
      continue;
    }
    // find the end of the tag, honouring quotes
    var j = lt + 1;
    int q = 0;
    while (j < n) {
      final c = s.codeUnitAt(j);
      if (q != 0) {
        if (c == q) q = 0;
      } else if (c == 0x22 || c == 0x27) {
        q = c;
      } else if (c == 0x3E) {
        break;
      }
      j++;
    }
    final inner = s.substring(lt + 1, j < n ? j : n);
    i = j + 1;
    if (inner.startsWith('/')) {
      final name = _local(inner.substring(1).trim(), html);
      var p = cur;
      while (p.tag != '#root' && p.tag != name) {
        p = p.parent!;
      }
      if (p.tag == name && p.parent != null) cur = p.parent!;
      continue;
    }
    final selfClose = inner.endsWith('/');
    final body = selfClose ? inner.substring(0, inner.length - 1) : inner;
    final sp = body.indexOf(RegExp(r'\s'));
    final rawName = (sp < 0 ? body : body.substring(0, sp)).trim();
    if (rawName.isEmpty) continue;
    final name = _local(rawName, html);
    final attrs = <String, String>{};
    if (sp >= 0) {
      for (final m in _attr.allMatches(body.substring(sp))) {
        var v = m.group(2) ?? '';
        if (v.length >= 2 && (v.startsWith('"') || v.startsWith("'"))) v = v.substring(1, v.length - 1);
        final an = m.group(1)!;
        attrs[html ? an.toLowerCase() : an] = decodeEntities(v);
      }
    }
    final node = XNode(name, attrs)..parent = cur;
    cur.kids.add(node);
    if (html && (name == 'script' || name == 'style')) {
      final e = s.toLowerCase().indexOf('</$name', i);
      i = e < 0 ? n : e;
      continue;
    }
    if (!selfClose && !(html && _voidTags.contains(name))) cur = node;
  }
  return root;
}

String parseUtf8(List<int> bytes) => utf8.decode(bytes, allowMalformed: true);
