import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/reader_marks.dart';
import 'package:asfar/core/hl_text.dart';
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

  test('التمييز: لوحة واحدة وشفافية واحدة ومدى واحد لكل لون', () {
    // اللوحة والشفافية من VerseMarks وحدهما، ولا نسخة ثانية في أي شاشة.
    expect(ReaderMarks.hlColors['yellow'], VerseMarks.palette['yellow']);
    expect(VerseMarks.hlColor('yellow'), VerseMarks.palette['yellow']!.withValues(alpha: VerseMarks.highlightAlpha));
    expect(VerseMarks.hlColor(null), isNull);

    final spans = <InlineSpan>[
      TextSpan(text: 'ا ب ', style: TextStyle(backgroundColor: VerseMarks.hlColor('yellow'))),
      const TextSpan(text: 'ج'),
    ];
    final runs = HlText.runsOf(spans);
    expect(runs.length, 1);
    expect(runs.first.start, 0);
    expect(runs.first.end, 4);
    // الخلفية المسطّحة تُزال من النص المرسوم، فالمستطيل المستدير هو ما يظهر.
    expect((HlText.stripped(spans).first as TextSpan).style?.backgroundColor, const Color(0x00000000));
  });

  test('الأسماء القديمة تُرحَّل إلى اللوحة الحالية', () {
    expect(VerseMarks.normalizeColor('yellow'), 'yellow');
    expect(VerseMarks.normalizeColor('#FACC15'), 'yellow');
    expect(VerseMarks.normalizeColor('amber'), 'yellow');
    expect(VerseMarks.normalizeColor(null), 'yellow');
    expect(VerseMarks.normalizeColor('rose'), 'pink');
  });

  test('runStart finds the run start', () {
    expect(ReaderMarks.runStart({2: 'yellow', 3: 'yellow', 4: 'yellow', 6: 'red'}, 4), 2);
    expect(ReaderMarks.runStart({2: 'yellow', 3: 'red', 4: 'yellow'}, 4), 4);
  });
}
