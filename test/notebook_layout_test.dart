import 'dart:ui';

import 'package:asfar/data/notebook_doc.dart';
import 'package:asfar/screens/notebook_pages.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const theme = NbPageTheme(
    bg: Color(0xFFFFFFFF),
    text: Color(0xFF000000),
    muted: Color(0xFF777777),
    rule: Color(0xFFDDDDDD),
    base: 17,
  );

  test('التخطيط يقسّم الصفحات بلا فقدان نص ولا تجاوز للأسفل', () {
    final body = List.generate(
      120,
      (i) => '<p>فقرة رقم $i فيها كلام عربي طويل لملء الصفحات واختبار التقسيم بينها بشكل صحيح.</p>',
    ).join();
    final doc = NbDoc.parse(['<h1>عنوان البحث</h1>$body']);
    final res = NbLayout.build(
      blocks: doc.blocks,
      t: theme,
      numbers: true,
      title: 'عنوان البحث',
      author: 'كاتب',
      authorPlace: 'below',
    );
    expect(res.pages.length, greaterThan(1));
    final text = res.pages
        .expand((p) => p.ops)
        .where((o) => o.text != null)
        .map((o) => o.text!.plainText)
        .join();
    expect(text.contains('فقرة رقم 0'), isTrue);
    expect(text.contains('فقرة رقم 119'), isTrue);
    for (final p in res.pages) {
      for (final o in p.ops) {
        if (o.text == null) continue;
        expect(o.at.dy + o.text!.height, lessThanOrEqualTo(theme.contentBottom + 1));
      }
    }
    res.dispose();
  });

  test('الصورة مع التفاف النص تُرسم ولا تُسقط النص التالي', () {
    final doc = NbDoc.parse([
      '<p style="text-align:right"><img src="data:image/png;base64,AAAA" data-align45="right" data-wrap45="wrap" style="width:42%"></p>'
          '<p>نص يلتف حول الصورة ثم يكمل تحتها في السطور التالية.</p>',
    ]);
    final res = NbLayout.build(
      blocks: doc.blocks,
      t: theme,
      numbers: true,
      title: 'ت',
      author: '',
      authorPlace: 'below',
    );
    final hasImage = res.pages.expand((p) => p.ops).any((o) => o.rect != null && o.blockIndex == 0);
    final hasText = res.pages.expand((p) => p.ops).any((o) => o.text != null && o.text!.plainText.contains('يلتف'));
    expect(hasImage, isTrue);
    expect(hasText, isTrue);
    res.dispose();
  });

  test('أرقام الصفحات تُضاف عند تفعيلها فقط', () {
    final doc = NbDoc.parse(['<p>سطر</p>']);
    final on = NbLayout.build(blocks: doc.blocks, t: theme, numbers: true, title: 'ع', author: '', authorPlace: 'below');
    final off = NbLayout.build(blocks: doc.blocks, t: theme, numbers: false, title: 'ع', author: '', authorPlace: 'below');
    expect(on.pages.first.ops.any((o) => o.number != null), isTrue);
    expect(off.pages.first.ops.any((o) => o.number != null), isFalse);
    on.dispose();
    off.dispose();
  });
}
