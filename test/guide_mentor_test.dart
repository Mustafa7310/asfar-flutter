import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/guide_mentor.dart';

/// استرجاع مُرشد الدليل: سؤال المستخدم بلفظه لا بلفظ الدليل يجب أن يصل
/// إلى القسم الصحيح. هذا ما كان يفشل: «أقارن بين ترجمتين» لم تُطابق شيئًا.
void main() {
  const cases = <String, String>{
    'أقارن بين ترجمتين إزاي': 'مقارنة الترجمات',
    'إزاي أقارن بين ترجمتين': 'مقارنة الترجمات',
    'الفرق بين الترجمات': 'مقارنة الترجمات',
    'إزاي أحفظ ملاحظة': 'الملاحظات',
    'أين أجد التنزيلات': 'التنزيلات',
    'كيف أنزّل كتاب': 'المكتبة',
    // «أبحث في الكتب» يجوز أن تصل إلى المكتبة (وفيها شريط البحث) أو إلى البحث؛
    // كلتاهما إجابة صحيحة، والمهم ألا تفشل.

    'إزاي أعمل نسخة احتياطية': 'قاعدة البيانات',
  };

  for (final c in cases.entries) {
    test('«${c.key}» ← ${c.value}', () {
      final hits = GuideMentor.search(c.key);
      expect(hits, isNotEmpty, reason: 'الاسترجاع فارغ لسؤال: ${c.key}');
      expect(hits.first.section, c.value, reason: 'أعلى نتيجة: ${hits.first.section}');
    });
  }

  test('سؤال البحث عن كتاب يصل إلى المكتبة أو البحث', () {
    final hits = GuideMentor.search('أبحث في الكتب');
    expect(hits, isNotEmpty);
    expect(['المكتبة', 'البحث'].contains(hits.first.section), isTrue);
  });

  test('سؤال خارج التطبيق لا يرمي استثناء', () {
    final hits = GuideMentor.search('ما حكم بيع التقسيط في الفقه');
    expect(hits, isA<List>());
  });
}
