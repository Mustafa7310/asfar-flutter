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
    // النصّ نفسه يبقى Text.rich في الحالتين: هو الذي يرسم الـWidgetSpan ويعمل
    // من خلاله الضغط على رقم العدد (recognizer) والوصول الدلالي. التمييز لا
    // يستبدله، بل يرسم صناديقه تحته.
    if (all.isEmpty) {
      final plain = Text.rich(TextSpan(style: style, children: stripped(spans, keepWidgets: true)), textAlign: align);
      if (onTapAt == null) return plain;
      final key = GlobalKey();
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final ro = key.currentContext?.findRenderObject();
          if (ro is RenderParagraph) onTapAt!(ro.getPositionForOffset(d.localPosition).offset);
        },
        child: Text.rich(TextSpan(style: style, children: stripped(spans, keepWidgets: true)), textAlign: align, key: key),
      );
    }
    // التمييز يُرسم بحواف شبه دائرية: نصّ واحد يُخطَّط مرة واحدة (TextPainter)،
    // وتُرسم خلفياته من صناديق التخطيط نفسه، ثم يُرسم النص فوقها. فلا ينحرف
    // المربّع عن كلمته أبدًا، ويأخذ الحواف المدوّرة التي لا تقبلها خلفية النص.
    // الخلفيات تُشال من المقاطع قبل الرسم، فلا تُرسم مرتين (مستطيل فوق مستطيل).
    return _HlPainted(spans: spans, runs: all, align: align, style: style, onTapAt: onTapAt);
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


  /// مقاطع القياس: بلا WidgetSpan. الـWidgetSpan لا يُقاس داخل TextPainter
  /// مباشرة (يشترط أن يكون قد بُني في الشجرة، وإلا رَمى تأكيدًا يُسقط الشاشة —
  /// وهو سبب اختفاء صفحة القراءة عند التمييز). شواهد الأعداد في القارئ عرضها
  /// صفر، فاستبدالها بنصّ فارغ لا يغيّر التخطيط.
  static List<InlineSpan> _measurable(List<InlineSpan> spans) => [
        for (final s in spans)
          if (s is WidgetSpan) const TextSpan(text: '') else s,
      ];

  TextPainter _layout(BuildContext context, double maxWidth) {
    // النمط الفعّال كما يبنيه Text نفسه: النمط المحيط (DefaultTextStyle) ثم
    // النمط الممرَّر فوقه. بلا هذا الدمج كان الرسم يخرج بقياسات مختلفة عن النص
    // غير المميّز (تباعد حروف وخط من الثيم)، فيتزحزح النص لحظة تطبيق التمييز.
    final eff = DefaultTextStyle.of(context).style.merge(style);
    final tp = TextPainter(
      text: TextSpan(style: eff, children: _measurable(spans)),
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
      // النصّ الحقيقي يحدّد الحجم، والصناديق تُرسم تحته بنفس العرض بالضبط،
      // فتخطيطهما واحد ولا ينحرف المربع عن كلمته.
      final w = cons.maxWidth.isFinite ? cons.maxWidth : tp.size.width;
      // النصّ يُرسم بنفس مُعِدّات المرسام حرفًا بحرف: النمط الفعّال بعد دمج
      // DefaultTextStyle، والاتجاه، والتكبير، واللغة. أي فرق في واحدة منها
      // (وكان أظهرها اللغة: المرسام يأخذ لغة التطبيق وText يأخذ بلا لغة)
      // يغيّر اختيار الخط وقياسات الحروف، فتتزحزح المربّعات عن كلماتها.
      final eff = DefaultTextStyle.of(ctx).style.merge(style);
      final dir = Directionality.of(ctx);
      final scaler = MediaQuery.textScalerOf(ctx);
      final loc = Localizations.maybeLocaleOf(ctx);
      // المربّعات تُرسم من **تخطيط النصّ المرسوم نفسه**: المرسام يقرأ
      // RenderParagraph الحقيقي وقت الرسم ويأخذ صناديق الحروف منه، فلا يوجد
      // تخطيط ثانٍ يمكن أن يختلف (عرض أو اتجاه أو لغة أو تكبير أو خط احتياطي)،
      // وهو ما كان يزحزح المربّع عن كلمته في صفحة المقارنة.
      final textKey = GlobalKey();
      final stack = Stack(children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _BoxPainter(tp, runs, textKey: textKey)),
          ),
        ),
        SizedBox(
          width: w,
          child: RichText(
            key: textKey,
            text: TextSpan(style: eff, children: HlText.stripped(spans, keepWidgets: true)),
            textAlign: align,
            textDirection: dir,
            textScaler: scaler,
            locale: loc,
          ),
        ),
      ]);
      if (onTapAt == null) return stack;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => onTapAt!(tp.getPositionForOffset(d.localPosition).offset),
        child: stack,
      );
    });
  }
}

/// نصف قطر مربّع التمييز.
const double hlRadius = 6;

