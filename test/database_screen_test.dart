import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/database.dart';

void main() {
  testWidgets('database screen builds with its buttons', (t) async {
    SharedPreferences.setMockInitialValues({'asfar_verse_notes_v1': '{}'});
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: DatabaseScreen())));
    for (var i = 0; i < 4; i++) { await t.pump(const Duration(milliseconds: 300)); }
    expect(t.takeException(), isNull);
    expect(find.text('تنزيل نسخة احتياطية شاملة'), findsOneWidget);
    expect(find.text('استيراد ملف نسخة'), findsOneWidget);
    expect(find.text('استيراد النسخة من الرابط'), findsOneWidget);
  });
}
