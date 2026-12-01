import 'package:asfar/screens/compare.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('diffWords aligns equal words and marks additions', () {
    final r = CompareScreenState.diffWords('هذا نص بسيط للتجربة', 'هذا نص آخر للتجربة جديد', true);
    expect(r.map((w) => w.$1).join(' '), 'هذا نص آخر للتجربة جديد');
    expect(r.map((w) => w.$2).toList(), [false, false, true, false, true]);
  });

  test('diffWords normalizes Arabic (diacritics, alef, ya, ta marbuta)', () {
    final r = CompareScreenState.diffWords('الرَّحْمَٰنِ', 'الرحمن', true);
    expect(r.single.$2, false);
    final r2 = CompareScreenState.diffWords('كلمة', 'كلمہ', true);
    expect(r2.single.$2, true); // U+06D2 is not normalized by the page either
  });

  test('diffWords non-arabic is case and punctuation insensitive', () {
    final r = CompareScreenState.diffWords('In the beginning, God', 'in the beginning god created', false);
    expect(r.map((w) => w.$2).toList(), [false, false, false, false, true]);
  });
}
