import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/at_insert.dart';
import '../data/notebook_doc.dart';

/// صفحة بحث A4 كما في الموقع: 794×1123 بكسل منطقيًا، هوامش 66/65، ونص بقياس 17.
/// كل شيء مرسوم على لوحة واحدة، فتكون معاينة الشاشة وملف PDF من تخطيط واحد.
class NbPageTheme {
  final Color bg, text, muted, rule;
  final String? bodyFont, headingFont;
  final double base;
  final bool print;

  const NbPageTheme({
    required this.bg,
    required this.text,
    required this.muted,
    required this.rule,
    this.bodyFont,
    this.headingFont,
    this.base = 17,
    this.print = false,
  });

  static const double pageW = 794;
  static const double pageH = 1123;
  static const double padX = 65;
  static const double padTop = 66;
  static const double padBottom = 66;
  static const double pageNumberBand = 26;

  double get contentW => NbPageTheme.pageW - NbPageTheme.padX * 2;
  double get contentTop => NbPageTheme.padTop;
  double get contentBottom => NbPageTheme.pageH - NbPageTheme.padBottom - NbPageTheme.pageNumberBand;

  NbPageTheme copyWith({Color? bg, Color? text, Color? muted, Color? rule, String? bodyFont, String? headingFont, double? base, bool? print}) => NbPageTheme(
        bg: bg ?? this.bg,
        text: text ?? this.text,
        muted: muted ?? this.muted,
        rule: rule ?? this.rule,
        bodyFont: bodyFont ?? this.bodyFont,
        headingFont: headingFont ?? this.headingFont,
        base: base ?? this.base,
        print: print ?? this.print,
      );
}

/// صورة مُفكَّكة مشتركة بين الصفحات (تُفكّ مرة واحدة وتُعاد للوحة).
class NbImages {
  NbImages._();

  static final Map<String, ui.Image> _done = {};
  static final Map<String, Future<void>> _busy = {};
  static final Map<String, bool> _failed = {};
  static final ValueNotifier<int> changed = ValueNotifier<int>(0);

  static bool isPlaceholder(String src) => src.startsWith('asfar-img:');

  static ui.Image? get(String src) => _done[src];

  static bool failed(String src) => _failed[src] == true;

  static void clear() {
    for (final i in _done.values) {
      i.dispose();
    }
    _done.clear();
    _busy.clear();
    _failed.clear();
  }

  static Future<void> ensure(String src) {
    if (_done.containsKey(src) || _failed.containsKey(src) || isPlaceholder(src)) return Future<void>.value();
    final running = _busy[src];
    if (running != null) return running;
    final f = _load(src);
    _busy[src] = f;
    return f;
  }

  static Future<void> _load(String src) async {
    try {
      Uint8List? bytes;
      final comma = src.indexOf(',');
      if (src.startsWith('data:') && comma > 0) {
        bytes = base64Decode(src.substring(comma + 1).replaceAll(RegExp(r'\s'), ''));
      }
      if (bytes == null || bytes.isEmpty) {
        _failed[src] = true;
        return;
      }
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1600);
      final frame = await codec.getNextFrame();
      _done[src] = frame.image;
      codec.dispose();
      changed.value++;
    } catch (_) {
      _failed[src] = true;
    } finally {
      _busy.remove(src);
    }
  }
}

/// عنصر مرسوم داخل الصفحة.
class NbOp {
  final TextPainter? text;
  final Offset at;
  final ui.Image? image;
  final Rect? rect;
  final String? note;
  final List<List<String>>? table;
  final bool headerRow;
  final bool rule;
  final String? number;
  final int? blockIndex;

  const NbOp._({this.text, this.at = Offset.zero, this.image, this.rect, this.note, this.table, this.headerRow = false, this.rule = false, this.number, this.blockIndex});

  factory NbOp.textOp(TextPainter tp, Offset at) => NbOp._(text: tp, at: at);

  factory NbOp.imageOp(ui.Image img, Rect r, int index) => NbOp._(image: img, rect: r, blockIndex: index);

  factory NbOp.placeholder(Rect r, String note, int index) => NbOp._(rect: r, note: note, blockIndex: index);

