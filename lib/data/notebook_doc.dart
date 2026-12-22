import 'dart:convert';
import '../core/num_safe.dart';

String _numStr(double d) => d == d.roundToDouble() ? '${d.round()}' : d.toStringAsFixed(1);

/// نموذج مستند البحث/المقال: يقرأ صفحات HTML المحفوظة (كما يكتبها الموقع) ويحوّلها
/// إلى كتل قابلة للتحرير، ثم يعيدها.
///
/// قاعدة السلامة: كل كتلة قُرئت من صفحة تحفظ نصّها الأصلي في [NbBlock.raw]، وما لم
/// تُحرَّر تُكتب كما هي حرفًا بحرف. فالتحرير لا يُسطّح تنسيقًا لم يمسّه المستخدم،
/// وأي عنصر لا نعرف كيف نحرّره (جدول معقّد، وسائط، كود) يبقى كتلة [NbKind.raw]
/// بنصّها الأصلي دون أي تغيير.
enum NbKind { paragraph, h1, h2, h3, h4, h5, h6, quote, bullet, number, pre, image, table, rule, footnote, raw }

/// نمط داخل السطر: ما يكتبه الموقع في وسوم b/i/u/mark/span style/a.
class NbStyle {
  final bool bold, italic, underline, strike;
  final String? color; // '#rrggbb'
  final String? bg; // تمييز '#rrggbb'
  final String? href;
  final double? size; // px

  const NbStyle({this.bold = false, this.italic = false, this.underline = false, this.strike = false, this.color, this.bg, this.href, this.size});

  static const none = NbStyle();

  bool get isPlain => !bold && !italic && !underline && !strike && color == null && bg == null && href == null && size == null;

  NbStyle copyWith({bool? bold, bool? italic, bool? underline, bool? strike, String? color, String? bg, String? href, double? size, bool clearColor = false, bool clearBg = false, bool clearSize = false, bool clearHref = false}) => NbStyle(
        bold: bold ?? this.bold,
        italic: italic ?? this.italic,
        underline: underline ?? this.underline,
        strike: strike ?? this.strike,
        color: clearColor ? null : (color ?? this.color),
        bg: clearBg ? null : (bg ?? this.bg),
        href: clearHref ? null : (href ?? this.href),
        size: clearSize ? null : (size ?? this.size),
      );

  bool sameAs(NbStyle o) =>
      bold == o.bold && italic == o.italic && underline == o.underline && strike == o.strike && color == o.color && bg == o.bg && href == o.href && size == o.size;

  String get css {
    final b = StringBuffer();
    if (bold) b.write('font-weight:700;');
    if (italic) b.write('font-style:italic;');
    if (underline || strike) {
      b.write('text-decoration:');
      if (underline) b.write('underline');
      if (underline && strike) b.write(' ');
      if (strike) b.write('line-through');
      b.write(';');
    }
    if (color != null) b.write('color:$color;');
    if (bg != null) b.write('background-color:$bg;');
    if (size != null) b.write('font-size:${_numStr(size!)}px;');
    return b.toString();
  }
}

class NbSpan {
  String text;
  NbStyle style;
  NbSpan(this.text, this.style);
}

/// صورة داخل المستند: تُحفظ كما في الموقع (data URL داخل src) مع عرضها وموضعها والتفاف النص.
class NbImage {
  String src;
  String alt;
  double widthPct;
  String align; // right | left | center
  bool wrap;
  NbImage({required this.src, this.alt = '', this.widthPct = 100, this.align = 'right', this.wrap = false});
}

class NbBlock {
  static int _seq = 0;

  /// معرّف ثابت للكتلة يستعمله المحرّر مفتاحًا للحقول فلا تفقد الكتابة موضعها.
  final int uid = _seq++;

  NbKind kind;
  List<NbSpan> spans;

  /// HTML الأصلي لهذه الكتلة كما قُرئ من الصفحة (null للكتل المنشأة في التطبيق).
  String? raw;
  bool dirty;
  bool pageBreak;
  String? align; // right | left | center | justify
  String? dir; // rtl | ltr | auto
  double indent; // مستويات القوائم المتداخلة
  NbImage? image;
  List<List<String>>? rows;
  bool headerRow;
  int listNumber;

  /// عائلة الخط ('' = خط المستند) وتباعد الأسطر داخل الكتلة.
  String font;
  double? lineHeight;
  /// رقم الحاشية في المتن (0 = ليست حاشية).
  int noteNo;

