import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/personal.dart';
import 'package:asfar/screens/notes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('saved page renders item cards, not just the count', (t) async {
    SharedPreferences.setMockInitialValues({
      Personal.savedKey: jsonEncode({
        'folders': [{'id': 'f_default', 'name': 'مجلد رئيسي'}],
        'lists': [{'id': 'l_default', 'folderId': 'f_default', 'name': 'مقارنات مهمة'}],
        'items': [
          {'id': 'i_1', 'listId': 'l_default', 'bookId': 1, 'chapter': 1, 'verse': 1, 'range': null, 'versions': ['SVD', 'NAV'], 'baseVersion': 'SVD', 'referenceByLang': <String, String>{}, 'note': 'ملاحظة تجريبية'},
        ],
      }),
    });
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SavedScreen())));
    await t.pumpAndSettle();
    expect(find.text('ملاحظة تجريبية'), findsOneWidget);
    expect(find.text('٢ ترجمات'), findsOneWidget);
    expect(find.byIcon(Icons.open_in_new), findsOneWidget);
  });
}
