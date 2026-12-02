import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/abd.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('top bar: new-chat icon sits next to settings on the left side', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AbdScreen(onBack: () {}))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final edit = find.byIcon(Icons.edit_outlined);
    final settings = find.byIcon(Icons.settings_outlined);
    final menu = find.byIcon(Icons.menu);
    expect(edit, findsOneWidget);
    expect(settings, findsOneWidget);
    expect(menu, findsOneWidget);
    // RTL: left side = smaller dx. edit + settings on the left, menu on the right.
    final dxEdit = t.getTopLeft(edit).dx, dxSettings = t.getTopLeft(settings).dx, dxMenu = t.getTopLeft(menu).dx;
    expect(dxEdit, lessThan(dxMenu));
    expect(dxSettings, lessThan(dxMenu));
  });

  testWidgets('composer has no tracks pill and send button points left', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AbdScreen(onBack: () {}))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('مسارات العبد'), findsNothing);
    final send = find.byIcon(Icons.send_rounded);
    expect(send, findsOneWidget);
    final icon = t.widget<Icon>(send);
    expect(icon.textDirection, TextDirection.rtl);
  });
}
