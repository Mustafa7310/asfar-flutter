import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/at_insert.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('typing @ after a space opens the source picker', (t) async {
    SharedPreferences.setMockInitialValues({});
    final ctl = TextEditingController();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AtInsertField(controller: ctl))));
    await t.enterText(find.byType(TextField), 'تجربة @');
    await t.pumpAndSettle();
    expect(find.text('مصدر الاقتباس'), findsOneWidget);
  });

  testWidgets('@ at line start opens the picker; mid-word does not', (t) async {
    SharedPreferences.setMockInitialValues({});
    final ctl = TextEditingController();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AtInsertField(controller: ctl))));
    await t.enterText(find.byType(TextField), 'abc@');
    await t.pumpAndSettle();
    expect(find.text('مصدر الاقتباس'), findsNothing);
    await t.enterText(find.byType(TextField), '@');
    await t.pumpAndSettle();
    expect(find.text('مصدر الاقتباس'), findsOneWidget);
  });
}
