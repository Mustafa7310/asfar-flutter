import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/core/hl_text.dart';

/// حارس عيب: التمييز في صفحات القراءة كان يستبدل النص بـCustomPaint، فسقط
/// البناء عند وجود WidgetSpan (شواهد الأعداد في القارئ) واختفت الصفحة، وتعطّل
/// الضغط على رقم العدد. الاختبار يثبت أن النصّ يُبنى ويرسم، وأن الضغط يعمل.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<InlineSpan> spansOf(TextStyle style, void Function() onTap) => [
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: SizedBox(width: 0, height: 0, key: GlobalKey()),
        ),
        TextSpan(text: '١ ', style: style.copyWith(color: const Color(0xFFFF9800)), recognizer: TapGestureRecognizer()..onTap = onTap),
        TextSpan(text: 'في البدء خلق الله السماوات والأرض. ', style: style),
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: SizedBox(width: 0, height: 0, key: GlobalKey()),
        ),
        TextSpan(text: '٢ ', style: style.copyWith(color: const Color(0xFFFF9800))),
        TextSpan(text: 'وكانت الأرض خربة وخالية. ', style: style),
      ];

  testWidgets('التمييز مع WidgetSpan: يُبنى بلا استثناء، والنصّ موجود، والضغط يعمل', (t) async {
    const style = TextStyle(fontSize: 19, height: 2.2);
    var taps = 0;
    final plain = '١ في البدء خلق الله السماوات والأرض. ٢ وكانت الأرض خربة وخالية. ';
    final at = plain.indexOf('خلق');
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          HlText(spans: spansOf(style, () => taps++), align: TextAlign.start, style: style, runs: [(start: at, end: at + 3, color: const Color(0xCC22C55E))]),
        ]),
      ),
    ));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // النصّ نفسه مرسوم داخل RichText حقيقي (لا CustomPaint يحلّ محلّه).
    final paragraphs = find.byType(RichText).evaluate().map((e) => e.renderObject as RenderParagraph).toList();
    final para = paragraphs.firstWhere((p) => p.text.toPlainText().contains('خلق الله'));
    // شاهد العدد الـWidgetSpan يظهر في النصّ كحرف بديل؛ نستثنيه ونقارن الكلام.
    expect(para.text.toPlainText().replaceAll('\uFFFC', '').trim(), plain.trim());
    // صناديق التمييز مرسومة تحته.
    expect(find.byType(CustomPaint), findsWidgets);

    // الضغط على رقم العدد يصل إلى الـrecognizer (كان لا يعمل قبل الإصلاح).
    final i = para.text.toPlainText().indexOf('١');
    final boxes = para.getBoxesForSelection(TextSelection(baseOffset: i, extentOffset: i + 1));
    expect(boxes, isNotEmpty);
    await t.tapAt(para.localToGlobal(boxes.first.toRect().center));
    await t.pumpAndSettle();
    expect(taps, 1);
  });
}
