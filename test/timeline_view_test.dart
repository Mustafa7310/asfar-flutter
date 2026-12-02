import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/timeline_data.dart';
import 'package:asfar/screens/timeline.dart';

void main() {
  test('store unifies old tracks and points into the five-source model', () {
    final items = TimelineStore.items();
    expect(items.where((x) => x.type == 'event'), isNotEmpty);
    expect(items.where((x) => x.type == 'place'), isNotEmpty);
    // كل مصدر من الخمسة ممثل في البيانات الحالية
    for (final s in tlSources) {
      expect(items.any((x) => x.src == s.id), isTrue, reason: s.id);
    }
  });

  test('filtered applies source, type and query', () {
    expect(TimelineStore.filtered(src: 'quran').every((x) => x.src == 'quran'), isTrue);
    expect(TimelineStore.filtered(type: 'place').every((x) => x.type == 'place'), isTrue);
    final q = TimelineStore.filtered(query: 'البخاري');
    expect(q, isNotEmpty);
    expect(q.every((x) => '${x.name} ${x.note}'.contains('البخاري')), isTrue);
  });

  testWidgets('timeline screen has source/type filters, merged toggle and colored legend', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: TimelineView(onClose: () {}, onConcepts: () {}))));
    await t.pumpAndSettle();
    expect(find.text('المصدر: الكل'), findsOneWidget);
    expect(find.text('النوع: الكل'), findsOneWidget);
    expect(find.text('مدمج'), findsOneWidget);
    expect(find.text('القرآن الكريم'), findsWidgets); // وسيلة الإيضاح
    // فتح منتقي المصدر
    await t.tap(find.text('المصدر: الكل'));
    await t.pumpAndSettle();
    expect(find.text('تصنيف المصدر'), findsOneWidget);
    await t.tap(find.text('التقليد الكنسي').last);
    await t.pumpAndSettle();
    expect(find.text('المصدر: التقليد الكنسي'), findsOneWidget);
    // الخط المدمج
    await t.tap(find.text('مدمج'));
    await t.pumpAndSettle();
    expect(find.text('مدمج'), findsOneWidget);
    // الخريطة
    await t.tap(find.text('الخريطة'));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });
}
