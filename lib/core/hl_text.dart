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

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final tp = TextPainter(text: text, textAlign: align, textDirection: dir, textScaler: scaler)
      ..layout(maxWidth: size.width);
    _tp = tp;
    _size = size;
    for (final r in runs) {
      if (r.end <= r.start) continue;
      // صناديق «ضيقة» بارتفاع خط كل مقطع نفسه لا بارتفاع سطر الصفحة كله:
      // في القرآن البسملة أصغر من بقية السطر، فكان الشريط يأخذ ارتفاع السطر
      // الكبير فيعلو فوق الحروف ويقصّها. الضيّق يتبع خط المقطع وحده.
      final boxes = tp.getBoxesForSelection(
        TextSelection(baseOffset: r.start, extentOffset: r.end),
        boxHeightStyle: ui.BoxHeightStyle.tight,
        boxWidthStyle: ui.BoxWidthStyle.tight,
      );
      if (boxes.isEmpty) continue;
      // تجميع المستطيلات على كل سطر: المقطع الذي ينكسر على سطرين يُرسم مربعان،
      // والمتقارب أفقًا يلتحم في مربع واحد بلا خط فاصل.
      final lines = <int, List<Rect>>{};
      for (final b in boxes) {
        final key = (b.top * 2).round();
        lines.putIfAbsent(key, () => []).add(Rect.fromLTRB(b.left, b.top, b.right, b.bottom));
      }
      final paint = Paint()..color = r.color;
      for (final line in lines.values) {
        line.sort((a, b) => a.left.compareTo(b.left));
        var cur = line.first;
        for (var i = 1; i < line.length; i++) {
          final n = line[i];
          if (n.left <= cur.right + 1.5) {
            cur = Rect.fromLTRB(cur.left, cur.top, n.right > cur.right ? n.right : cur.right, cur.bottom);
          } else {
            _draw(canvas, cur, paint, size);
            cur = n;
          }
        }
        _draw(canvas, cur, paint, size);
      }
    }
  }

  void _draw(Canvas canvas, Rect r, Paint paint, Size size) {
    // التظليل يلتصق بالحروف لا بصندوق السطر كاملًا: صندوق السطر يشمل الفراغ العلوي
    // الناتج عن ارتفاع السطر، فيبدو الشريط مقطوعًا عند أول سطر. نقصّ ربع الارتفاع
    // من أعلى وأسفل فيبدو التظليل حول الكلمة نفسها.
    final pad = (r.height * .08).clamp(1.0, 3.0);
    final rect = Rect.fromLTRB(
      (r.left - 2).clamp(0.0, size.width),
      (r.top + pad).clamp(0.0, size.height),
      (r.right + 2).clamp(0.0, size.width),
      (r.bottom - pad).clamp(0.0, size.height),
    );
    if (rect.width <= 0 || rect.height <= 0) return;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(6)), paint);
  }

  @override
  bool shouldRepaint(_HlBoxPainter o) => o.runs != runs || o.text != text || o.align != align || o.dir != dir;
}