/// فراغ الوصلة الذي يُغطّى بين صندوقين بنفس اللون على السطر نفسه (عرض مسافة
/// تقريبًا في مقاسات القراءة)، فلا يظهر خط فاصل بين كلمتين متجاورتين.
const double _joinGap = 9;

/// بروز المربّع حول الحروف من كل جهة.
const double _boxPad = 2;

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
/// — ارتفاع الشريط من مقاييس الخط الفعلي للحرف (علوّه ونزوله)،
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
    final lines = <int, List<Rect>>{};
    for (final b in boxes) {
      final key = _lineIndexOf(metrics, Rect.fromLTRB(b.left, b.top, b.right, b.bottom));
      final idx = key < 0 ? 0 : (key >= metrics.length ? metrics.length - 1 : key);
      double top, bottom, left, right;
      if (metrics.isNotEmpty) {
        final m = metrics[idx];
        // الصندوق من صندوق الحرف نفسه (مقاييس الخط الفعلي الذي رُسم به الحرف)
        // لا من نسبة ثابتة من حجم الخط: النسب الثابتة كانت مضبوطة على خط واحد،
        // فأي خط آخر — خط النظام الاحتياطي على الجهاز، أو خط القرآن — يخرج
        // مربّعه أعلى الحروف أو يقصّ ذيلها. مقاييس الخط تتبع الخط والحجم والتكبير.
        top = b.top;
        bottom = b.bottom;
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
        if (n.left <= cur.right + _joinGap) {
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

/// يرسم صناديق التمييز وحدها: النصّ يرسمه RichText فوقها، والصناديق تُقرأ من
/// تخطيط ذلك النصّ نفسه (RenderParagraph) وقت الرسم، فلا تنفصل عنه أبدًا.
class _BoxPainter extends CustomPainter {
  _BoxPainter(this.tp, this.runs, {this.textKey});
  final TextPainter tp;
  final List<({int start, int end, Color color})> runs;
  final GlobalKey? textKey;

  @override
  void paint(Canvas canvas, Size size) {
    final ro = textKey?.currentContext?.findRenderObject();
    if (ro is RenderParagraph && ro.hasSize) {
      final drawn = _paintFromParagraph(canvas, ro);
      if (drawn) return;
    }
    paintHlBoxes(canvas, tp, runs);
  }

  /// يرسم كل مدى من صناديق الحروف الحقيقية للنصّ المرسوم. يعيد false لو لم
  /// يعطِ النصّ المرسوم أي صندوق (فيرجع الراسم إلى تخطيطه).
  /// الدمج: مديّان متجاوران بنفس اللون يفصلهما فراغ (مسافة بين كلمتين) يصيران
  /// مدى واحدًا قبل الرسم، ثم تُدمج صناديقه على كل سطر في مستطيل متصل — فكلمة
  /// كلمة أثناء السحب تُرسم مربّعًا واحدًا لا مربّعات منفصلة.
  bool _paintFromParagraph(Canvas canvas, RenderParagraph ro) {
    var any = false;
    final plain = ro.text.toPlainText();
    final merged = mergeAcrossSpaces(runs, plain);
    for (final r in merged) {
      if (r.end <= r.start) continue;
      final list = ro.getBoxesForSelection(TextSelection(baseOffset: r.start, extentOffset: r.end));
      if (list.isEmpty) continue;
      any = true;
      final paint = Paint()..color = r.color;
      // الدمج على كل سطر وحده: المقطع المنكسر يُرسم مربّعًا لكل سطر.
      final perLine = <int, List<Rect>>{};
      for (final b in list) {
        final top = b.top.floor();
        perLine.putIfAbsent(top, () => []).add(Rect.fromLTRB(b.left, b.top, b.right, b.bottom));
      }
      for (final line in perLine.values) {
        line.sort((a, b) => a.left.compareTo(b.left));
        var cur = line.first;
        for (var i = 1; i < line.length; i++) {
          final n = line[i];
          // فراغ الوصلة يُغطّى: صندوقان بنفس اللون على سطر واحد يلتحمان
          // ما دام بينهما فراغ مسافة أو أقل، بلا خط فاصل ولا بروز.
          if (n.left <= cur.right + _joinGap) {
            cur = Rect.fromLTRB(cur.left, n.top < cur.top ? n.top : cur.top, n.right > cur.right ? n.right : cur.right, n.bottom > cur.bottom ? n.bottom : cur.bottom);
          } else {
            canvas.drawRRect(RRect.fromRectAndRadius(cur.inflate(_boxPad), const Radius.circular(hlRadius)), paint);
            cur = n;
          }
        }
        canvas.drawRRect(RRect.fromRectAndRadius(cur.inflate(_boxPad), const Radius.circular(hlRadius)), paint);
      }
    }
    return any;
  }

  @override
  bool shouldRepaint(covariant _BoxPainter old) => true;
}
