import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// نص متدفق بتمييز مستدير: نفس هندسة المقارنة (مربع مستدير لكل مقطع، والمقاطع
/// المتجاورة على السطر نفسه تلتحم) لكن مرسومة تحت النص المتصل لا حول كلمات منفصلة.
///
/// الطريقة: نرسم النص مرة واحدة كما هو، ونحسب مواضع المقاطع المميّزة بـ
/// TextPainter بنفس النمط ونفس العرض، ثم نرسم المستطيلات المستديرة تحته.
/// فتظل الزوايا مستديرة، ويبقى النص متصلًا كما في الموقع.
class HlText extends StatelessWidget {
  final List<InlineSpan> spans;
  final TextAlign align;
  final TextStyle? style;
  /// مدى تمييز صريح (بالحروف) حين لا تكون الخلفية مكتوبة في النمط، مثل كلمات المقارنة.
  final List<({int start, int end, Color color})>? runs;
  /// نقرة على النص: تُرجع موضع الحرف، فيُترجم صاحبه إلى كلمة أو عدد.
  final void Function(int charOffset)? onTapAt;
  const HlText({super.key, required this.spans, this.align = TextAlign.justify, this.style, this.runs, this.onTapAt});

  /// المقطع المميّز: مدى الحروف في النص الكامل ولونه.
  static List<({int start, int end, Color color})> runsOf(List<InlineSpan> spans) {
    final out = <({int start, int end, Color color})>[];
    var pos = 0;
    for (final s in spans) {
      if (s is! TextSpan) continue;
      final t = s.text ?? '';
      final bg = s.style?.backgroundColor;
      if (bg != null && t.isNotEmpty) out.add((start: pos, end: pos + t.length, color: bg));
      pos += t.length;
      // النصوص المتداخلة تُحسب أيضًا حتى تبقى المواضع صحيحة.
      final kids = s.children;
      if (kids != null) {
        for (final k in kids) {
          if (k is TextSpan) pos += (k.text ?? '').length;
        }
      }
    }
    return out;
  }

  /// نسخة النص بلا خلفيات مسطّحة (التمييز يُرسم مستطيلات مستديرة بدلًا منها).
  /// مع [keepWidgets] تبقى عناصر WidgetSpan (مراسي التمرير) كما هي، وبلا [keepWidgets]
  /// تُستبدل بنص فارغ حتى يحسب TextPainter المواضع بالعرض نفسه.
  static List<InlineSpan> stripped(List<InlineSpan> spans, {bool keepWidgets = false}) => [
        for (final s in spans)
          if (s is TextSpan)
            TextSpan(
              text: s.text,
              // copyWith لا يمحو الخلفية (null تعني «بلا تغيير»)، فنستعمل شفافية تامة.
              style: s.style?.backgroundColor == null ? s.style : s.style!.copyWith(backgroundColor: const Color(0x00000000)),
              recognizer: s.recognizer,
              children: s.children,
            )
          else if (keepWidgets)
            s
          else
            const TextSpan(text: ''),
      ];

  @override
  Widget build(BuildContext context) {
    final effRuns = runs ?? runsOf(spans);
    final shown = stripped(spans, keepWidgets: true);
    final dir = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final rich = TextSpan(style: style, children: shown);
    final widget = RichText(
      text: rich,
      textAlign: align,
      textDirection: dir,
      textScaler: scaler,
      softWrap: true,
    );
    if (effRuns.isEmpty && onTapAt == null) return widget;
    final painter = _HlBoxPainter(runs: effRuns, text: rich, align: align, dir: dir, scaler: scaler);
    final painted = CustomPaint(painter: painter, child: widget);
    if (onTapAt == null) return painted;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final off = painter.offsetAt(d.localPosition);
        if (off != null) onTapAt!(off);
      },
      child: painted,
    );
  }
}

class _HlBoxPainter extends CustomPainter {
  final List<({int start, int end, Color color})> runs;
  final TextSpan text;
  final TextAlign align;
  final TextDirection dir;
  final TextScaler scaler;
  _HlBoxPainter({required this.runs, required this.text, required this.align, required this.dir, required this.scaler});

  TextPainter? _tp;
  Size _size = Size.zero;

  /// موضع الحرف تحت نقطة لمس، بنفس التخطيط المرسوم (فالنقر يطابق المستطيلات).
  int? offsetAt(Offset local) {
    final tp = _tp;
    if (tp == null || _size.width <= 0) return null;
    if (local.dx < 0 || local.dy < 0 || local.dx > _size.width || local.dy > _size.height) return null;
    return tp.getPositionForOffset(local).offset;
  }

