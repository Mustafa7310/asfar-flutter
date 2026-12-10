// Pure parsing for the Aquifer / SWORD "HTML item" commentaries (same rules as the page's parseAquiferReference and safeCommentaryHtml).

class HItem {
  final int fromCh, fromV, toCh, toV;
  final String title, html;
  const HItem(this.fromCh, this.fromV, this.toCh, this.toV, this.title, this.html);
}

class HBook {
  final String intro; // HTML
  final Map<int, List<HItem>> chapters;
  const HBook(this.intro, this.chapters);
  int get maxChapter => chapters.keys.fold(0, (a, b) => a > b ? a : b);
}

final _ref = RegExp(r'^(\d{2})(\d{3})(\d{3})(?:-(\d{2})(\d{3})(\d{3}))?$');

/// "BBCCCVVV" or "BBCCCVVV-BBCCCVVV" -> (book, ch, v, book, ch, v), or null.
(int, int, int, int, int, int)? parseAquiferReference(String value) {
  final m = _ref.firstMatch(value.trim());
  if (m == null) return null;
  int g(int i) => (int.tryParse(m.group(i)!) ?? 0);
  final b1 = g(1), c1 = g(2), v1 = g(3);
  final b2 = m.group(4) == null ? b1 : g(4), c2 = m.group(5) == null ? c1 : g(5), v2 = m.group(6) == null ? v1 : g(6);
  if (b1 == 0 || c1 == 0 || v1 == 0 || b2 == 0 || c2 == 0 || v2 == 0) return null;
  return (b1, c1, v1, b2, c2, v2);
}

/// [rows] is the decoded JSON array of a book file. Items without a usable reference become the book introduction.
HBook parseHtmlBook(List<dynamic> rows, int bookNo) {
  final intro = StringBuffer();
  final ch = <int, List<HItem>>{};
  for (final r in rows) {
    if (r is! Map) continue;
    final html = '${r['content'] ?? ''}';
    final ref = parseAquiferReference('${r['index_reference'] ?? ''}');
    if (ref == null) {
      if (intro.isNotEmpty) intro.write('<br>');
      intro.write(html);
      continue;
    }
    if (ref.$1 != bookNo || ref.$4 != bookNo) continue;
    ch.putIfAbsent(ref.$2, () => []).add(HItem(ref.$2, ref.$3, ref.$5, ref.$6, '${r['title'] ?? ''}', html));
  }
  for (final l in ch.values) {
    l.sort((a, b) => a.fromV.compareTo(b.fromV));
  }
  return HBook(intro.toString(), ch);
}

class HRun {
  final String text;
  final bool bold, italic;
  const HRun(this.text, this.bold, this.italic);
}

final _tagRe = RegExp(r'<(/?)([a-zA-Z0-9]+)[^>]*?(/?)>');
const _blockTags = {'p', 'br', 'li', 'ul', 'ol', 'blockquote', 'div', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'tr', 'table'};
const _dropTags = {'script', 'style', 'iframe', 'object', 'embed', 'svg', 'math', 'template'};

String _entities(String s) => s
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode((int.tryParse(m.group(1)!) ?? 0)))
    .replaceAll('&amp;', '&');

/// HTML to paragraphs of styled runs. Keeps bold and italic, turns list items into bullets, drops scripts and unknown tags.
List<List<HRun>> htmlParagraphs(String html) {
  final out = <List<HRun>>[];
  var cur = <HRun>[];
  var bold = 0, italic = 0, drop = 0;
  void flush() {
    while (cur.isNotEmpty && cur.last.text.trim().isEmpty) {
      cur.removeLast();
    }
    if (cur.isNotEmpty) out.add(cur);
    cur = <HRun>[];
  }

  void add(String t) {
    if (drop > 0) return;
    final x = _entities(t).replaceAll(RegExp(r'\s+'), ' ');
    if (x.isEmpty) return;
    if (cur.isEmpty && x.trim().isEmpty) return;
    cur.add(HRun(cur.isEmpty ? x.trimLeft() : x, bold > 0, italic > 0));
  }

  var pos = 0;
  for (final m in _tagRe.allMatches(html)) {
    add(html.substring(pos, m.start));
    pos = m.end;
    final closing = m.group(1) == '/';
    final tag = m.group(2)!.toLowerCase();
    if (_dropTags.contains(tag)) { drop += closing ? (drop > 0 ? -1 : 0) : (m.group(3) == '/' ? 0 : 1); continue; }
    if (tag == 'b' || tag == 'strong') { bold += closing ? (bold > 0 ? -1 : 0) : 1; continue; }
    if (tag == 'i' || tag == 'em') { italic += closing ? (italic > 0 ? -1 : 0) : 1; continue; }
    if (_blockTags.contains(tag)) {
      flush();
      if (tag == 'li' && !closing) cur.add(const HRun('• ', false, false));
    }
  }
  add(html.substring(pos));
  flush();
  return out;
}
