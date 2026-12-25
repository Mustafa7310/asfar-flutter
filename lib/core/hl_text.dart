import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;

/// نص متدفق بتمييز على المقاطع نفسها: خلفية المقطع هي التمييز، فالمربّع يتحرك
/// مع الكلمة حيث كانت، والمقاطع المتجاورة على السطر نفسه تلتحم بلا فاصل.
/// هذا هو منطق نسخة 0.16.2 نفسه، ولا يُرسم شيء بإحداثيات محسوبة خارج النص.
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
  /// لونان «متشابهان»: نفس اللون أو فرق لا يُرى (حتى ٦ درجات في كل قناة)،
  /// فمربّعان متلاصقان بلونين متشابهين يُرسمان مربعًا واحدًا لا مربعين.
  static bool sameInk(Color a, Color b) {
    int d(double x, double y) => ((x - y).abs() * 255).round();
    return d(a.r, b.r) <= 6 && d(a.g, b.g) <= 6 && d(a.b, b.b) <= 6 && d(a.a, b.a) <= 6;
  }

  /// يدمج المقاطع المتلاصقة ذات اللون نفسه في مدى واحد، فلا يظهر خط فاصل
  /// بين مربعين متجاورين.
  static List<({int start, int end, Color color})> mergeRuns(List<({int start, int end, Color color})> runs) {
    if (runs.length < 2) return runs;
    final sorted = [...runs]..sort((a, b) => a.start.compareTo(b.start));
    final out = <({int start, int end, Color color})>[];
    for (final r in sorted) {
      if (out.isNotEmpty) {
        final last = out.last;
        if (r.start <= last.end && sameInk(last.color, r.color)) {
          out[out.length - 1] = (start: last.start, end: r.end > last.end ? r.end : last.end, color: last.color);
          continue;
        }
      }
      out.add(r);
    }
    return out;
  }

  static List<({int start, int end, Color color})> runsOf(List<InlineSpan> spans) {
    final out = <({int start, int end, Color color})>[];
    var pos = 0;
    for (final s in spans) {
      if (s is! TextSpan) continue;
      final t = s.text ?? '';
      final bg = s.style?.backgroundColor;
      if (bg != null && t.isNotEmpty) out.add((start: pos, end: pos + t.length, color: bg));
      pos += t.length;
      final kids = s.children;
      if (kids != null) {
        for (final k in kids) {
          if (k is TextSpan) pos += (k.text ?? '').length;
        }
      }
    }
    return mergeRuns(out);
  }

  /// يكتب ألوان [runs] خلفيةً على المقاطع التي تغطيها، ويشقّ المقطع عند حدودها.
  /// المقطع الذي له خلفية أصلًا يبقى كما هو.
  static List<InlineSpan> applyRuns(List<InlineSpan> spans, List<({int start, int end, Color color})> runs) {
    if (runs.isEmpty) return spans;
    runs = mergeRuns(runs);
    Color? at(int i) {
      for (final r in runs) {
        if (i >= r.start && i < r.end) return r.color;
      }
      return null;
    }

    var pos = 0;
    final out = <InlineSpan>[];
    for (final s in spans) {
      if (s is! TextSpan || (s.text ?? '').isEmpty) {
        out.add(s);
        continue;
      }
      final t = s.text!;
      var i = 0;
      while (i < t.length) {
        final c = s.style?.backgroundColor ?? at(pos + i);
        var j = i + 1;
        while (j < t.length && (s.style?.backgroundColor ?? at(pos + j)) == c) {
          j++;
        }
        out.add(TextSpan(
          text: t.substring(i, j),
          style: c == null ? s.style : (s.style ?? const TextStyle()).copyWith(backgroundColor: c),
          recognizer: s.recognizer,
        ));
        i = j;
      }
      pos += t.length;
    }
    return out;
  }

  /// نسخة النص بلا خلفيات مسطّحة (لاختبارات المنطق: هل التمييز خلفية مقطع؟).
  static List<InlineSpan> stripped(List<InlineSpan> spans, {bool keepWidgets = false}) => [
        for (final s in spans)
          if (s is TextSpan)
            TextSpan(
              text: s.text,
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
    final list = runs ?? const <({int start, int end, Color color})>[];
    // خلفيات المقاطع (backgroundColor) تدخل المسار المرسوم نفسه: مربّع واحد
    // مستدير بحجم السطر، لا مستطيل خلفية نصّ مسطّح. فكل الشاشات (القرآن،
    // الكتاب المقدس، السنة، التفاسير، الكنيسي، اليهودي، المقارنة) ترسم براسم
    // واحد، ولو كانت تكتب التمييز خلفيةً في نمط المقطع.
    final all = mergeRuns([...list, ...runsOf(spans)]);
    if (all.isEmpty) {
      final plain = Text.rich(TextSpan(style: style, children: spans), textAlign: align);
      if (onTapAt == null) return plain;
      final key = GlobalKey();
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final ro = key.currentContext?.findRenderObject();
          if (ro is RenderParagraph) onTapAt!(ro.getPositionForOffset(d.localPosition).offset);
        },
        child: Text.rich(TextSpan(style: style, children: spans), textAlign: align, key: key),
      );
    }
    // التمييز يُرسم بحواف شبه دائرية: نصّ واحد يُخطَّط مرة واحدة (TextPainter)،
    // وتُرسم خلفياته من صناديق التخطيط نفسه، ثم يُرسم النص فوقها. فلا ينحرف
    // المربّع عن كلمته أبدًا، ويأخذ الحواف المدوّرة التي لا تقبلها خلفية النص.
    // الخلفيات تُشال من المقاطع قبل الرسم، فلا تُرسم مرتين (مستطيل فوق مستطيل).
    return _HlPainted(spans: stripped(spans, keepWidgets: true), runs: all, align: align, style: style, onTapAt: onTapAt);
  }
}

