import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/guide_mentor.dart';

void main() {
  test('يستخرج مقتطفات الدليل المتصلة بالسؤال', () {
    final hits = GuideMentor.search('كيف أصدّر بحثي من الملاحظات؟');
    expect(hits, isNotEmpty);
    expect(hits.first.score, greaterThan(0));
  });

  test('التعليمات تمنع الاختراع وتذكر خريطة التطبيق', () {
    final p = GuideMentor.systemPrompt('من أين أنزّل ترجمة؟');
    expect(p.contains('لا أعرف'), isTrue);
    expect(p.contains('التنزيلات'), isTrue);
    expect(p.contains('لا تذكر زرًّا'), isTrue);
    // خريطة الشاشات تُرسل دائمًا، لا تعتمد على الاسترجاع وحده.
    expect(p.contains('قراءة الكتاب المقدس'), isTrue);
  });

  test('سؤال خارج التطبيق لا يجد مقتطفًا', () {
    expect(GuideMentor.search('طريقة طهي الكشري'), isEmpty);
  });
}
