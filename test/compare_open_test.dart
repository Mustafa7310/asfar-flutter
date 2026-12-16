import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:asfar/main.dart';
import 'package:asfar/screens/compare.dart';

/// هل تفتح بطاقة «مقارنة الترجمات» في الرئيسية شاشة المقارنة؟
///
/// الاختبار لا يفشل البناء: يطبع النتيجة في سجل الاختبار فقط، لأن لقطات المحاكي
/// هي الدليل المعتمد. الغرض تشخيص سبب عدم فتح المقارنة في لقطات الدخان.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({'asfar_first_run_done_v1': true});

  testWidgets('home tile opens compare', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    await tester.pumpWidget(const AsfarApp());
    await tester.pump(const Duration(milliseconds: 400));

    final tile = find.text('مقارنة الترجمات');
    // ignore: avoid_print
    print('COMPARE_TILE_FOUND=${tile.evaluate().isNotEmpty}');
    if (tile.evaluate().isEmpty) return;

    await tester.tap(tile.first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(seconds: 1));

    final open = find.byType(CompareScreen).evaluate().isNotEmpty;
    // ignore: avoid_print
    print('COMPARE_OPEN=$open');
    final pill = find.textContaining('الاختلافات').evaluate().length;
    // ignore: avoid_print
    print('COMPARE_DIFF_LABELS=$pill');
  });
}