  factory NbOp.tableOp(List<List<String>> rows, Rect r, bool header) => NbOp._(table: rows, rect: r, headerRow: header);

  factory NbOp.hr(Rect r) => NbOp._(rect: r, rule: true);

  factory NbOp.pageNumber(String n) => NbOp._(number: n);

  void dispose() => text?.dispose();
}

class NbPage {
  final List<NbOp> ops;
  NbPage(this.ops);

  void dispose() {
    for (final o in ops) {
      o.dispose();
    }
  }
}

class NbLayoutResult {
  final List<NbPage> pages;
  final bool overflowed;
  NbLayoutResult(this.pages, this.overflowed);

  void dispose() {
    for (final p in pages) {
      p.dispose();
    }
  }
}

/// تخطيط المستند إلى صفحات A4. يقسّم الفقرات عند حدود الأسطر (بحث ثنائي على عدد
/// المحارف كما في الموقع)، ويُلفّ النص حول الصورة عند اختيار «مع التفاف النص».
class NbLayout {
  NbLayout._();

  static NbLayoutResult build({
    required List<NbBlock> blocks,
    required NbPageTheme t,
    required bool numbers,
    required String title,
    required String author,
    required String authorPlace,
  }) {
    final pages = <NbPage>[];
    var ops = <NbOp>[];
    var y = t.contentTop;
    var overflow = false;
    var floatBottom = 0.0;
    var floatW = 0.0;
    var floatSide = 'right';
    final left = NbPageTheme.padX;
    const right = NbPageTheme.pageW - NbPageTheme.padX;
    final contentW = t.contentW;

    void newPage() {
      pages.add(NbPage(ops));
      ops = <NbOp>[];
      y = t.contentTop;
      floatBottom = 0;
      floatW = 0;
    }

    // رأس المستند: العنوان ثم اسم الكاتب (أو العكس).
    final headTitle = title.trim();
    final headAuthor = author.trim();
    final authorAtEnd = authorPlace == 'end';
    if (headTitle.isNotEmpty || (headAuthor.isNotEmpty && !authorAtEnd)) {
      if (headAuthor.isNotEmpty && authorPlace == 'above') {
        final p = _paint([NbSpan(headAuthor, const NbStyle(size: 18, color: '#555555'))], t, contentW, TextAlign.start);
        ops.add(NbOp.textOp(p, Offset(left, y)));
        y += p.height + 12;
      }
      if (headTitle.isNotEmpty) {
        final p = _paint([NbSpan(headTitle, const NbStyle(size: 30, bold: true))], t, contentW, TextAlign.start, height: 1.5);
        ops.add(NbOp.textOp(p, Offset(left, y)));
        y += p.height + 14;
      }
      if (headAuthor.isNotEmpty && authorPlace != 'above' && !authorAtEnd) {
        final p = _paint([NbSpan(headAuthor, const NbStyle(size: 18, color: '#555555'))], t, contentW, TextAlign.start);
        ops.add(NbOp.textOp(p, Offset(left, y)));
        y += p.height + 12;
      }
      y += 10;
    }

    for (var bi = 0; bi < blocks.length; bi++) {
      final b = blocks[bi];
      if (b.pageBreak && ops.isNotEmpty) newPage();

      switch (b.kind) {
        case NbKind.rule:
          final r = Rect.fromLTWH(left, y + 8, contentW, 1);
          ops.add(NbOp.hr(r));
          y += 18;
        case NbKind.image:
          final im = b.image;
          if (im == null) break;
          final w = (contentW * im.widthPct / 100).clamp(40.0, contentW);
          var h = w * 0.62;
          final img = NbImages.get(im.src);
          if (img != null && img.width > 0) h = w * img.height / img.width;
          if (h > 700) h = 700;
          if (im.wrap && im.align != 'center' && ops.isNotEmpty) {
            // التفاف: الصورة بجانب النص التالي.
            if (y + h > t.contentBottom) newPage();
            final x = im.align == 'left' ? left : right - w;
            final rect = Rect.fromLTWH(x, y, w, h);
            ops.add(img == null ? NbOp.placeholder(rect, _imgNote(im.src), bi) : NbOp.imageOp(img, rect, bi));
            floatBottom = y + h;
            floatW = w;
            floatSide = im.align == 'left' ? 'left' : 'right';
            continue;
          }
          if (y + h > t.contentBottom && ops.isNotEmpty) newPage();
          final x = im.align == 'left' ? left : (im.align == 'center' ? left + (contentW - w) / 2 : right - w);
          final rect = Rect.fromLTWH(x, y, w, h);
          ops.add(img == null ? NbOp.placeholder(rect, _imgNote(im.src), bi) : NbOp.imageOp(img, rect, bi));
          y += h + 12;
        case NbKind.table:
          final rows = b.rows ?? const <List<String>>[];
          if (rows.isEmpty) break;
          final cols = rows.map((r) => r.length).reduce(math.max);
          final cellW = contentW / math.max(1, cols);
          final cellStyle = TextStyle(fontFamily: t.bodyFont, fontSize: t.base * 0.9, height: 1.6, color: t.text);
          var total = 0.0;
          for (final r in rows) {
            var rowH = 0.0;
            for (var c = 0; c < cols; c++) {
              final p = TextPainter(
                text: TextSpan(text: c < r.length ? r[c] : '', style: cellStyle),
                textDirection: TextDirection.rtl,
              )..layout(maxWidth: cellW - 14);
              rowH = math.max(rowH, p.height);
              p.dispose();
            }
            total += rowH + 14;
          }
          if (y + total > t.contentBottom && ops.isNotEmpty) newPage();
          ops.add(NbOp.tableOp(rows, Rect.fromLTWH(left, y, contentW, total), b.headerRow));
          y += total + 12;
        case NbKind.raw:
          final spans = <NbSpan>[
            NbSpan(b.text.trim().isEmpty ? 'محتوى محفوظ من الموقع' : b.text, const NbStyle(color: '#777777'))
          ];
          _placeBlock(b, spans, const NbStyle(size: 15, color: '#777777'), t, contentW, left, () => y, (v) => y = v, newPage, ops, () => overflow = true);
        default:
          final base = blockStyle(b, t);
          var spans = b.spans;
          if (spans.isEmpty && b.kind != NbKind.rule) {
            y += 8;
            break;
          }
          // التفاف الصورة: يُرسم رأس النص بجانبها ثم يكمل بعدها.
          if (floatBottom > y) {
            final narrowW = contentW - floatW - 14;
            final headH = floatBottom - y;
            final headX = floatSide == 'left' ? left + floatW + 14 : left;
            final n = _fitChars(spans, base, narrowW, headH, t);
            if (n > 0) {
              final head = NbSpans.slice(spans, 0, n);
              final p = _paint(head, t, narrowW, _alignOf(b), style: base);
              ops.add(NbOp.textOp(p, Offset(headX, y)));
              spans = NbSpans.slice(spans, n, NbSpans.length(spans));
            }
            y = floatBottom;
            floatBottom = 0;
          }
          if (spans.isNotEmpty) {
            _placeBlock(b, spans, base, t, contentW, left, () => y, (v) => y = v, newPage, ops, () => overflow = true);
          }
      }
    }

    if (authorAtEnd && headAuthor.isNotEmpty) {
      final p = _paint([NbSpan(headAuthor, NbStyle(size: 18, color: '#555555'))], t, contentW, TextAlign.end);
      if (y + p.height > t.contentBottom) newPage();
      ops.add(NbOp.textOp(p, Offset(left, y)));
      y += p.height;
    }

    if (ops.isNotEmpty) pages.add(NbPage(ops));
    if (pages.isEmpty) pages.add(NbPage(<NbOp>[]));

    if (numbers) {
      for (var i = 0; i < pages.length; i++) {
        pages[i].ops.add(NbOp.pageNumber('${i + 1}'));
      }
    }
    return NbLayoutResult(pages, overflow);
  }