  NbBlock({
    required this.kind,
    List<NbSpan>? spans,
    this.raw,
    this.dirty = false,
    this.pageBreak = false,
    this.align,
    this.dir,
    this.indent = 0,
    this.image,
    this.rows,
    this.headerRow = false,
    this.listNumber = 1,
    this.font = '',
    this.lineHeight,
    this.noteNo = 0,
  }) : spans = spans ?? <NbSpan>[];

  NbBlock.paragraph(List<NbSpan> s, {String? raw, String? align}) : this(kind: NbKind.paragraph, spans: s, raw: raw, align: align);

  String get text => spans.map((s) => s.text).join();

  set text(String t) {
    spans = t.isEmpty ? <NbSpan>[] : <NbSpan>[NbSpan(t, spans.isEmpty ? NbStyle.none : spans.first.style)];
    dirty = true;
  }

  bool get isBlank => text.trim().isEmpty && image == null && rows == null && kind != NbKind.rule;

  /// كتلة قابلة للكتابة داخل المحرّر (نصية).
  bool get isText => kind != NbKind.image && kind != NbKind.table && kind != NbKind.rule && kind != NbKind.raw;

  void touch() => dirty = true;
}

class NbDoc {
  final List<NbBlock> blocks;
  NbDoc(this.blocks);

  static NbDoc empty() => NbDoc([NbBlock.paragraph(<NbSpan>[])]);

  // ---------------------------------------------------------------------------
  // القراءة
  // ---------------------------------------------------------------------------

  static NbDoc parse(List<String> pages) {
    final out = <NbBlock>[];
    for (var i = 0; i < pages.length; i++) {
      final src = pages[i];
      final before = out.length;
      final root = _parseTree(src);
      _walk(root.kids, out, src);
      if (i > 0 && out.length > before) out[before].pageBreak = true;
    }
    if (out.isEmpty) out.add(NbBlock.paragraph(<NbSpan>[]));
    return NbDoc(out);
  }

  // ---------------------------------------------------------------------------
  // الكتابة
  // ---------------------------------------------------------------------------

  /// صفحات HTML كما يحفظها الموقع: مصفوفة نصوص، وفواصل الصفحات اليدوية محفوظة.
  List<String> toPagesHtml() {
    final pages = <String>[];
    final cur = StringBuffer();
    var i = 0;
    while (i < blocks.length) {
      final b = blocks[i];
      if (b.pageBreak && cur.isNotEmpty) {
        pages.add(cur.toString());
        cur.clear();
      }
      if (b.kind == NbKind.bullet || b.kind == NbKind.number) {
        final tag = b.kind == NbKind.bullet ? 'ul' : 'ol';
        cur.write('<$tag>');
        while (i < blocks.length && blocks[i].kind == b.kind) {
          cur.write(_liHtml(blocks[i]));
          i++;
        }
        cur.write('</$tag>');
        continue;
      }
      if (b.kind == NbKind.rule) {
        cur.write('<hr>');
      } else if (b.kind == NbKind.raw) {
        cur.write(b.raw ?? '');
      } else {
        cur.write(_blockHtml(b));
      }
      i++;
    }
    if (cur.isNotEmpty || pages.isEmpty) pages.add(cur.toString());
    return pages;
  }

