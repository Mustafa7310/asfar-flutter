import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/library_answer.dart';

void main() {
  const sample = 'بسم الله الرحمن الرحيم. الحمد لله رب العالمين، الرحمن الرحيم، مالك يوم الدين. '
      'إياك نعبد وإياك نستعين، اهدنا الصراط المستقيم.';

  test('المقطع حول الكلمة لا يزيد عن الحد ويحتويها', () {
    final w = passageWindow(sample, ['الصراط'], 40);
    expect(w.length, lessThanOrEqualTo(40));
    expect(w.contains('الصراط'), isTrue);
  });

  test('نص أقصر من الحد يُعاد كما هو', () {
    expect(passageWindow(sample, ['الله'], 5000), sample);
  });

  test('كلمة غير موجودة: المقطع من البداية بلا استثناء', () {
    final w = passageWindow(sample, ['قققققق'], 30);
    expect(w.length, 30);
    expect(sample.startsWith(w), isTrue);
  });

  test('نصّ الوضع يذكر الشواهد وقواعد الالتزام بها', () {
    const p = LibraryPassage(bookId: 'b1', title: 'الكتاب', author: 'المؤلف', page: 12, text: 'نص الصفحة');
    final s = libraryPrompt([p]);
    expect(s, contains('«الكتاب» — المؤلف — ص 12'));
    expect(s, contains('نص الصفحة'));
    expect(s, contains('المصدر الوحيد المسموح'));
    expect(s, contains('لا تخترع'));
  });

  test('لا شواهد: لا نصّ وضع، ورسالة الاعتذار صريحة', () {
    expect(libraryPrompt(const []), isEmpty);
    expect(libraryEmptyMessage, contains('لم أجد في مكتبتك'));
  });
}