  static String _imgNote(String src) => NbImages.isPlaceholder(src)
      ? 'صورة محفوظة من الموقع'
      : (NbImages.failed(src) ? 'تعذّر عرض الصورة' : 'جارٍ تحضير الصورة');

  static TextAlign _alignOf(NbBlock b) {
    switch (b.align) {
      case 'center':
        return TextAlign.center;
      case 'left':
        return TextAlign.left;
      case 'right':
        return TextAlign.right;
      case 'justify':
        return TextAlign.justify;
      default:
        return b.dir == 'ltr' ? TextAlign.left : TextAlign.start;
    }
  }

  static NbStyle blockStyle(NbBlock b, NbPageTheme t) {
    switch (b.kind) {
      case NbKind.h1:
        return NbStyle(size: t.base * 2, bold: true);
      case NbKind.h2:
        return NbStyle(size: t.base * 1.5, bold: true);
      case NbKind.h3:
        return NbStyle(size: t.base * 1.17, bold: true);
      case NbKind.h4:
        return NbStyle(size: t.base * 1.05, bold: true);
      case NbKind.h5:
      case NbKind.h6:
        return NbStyle(size: t.base, bold: true);
      case NbKind.quote:
        return NbStyle(size: t.base, color: '#4a4a4a');
      case NbKind.pre:
        return NbStyle(size: t.base * 0.9);
      default:
        return NbStyle(size: t.base);
    }
  }

