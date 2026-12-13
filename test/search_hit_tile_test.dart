import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/theme.dart';
import 'package:asfar/screens/home.dart';

const _snippet = 'إِذْ قَالَتِ الْمَلَائِكَةُ يَا مَرْيَمُ إِنَّ اللَّهَ يُبَشِّرُكِ بِكَلِمَةٍ مِنْهُ اسْمُهُ الْمَسِيحُ عِيسَى ابْنُ مَرْيَمَ وَجِيهًا فِي الدُّنْيَا وَالْآخِرَةِ وَمِنَ الْمُقَرَّبِينَ';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpTile(WidgetTester t, {required bool withIcons, VoidCallback? onTap, VoidCallback? onRead}) async {
    SharedPreferences.setMockInitialValues({});
    await ThemeController.instance.load();
    await t.pumpWidget(MaterialApp(
      theme: asfarTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: SearchHitTile(
                where: 'سورة آل عمران 45',
                withIcons: withIcons,
                onTap: onTap,
                onRead: onRead,
                snippet: const KeyedSubtree(
                  key: ValueKey('snippet'),
                  child: Text(_snippet, style: TextStyle(fontSize: 15, height: 1.8)),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    await t.pump();
  }

  testWidgets('result text spans the whole card width, not a column beside the icons', (t) async {
    await pumpTile(t, withIcons: true);
    final w = t.getSize(find.byKey(const ValueKey('snippet'))).width;
    // 400 - 24 (حاشا البطاقة) = 376 كامل العرض؛ العمود القديم كان 296 بعد طرح الأيقونتين
    expect(w, closeTo(376, 1));
    expect(w, greaterThan(296 + 40));
  });

  testWidgets('both icons stay 36x36 and tappable', (t) async {
    var compared = 0, read = 0;
    await pumpTile(t, withIcons: true, onTap: () => compared++, onRead: () => read++);
    final boxes = find.byType(SizedBox).evaluate().where((e) {
      final s = e.widget as SizedBox;
      return s.width == 36 && s.height == 36;
    }).toList();
    expect(boxes.length, 2);
    await t.tap(find.byType(SizedBox).at(0));
    await t.pump();
    expect(compared + read, greaterThan(0));
  });

  testWidgets('without icons the text still fills the card', (t) async {
    await pumpTile(t, withIcons: false);
    expect(t.getSize(find.byKey(const ValueKey('snippet'))).width, closeTo(376, 1));
  });
}
