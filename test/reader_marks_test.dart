import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/reader_marks.dart';
import 'package:asfar/core/verse_marks.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('toggle, persist, reload, prune', () async {
    SharedPreferences.setMockInitialValues({});
    final m = ReaderMarks('jewish');
    await m.load();
    await m.toggle('jewish|تكوين|بركوت|1', 0, 'yellow');
    await m.toggle('jewish|تكوين|بركوت|1', 1, 'yellow');
    await m.toggle('jewish|تكوين|بركوت|1', 2, 'red');
    expect(m.of('jewish|تكوين|بركوت|1'), {0: 'yellow', 1: 'yellow', 2: 'red'});

    final m2 = ReaderMarks('jewish');
    await m2.load();
    expect(m2.of('jewish|تكوين|بركوت|1'), {0: 'yellow', 1: 'yellow', 2: 'red'});

    // note tied to the merged run, then prune after removing the run's first word
    final nk = ReaderMarks.noteKey('jewish|تكوين|بركوت|1', 'yellow', 0);
    expect(nk, 'jewish|تكوين|بركوت|1|highlight|yellow-0');
    await VerseMarks.setNote(nk, 'ملاحظة تجريبية');
    await m2.toggle('jewish|تكوين|بركوت|1', 0, 'yellow'); // remove first word of the run
    await m2.pruneNotes('jewish|تكوين|بركوت|1');
    expect((await VerseMarks.notes())[nk], isNull);
    // the red run's note key would survive; toggling last word off removes empty passage
    await m2.toggle('jewish|تكوين|بركوت|1', 2, 'red');
    await m2.toggle('jewish|تكوين|بركوت|1', 1, 'yellow');
    expect(m2.marks.containsKey('jewish|تكوين|بركوت|1'), isFalse);
  });

  test('merged spans: same color merges, different colors stay separate', () {
    final spans = readerMarkSpans(['ا', 'ب', 'ج', 'د'], {0: 'yellow', 1: 'yellow', 3: 'red'}, const TextStyle(fontSize: 16));
    // pieces: [ا ب][ ][ج][ ][د]
    final texts = spans.whereType<TextSpan>().map((s) => s.text).toList();
    expect(texts.where((t) => t == 'ا ب').length, 1);
    expect(texts.where((t) => t == 'ج').length, 1);
    expect(texts.where((t) => t == 'د').length, 1);
    final merged = spans.whereType<TextSpan>().firstWhere((s) => s.text == 'ا ب');
    expect(merged.style?.backgroundColor, ReaderMarks.hlColors['yellow']!.withValues(alpha: .45));
  });

  test('runStart finds the run start', () {
    expect(ReaderMarks.runStart({2: 'yellow', 3: 'yellow', 4: 'yellow', 6: 'red'}, 4), 2);
    expect(ReaderMarks.runStart({2: 'yellow', 3: 'red', 4: 'yellow'}, 4), 4);
  });
}