  static void _placeBlock(
    NbBlock b,
    List<NbSpan> spans,
    NbStyle base,
    NbPageTheme t,
    double contentW,
    double left,
    double Function() getY,
    void Function(double) setY,
    void Function() newPage,
    List<NbOp> ops,
    void Function() onOverflow,
  ) {
    var rest = spans;
    final margin = _marginAfter(b);
    var guard = 0;
    while (guard++ < 4000) {
      final y = getY();
      final avail = t.contentBottom - y;
      if (avail < t.base * 1.2) {
        newPage();
        continue;
      }
      final full = _paint(rest, t, contentW, _alignOf(b), style: base);
      if (full.height <= avail) {
        ops.add(NbOp.textOp(full, Offset(left, y)));
        setY(y + full.height + margin);
        return;
      }
      final n = _fitChars(rest, base, contentW, avail, t);
      full.dispose();
      if (n <= 0) {
        newPage();
        continue;
      }
      final head = NbSpans.slice(rest, 0, n);
      final tail = NbSpans.slice(rest, n, NbSpans.length(rest));
      final hp = _paint(head, t, contentW, _alignOf(b), style: base);
      ops.add(NbOp.textOp(hp, Offset(left, y)));
      rest = tail;
      if (rest.isEmpty) {
        setY(y + hp.height + margin);
        return;
      }
      newPage();
    }
    onOverflow();
  }

  static double _marginAfter(NbBlock b) {
    switch (b.kind) {
      case NbKind.h1:
      case NbKind.h2:
      case NbKind.h3:
      case NbKind.h4:
      case NbKind.h5:
      case NbKind.h6:
        return 12;
      case NbKind.quote:
        return 12;
      case NbKind.bullet:
      case NbKind.number:
        return 6;
      default:
        return 10;
    }
  }

  static TextPainter _paint(List<NbSpan> spans, NbPageTheme t, double width, TextAlign align, {NbStyle style = NbStyle.none, double? height}) {
    final base = TextStyle(
      fontFamily: t.bodyFont,
      fontSize: style.size ?? t.base,
      height: height ?? 1.85,
      color: _colorOf(style.color) ?? t.text,
      fontWeight: style.bold ? FontWeight.w700 : FontWeight.w400,
      fontStyle: style.italic ? FontStyle.italic : FontStyle.normal,
      decoration: style.underline ? TextDecoration.underline : (style.strike ? TextDecoration.lineThrough : null),
      decorationColor: _colorOf(style.color) ?? t.text,
    );
    return TextPainter(
      text: nbInlineSpans(spans, base, t),
      textDirection: TextDirection.rtl,
      textAlign: align,
      textWidthBasis: TextWidthBasis.parent,
    )..layout(maxWidth: width);
  }

