import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/ai_markdown.dart';

void main() {
  testWidgets('table renders bigger text wrapped within message width', (t) async {
    const md = '| اللفظ | العبرية | المعنى الشرحي المفصل للكلمة |\n| --- | --- | --- |\n| شالوم | שלום | السلام والتمام والكمال في كل شيء |\n| ملك | מלך | الملك صاحب السلطان العظيم على شعبه |';
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: 320, child: AiMarkdown(md))))));
    await t.pumpAndSettle();
    await expectLater(find.byType(AiMarkdown), matchesGoldenFile('../out/table_visual.png'));
  });
}
