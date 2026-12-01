import 'church_xml.dart';

/// One paragraph of a church work: type is 'paragraph', 'heading' or 'footnote'.
class ChPara {
  final String id, text, type;
  const ChPara(this.id, this.text, this.type);
  List<String> toJson() => [type == 'heading' ? 'h' : type == 'footnote' ? 'f' : 'p', text, id];
  static ChPara fromJson(List j) => ChPara('${j[2]}', '${j[1]}', j[0] == 'h' ? 'heading' : j[0] == 'f' ? 'footnote' : 'paragraph');
}

final _ws = RegExp(r'\s+');
String _norm(String s) => s.replaceAll(_ws, ' ').trim();
final _h = RegExp(r'^h[1-6]$');

const _apparatusSkip = {'rdg', 'witDetail', 'witStart', 'witEnd'};

/// Port of the page's churchExpansionExtract (ThML or TEI node to paragraphs).
List<ChPara> extractNode(XNode node, String prefix, {bool tei = false, List<String> exclude = const [], bool apparatus = false}) {
  final out = <ChPara>[];
  final blocks = tei ? {'p', 'ab', 'l', 'head', 'item', 'trailer'} : {'p', 'l', 'verse', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
  final skip = {'ThML.head', 'index', 'pb', 'hr', 'script', 'style', 'fw', 'milestone', 'lb', 'cb', 'figure', 'graphic', 'bibl', if (apparatus) ..._apparatusSkip};
  var count = 0;
  bool isSkipped(XNode e) => skip.contains(e.tag) && !(apparatus && e.tag == 'rdg' && e.parent?.attr('type') == 'witnesses');
  void add(String t, String type) {
    t = _norm(t);
    if (t.isNotEmpty) out.add(ChPara('$prefix-b${++count}', t, type));
  }
  String inline(XNode el, List<String> notes) {
    final b = StringBuffer();
    for (final k in el.kids) {
      if (k is String) {
        b.write(k);
      } else if (k is XNode) {
        if (apparatus && k.tag == 'gap') {
          b.write(' […] ');
        } else if (k.tag == 'note') {
          notes.add(_norm(k.text));
          b.write('[${notes.length}]');
        } else if (!isSkipped(k)) {
          b.write(inline(k, notes));
        }
      }
    }
    return b.toString();
  }
  void walk(XNode el) {
    if (isSkipped(el) || exclude.contains(el.attr('id'))) return;
    if (blocks.contains(el.tag)) {
      final notes = <String>[];
      add(inline(el, notes), el.tag == 'head' || _h.hasMatch(el.tag) ? 'heading' : 'paragraph');
      for (var i = 0; i < notes.length; i++) {
        add('[${i + 1}] ${notes[i]}', 'footnote');
      }
      return;
    }
    for (final k in el.kids) {
      if (k is String) {
        if (_norm(k).isNotEmpty) add(k, 'paragraph');
      } else if (k is XNode) {
        walk(k);
      }
    }
  }
  walk(node);
  return out;
}

/// Port of churchExtractBatchNode (ANF/NPNF volume sections, with optional short/long recension).
List<ChPara> extractBatchNode(XNode node, String prefix, int? variant) {
  final out = <ChPara>[];
  final used = <String>{};
  final skip = {'ThML.head', 'index', 'pb', 'hr', 'script', 'style'};
  final blocks = {'p', 'l', 'verse', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
  var fallback = 0;
  void add(XNode el, String text, String type) {
    text = _norm(text);
    if (text.isEmpty) return;
    var id = el.attr('id') ?? '$prefix-block-${++fallback}';
    while (used.contains(id)) {
      id += '-${++fallback}';
    }
    used.add(id);
    out.add(ChPara(id, text, type));
  }
  String inline(XNode el, List<ChPara> notes) {
    final b = StringBuffer();
    for (final k in el.kids) {
      if (k is String) {
        b.write(k);
      } else if (k is XNode) {
        if (k.tag == 'note') {
          final nn = k.attr('n') ?? '${notes.length + 1}';
          notes.add(ChPara(k.attr('id') ?? 'note-$nn', '[$nn] ${_norm(k.text)}', 'footnote'));
          b.write('[$nn]');
        } else if (!skip.contains(k.tag)) {
          b.write(k.tag == 'br' ? '\n' : inline(k, notes));
        }
      }
    }
    return b.toString();
  }
  void walk(XNode el) {
    if (skip.contains(el.tag)) return;
    if (blocks.contains(el.tag)) {
      final notes = <ChPara>[];
      add(el, inline(el, notes), _h.hasMatch(el.tag) ? 'heading' : 'paragraph');
      for (final n in notes) {
        var id = n.id;
        var i = 1;
        while (used.contains(id)) {
          id = '${n.id}-${++i}';
        }
        used.add(id);
        out.add(ChPara(id, n.text, n.type));
      }
      return;
    }
    final paired = variant != null && el.tag.startsWith('div');
    final body = paired ? el.children.where((x) => x.tag == 'p').toList() : <XNode>[];
    for (final c in el.children) {
      if (paired && c.tag == 'p' && body.length == 2 && !identical(c, body[variant])) continue;
      if (variant == 1 && el.attr('id') == 'v.v.x' && c.tag == 'p') {
        add(c, '[Source limitation: the longer-recension conclusion is unavailable in the CCEL XML. The shorter conclusion is not substituted here. The printed edition has a separate longer column on page 78.]', 'heading');
        continue;
      }
      walk(c);
    }
  }
  walk(node);
  return out;
}

/// Port of churchExpansionHTML (plain pages from Historical Christian Faith etc.).
List<ChPara> extractHtml(XNode root, String prefix) {
  XNode? article;
  for (final d in root.descendants()) {
    if (d.tag == 'article' && (d.attr('class') ?? '').split(' ').contains('writing')) {
      article = d;
      break;
    }
  }
  if (article == null) {
    for (final d in root.descendants()) {
      if (d.tag == 'body') {
        article = d;
        break;
      }
    }
  }
  article ??= root;
  const blockTags = {'p', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'blockquote', 'tr', 'hr'};
  final out = <ChPara>[];
  final buf = StringBuffer();
  void flush([String type = 'paragraph']) {
    final t = _norm(buf.toString());
    buf.clear();
    if (t.isNotEmpty) out.add(ChPara('$prefix-b${out.length + 1}', t, type));
  }
  void walk(Object el) {
    if (el is String) {
      buf.write(el);
      return;
    }
    final n = el as XNode;
    if (n.tag == 'script' || n.tag == 'style') return;
    if (n.tag == 'br') {
      flush();
      return;
    }
    final block = blockTags.contains(n.tag);
    if (block) flush();
    for (final k in n.kids) {
      walk(k);
    }
    if (block) flush(_h.hasMatch(n.tag) ? 'heading' : 'paragraph');
  }
  for (final k in article.kids) {
    walk(k);
  }
  flush();
  return out;
}

XNode? _byTag(XNode root, String tag) {
  for (final d in root.descendants()) {
    if (d.tag == tag) return d;
  }
  return null;
}

/// Port of churchNextNode: picks the section of a TEI file that a card covers.
XNode? nextNode(XNode root, Map input) {
  final body = _byTag(root, 'body');
  if (body == null) return null;
  final section = input['sec'];
  if (section == null || section == 'excerpt') return body;
  final sl = input['sl'];
  if (sl != null) {
    final first = body.children.first.children.toList();
    final wrap = XNode('selection', {});
    for (final c in first.skip(sl['start'] as int).take((sl['end'] as int) - (sl['start'] as int))) {
      wrap.kids.add(c);
    }
    return wrap;
  }
  String subtype, number;
  if (section is int) {
    subtype = 'section';
    number = '$section';
  } else if ('$section'.startsWith('letter ')) {
    subtype = 'epistle';
    number = '$section'.split(' ')[1];
  } else if (RegExp(r'^(section|chapter):\d+$').hasMatch('$section')) {
    final p = '$section'.split(':');
    subtype = p[0];
    number = p[1];
  } else {
    return null;
  }
  final nodes = body.descendants().where((x) => x.tag == 'div' && x.attr('subtype') == subtype && x.attr('n') == number).where((x) => section is! int || x.children.any((y) => y.tag == 'head' && y.text.contains('CONCILIUM'))).toList();
  return nodes.length == 1 ? nodes.first : null;
}

/// Port of churchNextCoptic (Coptic Scriptorium: join words, no spaces inside a word).
List<ChPara> extractCoptic(XNode node, String prefix) {
  final out = <ChPara>[];
  final wsAll = RegExp(r'\s+');
  String text(XNode el) {
    if (el.tag == 'w') return el.text.replaceAll(wsAll, '');
    if (el.tag == 'phr') return el.descendants().where((x) => x.tag == 'w').map((w) => w.text.replaceAll(wsAll, '')).join('');
    return el.children.map(text).where((s) => s.isNotEmpty).join(' ');
  }
  void walk(XNode el) {
    if (const {'s', 'phr', 'w'}.contains(el.tag)) {
      final t = text(el);
      if (t.isNotEmpty) out.add(ChPara('$prefix-b${out.length + 1}', t, 'paragraph'));
    } else {
      el.children.forEach(walk);
    }
  }
  walk(node);
  return out;
}

/// Splits paragraphs longer than 50000 characters at word boundaries (page: churchRescueSplit).
List<ChPara> rescueSplit(List<ChPara> ps) {
  final out = <ChPara>[];
  for (final p in ps) {
    if (p.text.length <= 50000) {
      out.add(p);
      continue;
    }
    final chunks = <String>[];
    var buf = <String>[];
    var size = 0;
    for (final w in p.text.split(' ')) {
      if (size + w.length + 1 > 45000 && buf.isNotEmpty) {
        chunks.add(buf.join(' '));
        buf = [];
        size = 0;
      }
      buf.add(w);
      size += w.length + 1;
    }
    if (buf.isNotEmpty) chunks.add(buf.join(' '));
    for (var n = 0; n < chunks.length; n++) {
      out.add(ChPara('${p.id}-segment-${n + 1}', chunks[n], p.type));
    }
  }
  return out;
}

/// Everything one download needs from one source file: runs in an isolate (see church_store.dart).
/// [job]: {kind, src, text (decoded file), inputs (list of the card's inputs that use this file), vol (batch1), nd, rec}.
List<Map<String, dynamic>> extractFile(Map<String, dynamic> job) {
  final kind = job['kind'] as String;
  final text = job['text'] as String;
  final parts = <Map<String, dynamic>>[];
  void put(String id, List<ChPara> ps) => parts.add({'id': id, 'p': [for (final p in ps) p.toJson()]});
  if (kind == 'html') {
    final root = parseMarkup(text, html: true);
    for (final inp in job['inputs'] as List) {
      put(inp['p'], extractHtml(root, inp['p']));
    }
    return parts;
  }
  final root = parseMarkup(text);
  if (kind == 'batch1') {
    final byId = <String, XNode>{};
    for (final d in root.descendants()) {
      final id = d.attr('id');
      if (id != null) byId[id] = d;
    }
    final rec = job['rec'] == true;
    for (final n in job['nd'] as List) {
      final node = byId[n[0]];
      if (node == null || node.attr('title') != n[1]) throw Exception('node mismatch');
      for (final v in rec ? <int?>[0, 1] : <int?>[null]) {
        var ps = extractBatchNode(node, n[0], v);
        var pid = n[0] as String;
        if (v != null) {
          final suf = v == 0 ? '-short' : '-long';
          pid += suf;
          ps = [for (final p in ps) ChPara(p.id + suf, p.text, p.type)];
        }
        put(pid, ps);
      }
    }
    return parts;
  }
  final src = job['src'] as String? ?? '';
  for (final inp in job['inputs'] as List) {
    final pid = inp['p'] as String? ?? 'part-1';
    List<ChPara> ps;
    if (kind == 'tei') {
      XNode? node = _byTag(root, 'body');
      if (node == null) throw Exception('no body');
      if (inp['sec'] != null) {
        node = node.children.first.children.where((x) => x.tag == 'div' && x.attr('n') == '${inp['sec']}').firstOrNull;
      }
      if (node == null) throw Exception('section missing');
      ps = extractNode(node, pid, tei: true, exclude: [...(inp['ex'] ?? const [])]);
    } else if (kind == 'ccel' || kind == 'rescue-ccel') {
      final nid = inp['nd'];
      XNode? node = nid != null ? root.descendants().where((x) => x.attr('id') == nid).firstOrNull : _byTag(root, 'ThML.body');
      if (node == null) throw Exception('node missing');
      ps = extractNode(node, pid, exclude: [...(inp['ex'] ?? const [])]);
    } else if (kind == 'ccel-next') {
      final node = _byTag(root, 'ThML.body');
      if (node == null) throw Exception('node missing');
      ps = extractNode(node, pid);
    } else {
      final node = nextNode(root, inp);
      if (node == null) throw Exception('boundary mismatch');
      ps = src == 'coptic' ? extractCoptic(node, pid) : extractNode(node, pid, tei: true, apparatus: kind == 'pta' || src == 'pta');
      if (kind.startsWith('rescue-')) ps = rescueSplit(ps);
    }
    put(pid, ps);
  }
  return parts;
}

/// Rebuilds a work from a diff recipe over the plain text of HTML pages (page: churchRecipeFetcher).
/// [texts]: decoded HTML of each input in order; [recipe]: [[partId, [[paragraphId, type, runs]]]].
List<Map<String, dynamic>> extractRecipe(List<String> texts, List recipe) {
  final streams = [
    for (final t in texts) extractHtml(parseMarkup(t, html: true), 'recipe').map((p) => p.text).join('\n'),
  ];
  return [
    for (final part in recipe)
      {
        'id': part[0],
        'p': [
          for (final p in part[1] as List)
            ChPara(
              '${p[0]}',
              [
                for (final v in p[2] as List)
                  v is String ? v : streams[v[0] as int].substring(v[1] as int, (v[1] as int) + (v[2] as int)),
              ].join(),
              '${p[1]}',
            ).toJson(),
        ],
      },
  ];
}
