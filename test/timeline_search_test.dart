import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/timeline.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('timeline search bar filters events by name', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: TimelineView(onClose: () {}, onConcepts: () {}))));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.search), findsOneWidget);
    await t.enterText(find.byType(TextField), '___لا_يوجد___');
    await t.pumpAndSettle();
    expect(find.text('لا نتائج مطابقة.'), findsOneWidget);
  });
}
