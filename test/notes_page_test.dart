import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/personal.dart';
import 'package:asfar/screens/notes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('notes page renders with a note + highlight (orElse reified-generic regression)', (t) async {
    SharedPreferences.setMockInitialValues({
      Personal.notesKey: jsonEncode({'quran|1|1|1': 'ملاحظة'}),
      Personal.noteDatesKey: jsonEncode({'quran|1|1|1': 1700000000000}),
      Personal.highlightsKey: jsonEncode({'quran|1|1|2': 'yellow'}),
    });
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: NotesScreen())));
    await t.pumpAndSettle();
    expect(find.text('تعذر عرض صفحة الملاحظات'), findsNothing);
    expect(find.text('ملاحظة'), findsWidgets);
  });
}