  /// أكبر عدد محارف يتّسع في [maxH] على عرض [width].
  static int _fitChars(List<NbSpan> spans, NbStyle base, double width, double maxH, NbPageTheme t) {
    final total = NbSpans.length(spans);
    if (total == 0) return 0;
    var lo = 1, hi = total, best = 0;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      final p = _paint(NbSpans.slice(spans, 0, mid), t, width, TextAlign.start, style: base);
      final h = p.height;
      p.dispose();
      if (h <= maxH) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (best <= 0) return 0;
    // لا نقطع كلمة في منتصفها: نتراجع إلى آخر فراغ قريب.
    final text = NbSpans.text(spans);
    if (best < text.length) {
      final upto = text.substring(0, best);
      final cut = upto.lastIndexOf(RegExp(r'\s'));
      if (cut > best * 0.6) return cut + 1;
    }
    return best;
  }

  static Color? _colorOf(String? hex) {
    if (hex == null) return null;
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(hex);
    if (m == null) return null;
    return Color((int.tryParse('FF${m.group(1)}', radix: 16) ?? 0));
  }
}

/// ألوان رموز الاقتباس على الورق (نسخة الموقع الفاتحة).
const Map<String, String> _printTokens = {
  'bible': '#6366C9',
  'quran': '#24835D',
  'chat': '#C36B21',
  'church': '#A16BA7',
  'jewish': '#C84952',
  'sunna': '#2E7D32',
  'qtafsir': '#1E6FA8',
  'btafsir': '#B03A55',
  'link': '#3B6FB6',
  'quote': '#7A5C1E',
};

/// بناء نصّ منسّق من أنماط الكتل: الرموز [[...]] تظهر بأسمائها الملوّنة كما في الموقع.
InlineSpan nbInlineSpans(List<NbSpan> spans, TextStyle base, NbPageTheme t) {
  final out = <InlineSpan>[];
  final tokenRe = RegExp(r'\[\[(WITNESS|QURAN|CHAT|ASFAI|LINK29|QUOTE28)\|([^\]]*)\]\]');
  for (final s in spans) {
    final style = base.copyWith(
      color: s.style.color != null ? _hex(s.style.color) ?? base.color : base.color,
      backgroundColor: s.style.bg != null ? _hex(s.style.bg) : null,
      fontWeight: s.style.bold ? FontWeight.w700 : base.fontWeight,
      fontStyle: s.style.italic ? FontStyle.italic : base.fontStyle,
      decoration: s.style.underline
          ? TextDecoration.underline
          : (s.style.strike ? TextDecoration.lineThrough : base.decoration),
      fontSize: s.style.size,
    );
    if (!s.text.contains('[[')) {
      out.add(TextSpan(text: s.text, style: style));
      continue;
    }
    var i = 0;
    for (final m in tokenRe.allMatches(s.text)) {
      if (m.start > i) out.add(TextSpan(text: s.text.substring(i, m.start), style: style));
      final token = m[0]!;
      final label = AtInsert.tokenLabel(token);
      final source = _tokenSource(token);
      final col = t.print ? _printTokens[source] : null;
      out.add(TextSpan(
        text: label,
        style: style.copyWith(
          color: col != null ? _hex(col) : AtInsert.tokenColor(source),
          decoration: source == 'link' ? TextDecoration.underline : style.decoration,
        ),
      ));
      i = m.end;
    }
    if (i < s.text.length) out.add(TextSpan(text: s.text.substring(i), style: style));
  }
  return TextSpan(style: base, children: out);
}

String _tokenSource(String token) {
  final m = RegExp(r'^\[\[(WITNESS|QURAN|CHAT|ASFAI|LINK29|QUOTE28)\|').firstMatch(token);
  switch (m?[1]) {
    case 'WITNESS':
      return 'bible';
    case 'QURAN':
      return 'quran';
    case 'CHAT':
    case 'ASFAI':
      return 'chat';
    case 'LINK29':
      return 'link';
    case 'QUOTE28':
      final src = RegExp(r'"source":"([a-z0-9]+)"').firstMatch(Uri.decodeComponent(token));
      return src?[1] ?? 'quote';
  }
  return 'quote';
}

Color? _hex(String? v) {
  if (v == null) return null;
  final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(v.trim());
  if (m == null) return null;
  return Color((int.tryParse('FF${m.group(1)}', radix: 16) ?? 0));
}