/// نص بتمييز مرسوم: تخطيط واحد للنص وخلفياته، فالمربّعات مدوّرة وملتصقة.
class _HlPainted extends StatelessWidget {
  const _HlPainted({required this.spans, required this.runs, required this.align, this.style, this.onTapAt});

  final List<InlineSpan> spans;
  final List<({int start, int end, Color color})> runs;
  final TextAlign align;
  final TextStyle? style;
  final void Function(int charOffset)? onTapAt;


  TextPainter _layout(BuildContext context, double maxWidth) {
    // النمط الفعّال كما يبنيه Text نفسه: النمط المحيط (DefaultTextStyle) ثم
    // النمط الممرَّر فوقه. بلا هذا الدمج كان الرسم يخرج بقياسات مختلفة عن النص
    // غير المميّز (تباعد حروف وخط من الثيم)، فيتزحزح النص لحظة تطبيق التمييز.
    final eff = DefaultTextStyle.of(context).style.merge(style);
    final tp = TextPainter(
      text: TextSpan(style: eff, children: spans),
      textAlign: align,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: maxWidth);
    return tp;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (ctx, cons) {
      final tp = _layout(ctx, cons.maxWidth);
      final painter = _RunPainter(tp, runs);
      final paint = CustomPaint(size: tp.size, painter: painter);
      if (onTapAt == null) return paint;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => onTapAt!(tp.getPositionForOffset(d.localPosition).offset),
        child: paint,
      );
    });
  }
}

/// نصف قطر مربّع التمييز.
const double hlRadius = 6;

