import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/data/bolls_repo.dart';
import 'package:asfar/data/note_topics.dart';
import 'package:asfar/data/parallels_store.dart';

void main() {
  test('bolls parse', () {
    final m = BollsRepo.parse('[{"pk":1,"verse":1,"text":"<S>123</S>أَرْفَعُ <sup>a</sup>عَيْنَيَّ &nbsp;  "},{"pk":2,"verse":0,"text":"x"}]');
    expect(m, {1: 'أَرْفَعُ عَيْنَيَّ'});
  });
  test('note topics round trip in the page format', () async {
    SharedPreferences.setMockInitialValues({});
    final k = NoteTopics.noteKey('SVD', 43, 3, 16);
    expect(k, 'SVD|43|3|16');
    await NoteTopics.toggle(k, 'الله وصفاته');
    await NoteTopics.toggle(k, 'المحبة');
    expect(await NoteTopics.tags(k), ['الله وصفاته', 'المحبة']);
    expect(await ParallelsStore.noteCount('الله وصفاته'), 1);
    await NoteTopics.addCustomTopic('المحبة');
    expect(await NoteTopics.all(), contains('المحبة'));
    expect(await NoteTopics.noteKeysFor('المحبة'), [k]);
    await NoteTopics.deleteCustomTopic('المحبة');
    expect(await NoteTopics.tags(k), ['الله وصفاته']);
    await NoteTopics.removeNote(k);
    expect(await ParallelsStore.noteCount('الله وصفاته'), 0);
  });
}