/// لوحة رسم صفحة واحدة.
class NbPagePainter extends CustomPainter {
  final NbPage page;
  final NbPageTheme theme;

  NbPagePainter({required this.page, required this.theme});

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / NbPageTheme.pageW;
    canvas.save();
    canvas.scale(scale);
    canvas.drawRect(const Rect.fromLTWH(0, 0, NbPageTheme.pageW, NbPageTheme.pageH), Paint()..color = theme.bg);
    if (!theme.print) {
      final border = Paint()
        ..color = theme.rule
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawRect(Rect.fromLTWH(0.5, 0.5, NbPageTheme.pageW - 1, NbPageTheme.pageH - 1), border);
    }
    for (final op in page.ops) {
      if (op.text != null) {
        op.text!.paint(canvas, op.at);
      } else if (op.image != null && op.rect != null) {
        paintImage(canvas: canvas, rect: op.rect!, image: op.image!, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
      } else if (op.note != null && op.rect != null) {
        final r = op.rect!;
        canvas.drawRect(r, Paint()..color = theme.muted.withValues(alpha: .08));
        canvas.drawRect(
          r,
          Paint()
            ..color = theme.muted.withValues(alpha: .5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        final tp = TextPainter(
          text: TextSpan(text: op.note, style: TextStyle(color: theme.muted, fontSize: 13, fontFamily: theme.bodyFont)),
          textDirection: TextDirection.rtl,
        )..layout(maxWidth: r.width - 16);
        tp.paint(canvas, Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2));
        tp.dispose();
      } else if (op.table != null && op.rect != null) {
        _paintTable(canvas, op);
      } else if (op.rule && op.rect != null) {
        canvas.drawRect(op.rect!, Paint()..color = theme.muted.withValues(alpha: .45));
      } else if (op.number != null) {
        final tp = TextPainter(
          text: TextSpan(text: op.number, style: TextStyle(color: theme.print ? const Color(0xFF777777) : theme.muted, fontSize: 12, fontFamily: theme.bodyFont)),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: NbPageTheme.pageW);
        tp.paint(canvas, Offset(0, NbPageTheme.pageH - 34));
        tp.dispose();
      }
    }
    canvas.restore();
  }

  void _paintTable(Canvas canvas, NbOp op) {
    final rows = op.table!;
    final r = op.rect!;
    final cols = rows.map((e) => e.length).reduce(math.max);
    final cellW = r.width / math.max(1, cols);
    final line = Paint()
      ..color = theme.muted.withValues(alpha: .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    var y = r.top;
    for (var ri = 0; ri < rows.length; ri++) {
      final row = rows[ri];
      var rowH = 0.0;
      final painters = <TextPainter>[];
      for (var c = 0; c < cols; c++) {
        final p = TextPainter(
          text: TextSpan(
            text: c < row.length ? row[c] : '',
            style: TextStyle(
              fontFamily: theme.bodyFont,
              fontSize: theme.base * 0.9,
              height: 1.6,
              color: theme.text,
              fontWeight: op.headerRow && ri == 0 ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
          textDirection: TextDirection.rtl,
        )..layout(maxWidth: cellW - 14);
        painters.add(p);
        rowH = math.max(rowH, p.height);
      }
      for (var c = 0; c < cols; c++) {
        final cell = Rect.fromLTWH(r.right - cellW * (c + 1), y, cellW, rowH + 14);
        canvas.drawRect(cell, line);
        painters[c].paint(canvas, Offset(cell.right - 7 - painters[c].width, y + 7));
        painters[c].dispose();
      }
      y += rowH + 14;
    }
  }

  @override
  bool shouldRepaint(covariant NbPagePainter old) => old.page != page || old.theme != theme;
}

/// صفحة A4 بعرض متاح: ترسم اللوحة وتُبقي النسبة.
class NbPageView extends StatelessWidget {
  final NbPage page;
  final NbPageTheme theme;
  const NbPageView({super.key, required this.page, required this.theme});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: NbPageTheme.pageW / NbPageTheme.pageH,
      child: CustomPaint(painter: NbPagePainter(page: page, theme: theme), size: Size.infinite),
    );
  }
}