  /// Markdown مطابق لدالة toMarkdown في الموقع (الألوان والأحجام لا تُضمن في Markdown).
  String toMarkdown() {
    final b = StringBuffer();
    var i = 0;
    while (i < blocks.length) {
      final blk = blocks[i];
      if (blk.kind == NbKind.bullet || blk.kind == NbKind.number) {
        while (i < blocks.length && blocks[i].kind == blk.kind) {
          final item = blocks[i];
          b.write('${'  ' * item.indent.toInt()}- ${_md(item.spans)}\n');
          i++;
        }
        b.write('\n');
        continue;
      }
      switch (blk.kind) {
        case NbKind.h1:
        case NbKind.h2:
        case NbKind.h3:
        case NbKind.h4:
        case NbKind.h5:
        case NbKind.h6:
          final level = (int.tryParse(blk.kind.name.substring(1)) ?? 0);
          b.write('${'#' * level} ${_md(blk.spans)}\n\n');
        case NbKind.quote:
          b.write('${_md(blk.spans).split('\n').map((l) => '> $l').join('\n')}\n\n');
        case NbKind.pre:
          b.write('```\n${blk.text}\n```\n\n');
        case NbKind.image:
          b.write('![${blk.image?.alt ?? 'صورة'}](${blk.image?.src ?? ''})\n\n');
        case NbKind.table:
          final rows = blk.rows ?? const <List<String>>[];
          if (rows.isNotEmpty) {
            for (var r = 0; r < rows.length; r++) {
              b.write('| ${rows[r].map((c) => c.replaceAll('|', r'\|').replaceAll('\n', ' ')).join(' | ')} |\n');
              if (r == 0) b.write('| ${rows.first.map((_) => '---').join(' | ')} |\n');
            }
            b.write('\n');
          }
        case NbKind.rule:
          b.write('---\n\n');
        default:
          final t = _md(blk.spans).trim();
          if (t.isNotEmpty) b.write('$t\n\n');
      }
      i++;
    }
    return b.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// نصّ خالص للمعاينة والبحث.
  String plainText() => blocks.where((b) => b.isText).map((b) => b.text).join('\n\n').trim();

  // ---------------------------------------------------------------------------
  // HTML للكتل
  // ---------------------------------------------------------------------------

  static String _blockHtml(NbBlock b) {
    if (!b.dirty && b.raw != null && b.raw!.isNotEmpty) return b.raw!;
    if (b.kind == NbKind.image) {
      final im = b.image;
      if (im == null) return '';
      final st = StringBuffer('max-width:100%;width:${_num(im.widthPct)}%;height:auto');
      if (im.wrap && im.align != 'center') st.write(';float:${im.align == 'left' ? 'left' : 'right'}');
      final al = im.align == 'center' ? ' style="text-align:center"' : '';
      return '<p$al><img src="${_escAttr(im.src)}" alt="${_escAttr(im.alt)}" data-align45="${im.align}" data-wrap45="${im.wrap ? 'wrap' : 'inline'}" style="$st"></p>';
    }
    final inner = _spansHtml(b.spans);
    final tag = switch (b.kind) {
      NbKind.h1 => 'h1',
      NbKind.h2 => 'h2',
      NbKind.h3 => 'h3',
      NbKind.h4 => 'h4',
      NbKind.h5 => 'h5',
      NbKind.h6 => 'h6',
      NbKind.pre => 'pre',
      _ => 'p',
    };
    final dir = b.dir == null || b.dir == 'auto' ? '' : ' dir="${b.dir}"';
    final css = StringBuffer();
    if (b.align != null) css.write('text-align:${b.align};');
    if (b.font.isNotEmpty) css.write('font-family:${b.font};');
    if (b.lineHeight != null) css.write('line-height:${_numStr(b.lineHeight!)};');
    final al = css.isEmpty ? '' : ' style="$css"';
    if (b.kind == NbKind.footnote) {
      return '<p$dir$al class="nb-note" id="nb-note-${b.noteNo}"><sup>${b.noteNo}</sup> $inner</p>';
    }
    if (b.kind == NbKind.quote) return '<blockquote><p$dir$al>$inner</p></blockquote>';
    if (inner.isEmpty) return '<$tag$dir$al><br></$tag>';
    return '<$tag$dir$al>$inner</$tag>';
  }

  static String _liHtml(NbBlock b) {
    if (!b.dirty && b.raw != null && b.raw!.isNotEmpty) return b.raw!;
    final inner = _spansHtml(b.spans);
    return '<li>${inner.isEmpty ? '<br>' : inner}</li>';
  }

  static String _spansHtml(List<NbSpan> spans) {
    final b = StringBuffer();
    for (final s in spans) {
      if (s.text.isEmpty) continue;
      final t = _esc(s.text).replaceAll('\n', '<br>');
      if (s.style.isPlain) {
        b.write(t);
      } else if (s.style.href != null && s.style.css.isEmpty) {
        b.write('<a href="${_escAttr(s.style.href!)}">$t</a>');
      } else {
        b.write('<span style="${s.style.css}">$t</span>');
      }
    }
    return b.toString();
  }

  static String _md(List<NbSpan> spans) {
    final b = StringBuffer();
    for (final s in spans) {
      var t = s.text;
      if (t.isEmpty) continue;
      if (s.style.bold) t = '**$t**';
      if (s.style.italic) t = '*$t*';
      if (s.style.href != null) t = '[$t](${s.style.href})';
      b.write(t);
    }
    return b.toString();
  }

  static String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  static String _escAttr(String s) => _esc(s).replaceAll('"', '&quot;');
  static String _num(double d) => d == d.roundToDouble() ? '${d.round()}' : d.toStringAsFixed(1);

  // ---------------------------------------------------------------------------
  // شجرة HTML
  // ---------------------------------------------------------------------------

  static const _void = {'br', 'img', 'hr', 'input', 'meta', 'link', 'source', 'col', 'wbr', 'area', 'base', 'embed', 'param', 'track'};

  static const _inlineTags = {
    'b', 'strong', 'i', 'em', 'u', 'mark', 'span', 'a', 'font', 'sup', 'sub', 'small', 'big', 'code', 's', 'strike', 'del', 'ins',
    'label', 'br', 'img', 'wbr', 'q', 'cite', 'abbr', 'time', 'bdi', 'bdo', 'ruby', 'rt', 'rp', 'var', 'kbd', 'samp', 'tt', 'nobr'
  };

  static const _blockTags = {
    'p', 'div', 'section', 'article', 'header', 'footer', 'main', 'aside', 'figure', 'figcaption', 'blockquote', 'ul', 'ol', 'li',
    'table', 'thead', 'tbody', 'tfoot', 'tr', 'td', 'th', 'pre', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr', 'dl', 'dt', 'dd',
    'address', 'fieldset', 'form', 'nav', 'details', 'summary', 'center', 'video', 'audio', 'iframe', 'canvas', 'svg', 'object', 'caption'
  };

  static _N _parseTree(String html) {
    final root = _N(tag: '#root');
    final stack = <_N>[root];
    var i = 0;
    while (i < html.length) {
      final lt = html.indexOf('<', i);
      if (lt < 0) {
        _addText(stack.last, html.substring(i), i, html.length);
        break;
      }
      if (lt > i) _addText(stack.last, html.substring(i, lt), i, lt);
      if (html.startsWith('<!--', lt)) {
        final e = html.indexOf('-->', lt + 4);
        i = e < 0 ? html.length : e + 3;
        continue;
      }
      if (html.startsWith('<!', lt) || html.startsWith('<?', lt)) {
        final e = html.indexOf('>', lt);
        i = e < 0 ? html.length : e + 1;
        continue;
      }
      final gt = html.indexOf('>', lt);
      if (gt < 0) {
        _addText(stack.last, html.substring(lt), lt, html.length);
        break;
      }
      final rawTag = html.substring(lt + 1, gt);
      final closing = rawTag.startsWith('/');
      final selfClose = rawTag.endsWith('/');
      var body = rawTag;
      if (closing) body = body.substring(1);
      if (selfClose) body = body.substring(0, body.length - 1);
      final sp = body.indexOf(RegExp(r'\s'));
      final name = (sp < 0 ? body : body.substring(0, sp)).trim().toLowerCase();
      if (name.isEmpty) {
        i = gt + 1;
        continue;
      }
      if (closing) {
        for (var k = stack.length - 1; k > 0; k--) {
          if (stack[k].tag == name) {
            for (var j = stack.length - 1; j >= k; j--) {
              stack[j].end = gt + 1;
            }
            stack.removeRange(k, stack.length);
            break;
          }
        }
        i = gt + 1;
        continue;
      }
      final attrs = sp < 0 ? <String, String>{} : _parseAttrs(body.substring(sp + 1));
      final node = _N(tag: name, attrs: attrs)..start = lt;
      stack.last.kids.add(node);
      i = gt + 1;
      if (selfClose || _void.contains(name)) {
        node.end = gt + 1;
      } else {
        stack.add(node);
      }
    }
    for (final n in stack) {
      if (n.end == 0) n.end = html.length;
    }
    return root;
  }

  static void _addText(_N parent, String text, int start, int end) {
    if (text.isEmpty) return;
    parent.kids.add(_N(tag: null, text: text)..start = start..end = end);
  }

  static Map<String, String> _parseAttrs(String s) {
    final out = <String, String>{};
    final re = RegExp(r'''([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*(?:=\s*("([^"]*)"|'([^']*)'|([^\s"'>]+)))?''');
    for (final m in re.allMatches(s)) {
      final k = m[1]!.toLowerCase();
      out[k] = m[3] ?? m[4] ?? m[5] ?? '';
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // تحويل الشجرة إلى كتل
  // ---------------------------------------------------------------------------

  static void _walk(List<_N> nodes, List<NbBlock> out, String src, {double indent = 0, String? align, String? imgRaw}) {
    final pending = <_N>[];
    String? pendingAlign = align;

    void flush() {
      if (pending.isEmpty) return;
      var run = <_N>[];
      void flushRun() {
        if (run.isEmpty) return;
        final spans = _merge(_inline(run, NbStyle.none));
        if (spans.any((s) => s.text.trim().isNotEmpty)) {
          out.add(NbBlock(kind: NbKind.paragraph, spans: spans, align: pendingAlign));
        }
        run = <_N>[];
      }

      for (final n in pending) {
        if (n.tag == 'img') {
          flushRun();
          out.add(_imageBlock(n, align: pendingAlign, raw: imgRaw));
        } else {
          run.add(n);
        }
      }
      flushRun();
      pending.clear();
      pendingAlign = null;
    }

    for (final n in nodes) {
      final tag = n.tag;
      if (tag == null || _inlineTags.contains(tag)) {
        pending.add(n);
        continue;
      }
      flush();
      final raw = n.end > n.start ? src.substring(n.start, n.end) : null;
      switch (tag) {
        case 'p':
        case 'div':
        case 'section':
        case 'article':
        case 'header':
        case 'footer':
        case 'main':
        case 'aside':
        case 'figure':
        case 'figcaption':
        case 'address':
        case 'center':
        case 'nav':
          if (n.kids.any((k) => k.tag == 'img')) {
            final onlyImg = n.kids.every((k) => k.tag == 'img' || (k.tag == null && k.text.trim().isEmpty));
            _walk(n.kids, out, src, indent: indent, align: _alignOf(n.attrs), imgRaw: onlyImg ? raw : null);
          } else if (_hasBlock(n.kids)) {
            _walk(n.kids, out, src, indent: indent);
          } else {
            final spans = _merge(_inline(n.kids, NbStyle.none));
            final blk = NbBlock(kind: NbKind.paragraph, spans: spans, raw: raw, align: _alignOf(n.attrs), dir: n.attrs['dir']);
            if (!blk.isBlank || (raw != null && raw.contains('<br'))) out.add(blk);
          }
        case 'h1':
        case 'h2':
        case 'h3':
        case 'h4':
        case 'h5':
        case 'h6':
          final blk = NbBlock(
            kind: NbKind.values.firstWhere((k) => k.name == tag, orElse: () => NbKind.paragraph),
            spans: _merge(_inline(n.kids, NbStyle.none)),
            raw: raw,
            align: _alignOf(n.attrs),
            dir: n.attrs['dir'],
          );
          if (!blk.isBlank) out.add(blk);
        case 'blockquote':
          final spans = <NbSpan>[];
          for (final k in n.kids) {
            if (k.tag == null) {
              spans.addAll(_inline([k], NbStyle.none));
            } else if (k.tag == 'br') {
              spans.add(NbSpan('\n', NbStyle.none));
            } else {
              if (spans.isNotEmpty) spans.add(NbSpan('\n', NbStyle.none));
              spans.addAll(_inline(k.kids, NbStyle.none));
            }
          }
          final blk = NbBlock(kind: NbKind.quote, spans: _merge(spans), raw: raw, dir: n.attrs['dir']);
          if (!blk.isBlank) out.add(blk);
        case 'ul':
        case 'ol':
          var n2 = 1;
          for (final li in n.kids) {
            if (li.tag != 'li') continue;
            final nested = <_N>[];
            final inlineKids = <_N>[];
            for (final k in li.kids) {
              if (k.tag == 'ul' || k.tag == 'ol') {
                nested.add(k);
              } else {
                inlineKids.add(k);
              }
            }
            final spans = _merge(_inline(inlineKids, NbStyle.none));
            // العناصر المتداخلة تبقى داخل نص العنصر الأب (ونصّه الأصلي محفوظ كما هو).
            for (final nest in nested) {
              for (final sub in nest.kids) {
                if (sub.tag != 'li') continue;
                spans.add(NbSpan('\n    ', NbStyle.none));
                spans.addAll(_merge(_inline(sub.kids, NbStyle.none)));
              }
            }
            out.add(NbBlock(
              kind: tag == 'ol' ? NbKind.number : NbKind.bullet,
              spans: spans,
              raw: li.end > li.start ? src.substring(li.start, li.end) : null,
              indent: indent,
              listNumber: n2++,
              dir: li.attrs['dir'],
            ));
          }
        case 'li':
          out.add(NbBlock(kind: NbKind.bullet, spans: _merge(_inline(n.kids, NbStyle.none)), raw: raw, indent: indent));
        case 'table':
          final rows = <List<String>>[];
          var header = false;
          void rowsOf(_N node) {
            for (final k in node.kids) {
              if (k.tag == 'tr') {
                final cells = <String>[];
                for (final c in k.kids) {
                  if (c.tag == 'td' || c.tag == 'th') {
                    if (c.tag == 'th') header = true;
                    cells.add(_plain(c).trim());
                  }
                }
                if (cells.isNotEmpty) rows.add(cells);
              } else {
                rowsOf(k);
              }
            }
          }

          rowsOf(n);
          out.add(NbBlock(kind: NbKind.table, raw: raw, rows: rows, headerRow: header));
        case 'hr':
          out.add(NbBlock(kind: NbKind.rule, raw: raw));
        case 'pre':
          out.add(NbBlock(kind: NbKind.pre, spans: [NbSpan(_plain(n), NbStyle.none)], raw: raw));
        case 'img':
          out.add(_imageBlock(n, align: null));
        case 'dl':
        case 'dt':
        case 'dd':
        case 'fieldset':
        case 'form':
        case 'details':
        case 'summary':
        case 'video':
        case 'audio':
        case 'iframe':
        case 'canvas':
        case 'svg':
        case 'object':
        case 'caption':
        default:
          // عنصر لا نحوّله إلى نص: يبقى بنصّه الأصلي كما هو ولا يُفقد.
          out.add(NbBlock(kind: NbKind.raw, raw: raw ?? ''));
      }
    }
    flush();
  }

  static bool _hasBlock(List<_N> kids) => kids.any((k) => k.tag != null && _blockTags.contains(k.tag!));

  static NbBlock _imageBlock(_N n, {String? align, String? raw}) {
    final im = NbImage(src: n.attrs['src'] ?? '', alt: n.attrs['alt'] ?? '');
    final style = n.attrs['style'] ?? '';
    final w = RegExp(r'width\s*:\s*([0-9.]+)\s*%').firstMatch(style);
    if (w != null) im.widthPct = (double.tryParse(w[1]!) ?? 100).clamp(5, 100);
    im.align = n.attrs['data-align45'] ?? align ?? 'right';
    im.wrap = n.attrs['data-wrap45'] == 'wrap';
    if (align == null && n.attrs['data-align45'] == null) im.align = 'center';
    return NbBlock(kind: NbKind.image, image: im, raw: raw, dirty: raw == null);
  }

  static String? _alignOf(Map<String, String> attrs) {
    final a = attrs['align'];
    if (a != null && a.isNotEmpty) return a;
    final m = RegExp(r'text-align\s*:\s*(right|left|center|justify)').firstMatch(attrs['style'] ?? '');
    return m?[1];
  }

  static String _plain(_N n) {
    if (n.tag == null) return n.text;
    if (n.tag == 'br') return '\n';
    return n.kids.map(_plain).join();
  }

  static List<NbSpan> _merge(List<NbSpan> spans) {
    final out = <NbSpan>[];
    for (final s in spans) {
      if (s.text.isEmpty) continue;
      if (out.isNotEmpty && out.last.style.sameAs(s.style)) {
        out.last.text += s.text;
      } else {
        out.add(NbSpan(s.text, s.style));
      }
    }
    return out;
  }

  static void _push(List<NbSpan> out, String text, NbStyle st) {
    if (text.isEmpty) return;
    out.add(NbSpan(text, st));
  }

  static List<NbSpan> _inline(List<_N> nodes, NbStyle st) {
    final out = <NbSpan>[];
    for (final n in nodes) {
      final tag = n.tag;
      if (tag == null) {
        _push(out, _unescape(n.text), st);
        continue;
      }
      switch (tag) {
        case 'br':
          _push(out, '\n', st);
        case 'b':
        case 'strong':
          out.addAll(_inline(n.kids, st.copyWith(bold: true)));
        case 'i':
        case 'em':
        case 'cite':
        case 'var':
          out.addAll(_inline(n.kids, st.copyWith(italic: true)));
        case 'u':
        case 'ins':
          out.addAll(_inline(n.kids, st.copyWith(underline: true)));
        case 's':
        case 'strike':
        case 'del':
          out.addAll(_inline(n.kids, st.copyWith(strike: true)));
        case 'mark':
          out.addAll(_inline(n.kids, st.copyWith(bg: '#ffe48a')));
        case 'sup':
        case 'sub':
          out.addAll(_inline(n.kids, st));
        case 'a':
          final token = n.attrs['data-nb-token'];
          if (token != null && token.isNotEmpty) {
            _push(out, token, st);
          } else {
            out.addAll(_inline(n.kids, st.copyWith(href: n.attrs['href'])));
          }
        case 'span':
        case 'font':
          out.addAll(_inline(n.kids, _styleFrom(st, n.attrs)));
        case 'img':
          break; // الصور تُعالج ككتلة في _walk
        default:
          out.addAll(_inline(n.kids, st));
      }
    }
    return out;
  }

  static NbStyle _styleFrom(NbStyle st, Map<String, String> attrs) {
    var s = st;
    final css = attrs['style'] ?? '';
    if (css.isNotEmpty) {
      final w = RegExp(r'font-weight\s*:\s*([a-z0-9]+)').firstMatch(css);
      if (w != null) s = s.copyWith(bold: w[1] == 'bold' || (int.tryParse(w[1]!) ?? 0) >= 600);
      final i = RegExp(r'font-style\s*:\s*(italic|oblique)').firstMatch(css);
      if (i != null) s = s.copyWith(italic: true);
      final td = RegExp(r'text-decoration[^;]*:\s*([^;]+)').firstMatch(css);
      if (td != null) {
        if (td[1]!.contains('underline')) s = s.copyWith(underline: true);
        if (td[1]!.contains('line-through')) s = s.copyWith(strike: true);
      }
      final c = RegExp(r'(?:^|;)\s*color\s*:\s*([^;]+)').firstMatch(css);
      if (c != null && _isColor(c[1]!)) s = s.copyWith(color: _normColor(c[1]!));
      final bg = RegExp(r'background(?:-color)?\s*:\s*([^;]+)').firstMatch(css);
      if (bg != null && _isColor(bg[1]!)) s = s.copyWith(bg: _normColor(bg[1]!));
      final fs = RegExp(r'font-size\s*:\s*([0-9.]+)\s*(px|pt|em|rem|%)?').firstMatch(css);
      if (fs != null) {
        final v = double.tryParse(fs[1]!) ?? 0;
        final unit = fs[2] ?? 'px';
        final px = switch (unit) {
          'pt' => v * 4 / 3,
          'em' || 'rem' => v * 17,
          '%' => v * 17 / 100,
          _ => v,
        };
        if (px >= 8 && px <= 96) s = s.copyWith(size: px);
      }
    }
    final col = attrs['color'];
    if (col != null && _isColor(col)) s = s.copyWith(color: _normColor(col));
    return s;
  }

  static bool _isColor(String v) {
    final t = v.trim().toLowerCase();
    return RegExp(r'^#[0-9a-f]{3}$').hasMatch(t) || RegExp(r'^#[0-9a-f]{6}$').hasMatch(t) || RegExp(r'^rgb').hasMatch(t);
  }

  static String _normColor(String v) {
    var t = v.trim().toLowerCase();
    if (t.startsWith('#')) {
      if (t.length == 4) t = '#${t[1]}${t[1]}${t[2]}${t[2]}${t[3]}${t[3]}';
      return t;
    }
    final m = RegExp(r'rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)').firstMatch(t);
    if (m != null) {
      final r = (int.tryParse(m[1]!) ?? 0).clamp(0, 255), g = (int.tryParse(m[2]!) ?? 0).clamp(0, 255), b = (int.tryParse(m[3]!) ?? 0).clamp(0, 255);
      return '#${r.toRadixString(16).padLeft(2, '0')}${g.toRadixString(16).padLeft(2, '0')}${b.toRadixString(16).padLeft(2, '0')}';
    }
    return t;
  }

  static String _unescape(String s) {
    if (!s.contains('&')) return s;
    return s
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => String.fromCharCode((int.tryParse(m[1]!, radix: 16) ?? 0)))
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode((int.tryParse(m[1]!) ?? 0)))
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
  }
}

class _N {
  final String? tag;
  final Map<String, String> attrs;
  final List<_N> kids = [];
  final String text;
  int start = 0, end = 0;
  _N({this.tag, this.text = '', this.attrs = const {}});
}

/// أدوات مساعدة على قوائم الأنماط (تقطيع وإدراج وحذف) يستعملها المحرّر والعارض.
class NbSpans {
  NbSpans._();

  static int length(List<NbSpan> spans) => spans.fold(0, (a, s) => a + s.text.length);

  static String text(List<NbSpan> spans) => spans.map((s) => s.text).join();

  /// [start, end) من النص مع الحفاظ على الأنماط.
  static List<NbSpan> slice(List<NbSpan> spans, int start, int end) {
    final out = <NbSpan>[];
    var pos = 0;
    for (final s in spans) {
      final s0 = pos, s1 = pos + s.text.length;
      pos = s1;
      if (s1 <= start || s0 >= end) continue;
      final a = (start - s0).clamp(0, s.text.length);
      final b = (end - s0).clamp(0, s.text.length);
      if (b > a) out.add(NbSpan(s.text.substring(a, b), s.style));
    }
    return out;
  }

  /// يطبّق نمطًا على مدى [start, end) (أو نمط الكتابة القادمة عند مدى فارغ).
  static List<NbSpan> apply(List<NbSpan> spans, int start, int end, NbStyle Function(NbStyle) f) {
    if (start >= end) return spans;
    final out = <NbSpan>[];
    var pos = 0;
    for (final s in spans) {
      final s0 = pos, s1 = pos + s.text.length;
      pos = s1;
      if (s1 <= start || s0 >= end) {
        out.add(NbSpan(s.text, s.style));
        continue;
      }
      final a = (start - s0).clamp(0, s.text.length);
      final b = (end - s0).clamp(0, s.text.length);
      if (a > 0) out.add(NbSpan(s.text.substring(0, a), s.style));
      out.add(NbSpan(s.text.substring(a, b), f(s.style)));
      if (b < s.text.length) out.add(NbSpan(s.text.substring(b), s.style));
    }
    return merge(out);
  }

  /// يستبدل مدى نصّي بنصّ جديد بنمط [style].
  static List<NbSpan> replace(List<NbSpan> spans, int start, int end, String withText, NbStyle style) {
    final out = <NbSpan>[...slice(spans, 0, start)];
    if (withText.isNotEmpty) out.add(NbSpan(withText, style));
    out.addAll(slice(spans, end, length(spans)));
    return merge(out);
  }

  /// يطبّع النصّ بعد تعديل خارجي: يحسب الفرق بين القديم والجديد ويحدّث الأنماط.
  static List<NbSpan> syncEdit(List<NbSpan> spans, String oldText, String newText, NbStyle typingStyle) {
    if (oldText == newText) return spans;
    var p = 0;
    final minLen = oldText.length < newText.length ? oldText.length : newText.length;
    while (p < minLen && oldText.codeUnitAt(p) == newText.codeUnitAt(p)) {
      p++;
    }
    var s = 0;
    while (s < minLen - p && oldText.codeUnitAt(oldText.length - 1 - s) == newText.codeUnitAt(newText.length - 1 - s)) {
      s++;
    }
    final removed = oldText.length - s - p;
    final inserted = newText.substring(p, newText.length - s);
    return replace(spans, p, p + removed, inserted, typingStyle);
  }

  static List<NbSpan> merge(List<NbSpan> spans) {
    final out = <NbSpan>[];
    for (final s in spans) {
      if (s.text.isEmpty) continue;
      if (out.isNotEmpty && out.last.style.sameAs(s.style)) {
        out.last.text += s.text;
      } else {
        out.add(NbSpan(s.text, s.style));
      }
    }
    return out;
  }

  static NbStyle styleAt(List<NbSpan> spans, int offset) {
    var pos = 0;
    for (final s in spans) {
      pos += s.text.length;
      if (offset <= pos) return s.style;
    }
    return spans.isEmpty ? NbStyle.none : spans.last.style;
  }

  static String toJson(List<NbSpan> spans) => jsonEncode([for (final s in spans) {'t': s.text, 's': _styleJson(s.style)}]);

  static Map<String, dynamic> _styleJson(NbStyle s) => {
        if (s.bold) 'b': 1,
        if (s.italic) 'i': 1,
        if (s.underline) 'u': 1,
        if (s.strike) 'x': 1,
        if (s.color != null) 'c': s.color,
        if (s.bg != null) 'g': s.bg,
        if (s.size != null) 'z': s.size,
        if (s.href != null) 'h': s.href,
      };

  static List<NbSpan> fromJson(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! List) return <NbSpan>[];
      return [
        for (final e in j)
          if (e is Map && e['t'] is String)
            NbSpan(e['t'] as String, NbStyle(
              bold: e['b'] == 1,
              italic: e['i'] == 1,
              underline: e['u'] == 1,
              strike: e['x'] == 1,
              color: e['c'] as String?,
              bg: e['g'] as String?,
              size: asNumOrNull(e['z'])?.toDouble(),
              href: e['h'] as String?,
            ))
      ];
    } catch (_) {
      return <NbSpan>[];
    }
  }
}
