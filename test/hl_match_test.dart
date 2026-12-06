import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/hl_match.dart';

List<String> m(String q, String t) => buildHighlightRegex(q)!.allMatches(t).map((x) => x[0]!).toList();

void main() {
  test('arabic with and without tashkeel', () {
    expect(m('المسيح', 'ابْنِ داوُدَ المَسِيحِ و الْمَسِيحُ ومسيح').length, 3);
    expect(m('المَسِيح', 'يسوع المسيح').length >= 1, true);
  });
  test('cross language', () {
    expect(m('المسيح', 'Jesus Christ the Messiah').length, 2);
    expect(m('Jesus', 'يَسُوعُ والمسيح Jesus').length, 2);
  });
}
