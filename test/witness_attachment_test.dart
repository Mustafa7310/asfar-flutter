import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/at_insert.dart';

void main() {
  test('sourceName maps witness tokens to their reading section', () {
    expect(AtInsert.sourceName('[[QURAN|2|255|البقرة]]'), 'القرآن الكريم');
    expect(AtInsert.sourceName('[[WITNESS|SVD|1|1|1|SVD]]'), 'الكتاب المقدس');
    expect(AtInsert.sourceName('[[QUOTE28|%7B%22source%22%3A%22sunna%22%2C%22label%22%3A%22x%22%7D]]'), 'كتب السنة');
    expect(AtInsert.sourceName('[[QUOTE28|%7B%22source%22%3A%22church%22%2C%22label%22%3A%22x%22%7D]]'), 'التقليد الكنسي');
    expect(AtInsert.sourceName('نص عادي'), 'شاهد نصي');
  });

  test('tokenLabel + parseTextToken round-trip', () {
    expect(AtInsert.tokenLabel('[[QURAN|2|255|البقرة]]'), contains('البقرة'));
    final p = AtInsert.parseTextToken('[[WITNESS|SVD|43|3|16|SVD]]');
    expect(p, isNotNull);
    expect(p!.$1, 'WITNESS');
    expect(p.$2, ['SVD', '43', '3', '16', 'SVD']);
    expect(AtInsert.parseTextToken('[[CHAT|1|t]]'), isNull);
  });
}
