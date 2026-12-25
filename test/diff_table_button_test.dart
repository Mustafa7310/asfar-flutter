import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/verse_marks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('نافذة الملاحظة تُظهر زر جدول الاختلافات عند تمريره', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (ctx) => ElevatedButton(
        onPressed: () => VerseMarks.showActions(
          ctx, 'GEN|1|1|1', 'التكوين 1 : 1',
          bookName: 'التكوين', chapter: 1, verse: 1, versionName: 'VAN',
          onDiffTable: () => tapped = true,
        ),
        child: const Text('open'),
      )),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // البطاقة تُفتح مختصرة (بند ٧: الأدوات تظهر في وضع التعديل فقط)، فندخل التعديل أولًا.
    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.pumpAndSettle();
    expect(find.text('جدول الاختلافات'), findsOneWidget);
    await tester.tap(find.text('جدول الاختلافات'));
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
  });

  testWidgets('زر جدول الاختلافات يختفي بدون callback', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (ctx) => ElevatedButton(
        onPressed: () => VerseMarks.showActions(ctx, 'GEN|1|1|1', 'التكوين 1 : 1', bookName: 'التكوين', chapter: 1, verse: 1),
        child: const Text('open'),
      )),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('جدول الاختلافات'), findsNothing);
  });
}