/// حجم خط المقطع عند موضع حرف: يُقرأ من نمط المقطع نفسه.
/// سطر القرآن ارتفاعه ٢٫٤ من حجم الخط، فصندوق السطر ٢٫٤em والنصّ داخله ١em
/// تقريبًا؛ ولهذا كان الشريط يعلو فوق الحروف ويقصّها. الشريط الآن يُبنى من
/// خط الأساس وحجم خط الكلمة، لا من صندوق السطر.
double _fontSizeAt(InlineSpan root, int offset) {
  var pos = 0;
  double? fs;
  void walk(InlineSpan s) {
    if (s is! TextSpan) return;
    final t = s.text ?? '';
    final st = pos;
    pos += t.length;
    if (fs == null && offset >= st && offset < pos && s.style?.fontSize != null) fs = s.style!.fontSize;
    for (final k in s.children ?? const <InlineSpan>[]) {
      walk(k);
    }
  }

  walk(root);
  return fs ?? root.style?.fontSize ?? 16;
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

/// يرسم خلفيات مدى التمييز. دالة واحدة يستخدمها الرسم على الشاشة والتصدير
/// معاً، فلا يوجد مسار ثانٍ يقرّب الشكل:
/// — ارتفاع الشريط من حجم خط الكلمة نفسها (٠٫٦em فوق مركزها و١٫٣٤em تحته)،
/// — يُقصّ إلى حدود سطرها فلا يغطي السطرين حوله (سطر القرآن ٢٫٤em)،
/// — الدمج على كل سطر وحده: المقطع المنكسر يُرسم مربعاً لكل سطر،
/// — والمتقارب أفقاً يلتحم في مربع واحد بلا خط فاصل.
/// يدمج مديّن بلون واحد يفصلهما فراغ فقط (مسافة بين كلمتين) في مدى واحد،
/// فالكلمات المتجاورة باللون نفسه تظهر مربّعًا واحدًا لحظة التطبيق نفسها،
/// لا بعد إعادة البناء. يعمل على المدى كله، والرسم يقصّه لكل سطر.
List<({int start, int end, Color color})> mergeAcrossSpaces(List<({int start, int end, Color color})> runs, String plain) {
  if (runs.length < 2) return runs;
  final sorted = [...runs]..sort((a, b) => a.start.compareTo(b.start));
  final out = <({int start, int end, Color color})>[];
  for (final r in sorted) {
    if (out.isNotEmpty) {
      final last = out.last;
      var adjacent = r.start <= last.end;
      if (!adjacent && last.end <= plain.length && r.start <= plain.length) {
        adjacent = plain.substring(last.end, r.start).trim().isEmpty;
      }
      if (adjacent && HlText.sameInk(last.color, r.color)) {
        out[out.length - 1] = (start: last.start, end: r.end > last.end ? r.end : last.end, color: last.color);
        continue;
      }
    }
    out.add(r);
  }
  return out;
}

void paintHlBoxes(Canvas canvas, TextPainter tp, List<({int start, int end, Color color})> runs, {Offset origin = Offset.zero}) {
  final size = tp.size;
  runs = mergeAcrossSpaces(runs, tp.text?.toPlainText() ?? '');
  if (size.width <= 0 || size.height <= 0) return;
  final metrics = tp.computeLineMetrics();
  void drawBox(Rect r, Paint paint) {
    final rect = Rect.fromLTRB(
      (r.left - 2).clamp(0.0, size.width),
      r.top.clamp(0.0, size.height),
      (r.right + 2).clamp(0.0, size.width),
      r.bottom.clamp(0.0, size.height),
    );
    if (rect.width <= 0 || rect.height <= 0) return;
    canvas.drawRRect(RRect.fromRectAndRadius(rect.shift(origin), const Radius.circular(hlRadius)), paint);
  }

  for (final r in runs) {
    if (r.end <= r.start) continue;
    final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: r.start, extentOffset: r.end));
    if (boxes.isEmpty) continue;
    final fs = _fontSizeAt(tp.text ?? const TextSpan(), r.start);
    final lines = <int, List<Rect>>{};
    for (final b in boxes) {
      final key = _lineIndexOf(metrics, Rect.fromLTRB(b.left, b.top, b.right, b.bottom));
      final idx = key < 0 ? 0 : (key >= metrics.length ? metrics.length - 1 : key);
      double top, bottom, left, right;
      if (metrics.isNotEmpty) {
        // الصندوق من خط الأساس لا من صندوق الحرف: ارتفاعه من مقاييس الخط نفسها
        // (١٫١٢em فوق الأساس و٠٫٥٢em تحته) فيتوسّط كتلة الحروف ويغطي التشكيل،
        // ويُقصّ إلى حدّي سطره رأسيًا وأفقيًا فلا يمتد فوق السطر ولا تحته ولا
        // يخرج من عرضه — الارتفاع واحد في كل الأقسام لأي حجم خط أو ارتفاع سطر.
        final m = metrics[idx];
        top = m.baseline - fs * 1.12;
        bottom = m.baseline + fs * 0.52;
        final lt = m.baseline - m.ascent, lb = m.baseline + m.descent;
        if (top < lt) top = lt;
        if (bottom > lb) bottom = lb;
        left = b.left < m.left ? m.left : b.left;
        final lineRight = m.left + m.width;
        right = b.right > lineRight ? lineRight : b.right;
      } else {
        top = b.top;
        bottom = b.bottom;
        left = b.left;
        right = b.right;
      }
      lines.putIfAbsent(idx, () => []).add(Rect.fromLTRB(left, top, right, bottom));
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
          drawBox(cur, paint);
          cur = n;
        }
      }
      drawBox(cur, paint);
    }
  }
}

class _RunPainter extends CustomPainter {
  _RunPainter(this.tp, this.runs);
  final TextPainter tp;
  final List<({int start, int end, Color color})> runs;

  @override
  void paint(Canvas canvas, Size size) {
    paintHlBoxes(canvas, tp, runs);
    tp.paint(canvas, Offset.zero);
  }

  @override
  bool shouldRepaint(covariant _RunPainter old) => old.tp != tp || old.runs != runs;
}
