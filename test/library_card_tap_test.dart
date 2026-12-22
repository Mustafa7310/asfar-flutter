import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/screens/library_cards.dart';

/// بطاقة المكتبة: النقر في أي موضع منها يفتحها (لا منطقة نقر ضيقة).
void main() {
  testWidgets('بطاقة المكتبة تستجيب للنقر في الوسط وعلى الحاشية', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: LibraryCard(
              name: 'مكتبة لمحاورة النصارى والرد على شبهاتهم',
              meta: '124 ملف',
              letter: 'مح',
              trailing: [IconButton(onPressed: () {}, icon: const Icon(Icons.info_outline))],
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    ));
    final card = find.byType(LibraryCard);
    final box = tester.getRect(card);
    // وسط البطاقة (حيث النص)
    await tester.tapAt(Offset(box.left + box.width * .45, box.center.dy));
    expect(taps, 1, reason: 'النقر على النص لا يفتح البطاقة');
    // حاشية البطاقة
    await tester.tapAt(Offset(box.left + box.width * .5, box.top + 3));
    expect(taps, 2, reason: 'النقر على حاشية البطاقة لا يفتحها');
  });
}
