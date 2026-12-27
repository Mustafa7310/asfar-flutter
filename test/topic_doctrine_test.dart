import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/search_engine.dart';

void main() {
  test('المواضيع العقيدية الجديدة تُطابق ألفاظها العربية والإنجليزية', () {
    for (final q in ['التثليث', 'الثالوث', 'trinity']) {
      final t = topicTermsFor(q);
      expect(t.topics, contains('التثليث والثالوث'), reason: 'سؤال: $q');
    }
  });

  test('الفداء والصلب وبولس والتحريف لهم مواضيع', () {
    expect(topicTermsFor('الفداء').topics, contains('الصلب والفداء'));
    expect(topicTermsFor('الصليب').topics, contains('الصلب والفداء'));
    expect(topicTermsFor('تحريف الكتاب المقدس').topics, contains('تحريف الكتاب المقدس'));
    expect(topicTermsFor('بولس').topics, contains('نقد بولس والرسائل'));
  });

  test('سؤال بلا صلة لا يفتح موضوعًا عقيديًا', () {
    final t = topicTermsFor('كيف أستبدل بطارية سيارتي');
    expect(t.topics, isEmpty);
  });
}
