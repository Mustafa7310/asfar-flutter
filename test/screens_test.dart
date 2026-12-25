import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/parallels.dart';
import 'package:asfar/screens/concepts.dart';
import 'package:asfar/core/theme.dart';

Widget wrap(Widget w) => MaterialApp(theme: asfarTheme(), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('parallels list, detail, editor', (t) async {
    await t.pumpWidget(wrap(const ParallelsScreen()));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('إبراهيم وتكسير الأصنام'), findsOneWidget);
    await t.tap(find.text('إبراهيم وتكسير الأصنام'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('تعديل'), findsOneWidget);
    await t.tap(find.text('تعديل'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('تعديل المجموعة'), findsOneWidget);
    await t.ensureVisible(find.text('حفظ'));
    await t.pump();
    await t.tap(find.text('حفظ'));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('استرجاع الأصل'), findsOneWidget);
  });
  testWidgets('concepts list, detail, timeline', (t) async {
    await t.pumpWidget(wrap(const ConceptsScreen()));
    await t.pump(const Duration(milliseconds: 300));
    // الشاشة تفتح على تبويبات الأديان، وقائمة الموضوعات خلف زر «الموضوعات والخط الزمني».
    await t.tap(find.text('الموضوعات والخط الزمني'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('الله وصفاته'), findsOneWidget);
    await t.tap(find.text('الخط الزمني'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('التوراة (الأسفار الخمسة)'), findsOneWidget);
    await t.tap(find.text('الخريطة'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tapAt(const Offset(300, 300));
    await t.pump();
    await t.tap(find.text('رجوع'));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('الله وصفاته'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('نصوص محورية'), findsOneWidget);
  });
}
