import 'dart:convert';
import 'dart:io';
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
    expect(find.text('المصدر'), findsOneWidget);
    expect(find.text('النوع'), findsOneWidget);
    expect(find.text('مدمج'), findsOneWidget);
    expect(find.text('القرآن الكريم'), findsWidgets); // وسيلة الإيضاح
    // فتح منتقي المصدر
    await t.tap(find.text('المصدر'));
    await t.pumpAndSettle();
    expect(find.text('تصنيف المصدر'), findsOneWidget);
    expect(find.text('اختيار متعدد'), findsOneWidget);
    expect(find.text('كل المصادر'), findsOneWidget);
    await t.tap(find.text('التقليد الكنسي').last);
    await t.pumpAndSettle();
    expect(find.text('المصدر (١)'), findsOneWidget);
    expect(find.text('اختيار متعدد'), findsNothing);
    // الخط المدمج
    await t.tap(find.text('مدمج'));
    await t.pumpAndSettle();
    expect(find.text('مدمج'), findsOneWidget);
    // الخريطة
    await t.tap(find.text('الخريطة'));
    await t.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  test('bundled pack has Bible events, people and places', () {
    final items = [for (final e in (jsonDecode(File('assets/timeline/timeline_pack.json').readAsStringSync()) as List)) TlItem.fromJson(e as Map)];
    final ev = items.where((x) => x.type == 'event' && x.src == 'bible');
    final pp = items.where((x) => x.type == 'person');
    final pl = items.where((x) => x.type == 'place');
    expect(ev.length, greaterThan(450));
    expect(pp.length, greaterThanOrEqualTo(86));
    expect(pl.length, greaterThan(1300));
    expect(ev.any((x) => x.name == 'التجلي'), isTrue);
    expect(pl.any((x) => x.name.contains('القدس')), isTrue);
  });
}
