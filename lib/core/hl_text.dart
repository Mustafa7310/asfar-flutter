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
    return out;
  }

  /// يكتب ألوان [runs] خلفيةً على المقاطع التي تغطيها، ويشقّ المقطع عند حدودها.
  /// المقطع الذي له خلفية أصلًا يبقى كما هو.
  static List<InlineSpan> applyRuns(List<InlineSpan> spans, List<({int start, int end, Color color})> runs) {
    if (runs.isEmpty) return spans;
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
    final shown = applyRuns(spans, runs ?? const []);
    final rich = Text.rich(TextSpan(style: style, children: shown), textAlign: align);
    if (onTapAt == null) return rich;
    final key = GlobalKey();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) {
        final ro = key.currentContext?.findRenderObject();
        if (ro is RenderParagraph) onTapAt!(ro.getPositionForOffset(d.localPosition).offset);
      },
      child: Text.rich(TextSpan(style: style, children: shown), textAlign: align, key: key),
    );
  }
}