  /// حجم خط المقطع عند موضع حرف: يُقرأ من نمط المقطع نفسه.
  /// سطر القرآن ارتفاعه ٢٫٤ من حجم الخط، فصندوق السطر يساوي ٢٫٤em والنصّ داخله
  /// ١em تقريبًا؛ ولهذا كان شريط التمييز يعلو فوق الحروف ويقصّها. الشريط الآن
  /// يُبنى من خط الأساس وحجم خط الكلمة، لا من صندوق السطر.
  double _fontSizeAt(int offset) {
    var pos = 0;
    double? fs;
    void walk(InlineSpan s) {
      if (s is! TextSpan) return;
      final t = s.text ?? '';
      final start = pos;
      pos += t.length;
      if (fs == null && offset >= start && offset < pos && s.style?.fontSize != null) {
        fs = s.style!.fontSize;
      }
      for (final k in s.children ?? const <InlineSpan>[]) {
        walk(k);
      }
    }

    walk(text);
    return fs ?? text.style?.fontSize ?? 16;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final tp = TextPainter(text: text, textAlign: align, textDirection: dir, textScaler: scaler)
      ..layout(maxWidth: size.width);
    _tp = tp;
    _size = size;
    final metrics = tp.computeLineMetrics();
    for (final r in runs) {
      if (r.end <= r.start) continue;
      final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: r.start, extentOffset: r.end));
      if (boxes.isEmpty) continue;
      final fs = _fontSizeAt(r.start);
      // ارتفاع الشريط من حجم خط الكلمة نفسها (١٫٥em) حول مركز سطرها:
      // صندوق السطر في القرآن ٢٫٤em، فلو أخذ الشريط ارتفاع الصندوق غطّى السطرين
      // حوله. والحروف في وسط الصندوق، فيُبنى الشريط على مركزه لا على طرفيه.
      // قياس من لقطة المحاكي: الحروف تشغل من مركز الصندوق إلى أسفله، والحركات
      // فوقها بقليل؛ فالشريط يبدأ ٠٫٥٥em فوق المركز وينتهي ١٫٠٥em تحته، فلا
      // تُقصّ أذيال الحروف ولا تبقى الحركات خارج التظليل.
      final topPad = fs * 0.60, bottomPad = fs * 1.34;
      // تجميع المستطيلات على كل سطر: المقطع الذي ينكسر على سطرين يُرسم مربعان،
      // والمتقارب أفقًا يلتحم في مربع واحد بلا خط فاصل.
      final lines = <int, List<Rect>>{};
      for (final b in boxes) {
        final key = _lineIndexOf(metrics, Rect.fromLTRB(b.left, b.top, b.right, b.bottom));
        final c = (b.top + b.bottom) / 2;
        var top = c - topPad;
        var bottom = c + bottomPad;
        if (metrics.isNotEmpty) {
          final int idx = key < 0 ? 0 : (key >= metrics.length ? metrics.length - 1 : key);
          final m = metrics[idx];
          final lt = m.baseline - m.ascent, lb = m.baseline + m.descent;
          if (top < lt) top = lt;
          if (bottom > lb) bottom = lb;
        }
        lines.putIfAbsent(key, () => []).add(Rect.fromLTRB(b.left, top, b.right, bottom));
      }
      final paint = Paint()..color = r.color;
      for (final line in lines.values) {
        line.sort((a, b) => a.left.compareTo(b.left));
        var cur = line.first;
        for (var i = 1; i < line.length; i++) {
          final n = line[i];
          if (n.left <= cur.right + 1.5) {
            cur = Rect.fromLTRB(cur.left, n.top < cur.top ? n.top : cur.top, n.right > cur.right ? n.right : cur.right, n.bottom > cur.bottom ? n.bottom : cur.bottom);
          } else {
            _draw(canvas, cur, paint, size);
            cur = n;
          }
        }
        _draw(canvas, cur, paint, size);
      }
    }
  }

  /// رقم السطر الذي يقع فيه الصندوق (بأكبر تقاطع رأسي).
  int _lineIndexOf(List<ui.LineMetrics> metrics, Rect b) {
    if (metrics.isEmpty) return 0;
    var best = 0;
    var bestOverlap = -1.0;
    for (var i = 0; i < metrics.length; i++) {
      final m = metrics[i];
      final lt = m.baseline - m.ascent, lb = m.baseline + m.descent;
      final overlap = (lb < b.bottom ? lb : b.bottom) - (lt > b.top ? lt : b.top);
      if (overlap > bestOverlap) {
        bestOverlap = overlap;
        best = i;
      }
    }
    return best;
  }

  void _draw(Canvas canvas, Rect r, Paint paint, Size size) {
    final rect = Rect.fromLTRB(
      (r.left - 2).clamp(0.0, size.width),
      r.top.clamp(0.0, size.height),
      (r.right + 2).clamp(0.0, size.width),
      r.bottom.clamp(0.0, size.height),
    );
    if (rect.width <= 0 || rect.height <= 0) return;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), paint);
  }

  @override
  bool shouldRepaint(_HlBoxPainter o) => o.runs != runs || o.text != text || o.align != align || o.dir != dir;
}
