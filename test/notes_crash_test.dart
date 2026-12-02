import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/notes.dart';

void main() {
  testWidgets('notes screen builds without throwing', (t) async {
    SharedPreferences.setMockInitialValues({
      'asfar_verse_notes_v1': '{"SVD|1|1|1":"ملاحظة تجريبية","AI|0|1700000000000|1":"نوتة حرة"}',
      'asfar_verse_note_dates_v1': '{"SVD|1|1|1":1700000000000}',
      'asfar_lexical_notes_v1': '[]',
      'asfar_notes_meta_v45': '{}',
    });
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: NotesScreen())));
    for (var i = 0; i < 6; i++) { await t.pump(const Duration(seconds: 1)); }
    // exercise tab switches if present
    final tabs = find.byType(Tab);
    if (tabs.evaluate().isNotEmpty) {
      await t.tap(tabs.last);
      for (var i = 0; i < 4; i++) { await t.pump(const Duration(seconds: 1)); }
    }
    expect(t.takeException(), isNull);
  });
}
