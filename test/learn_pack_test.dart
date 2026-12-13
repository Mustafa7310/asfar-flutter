import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/learn_pack.dart';
import 'package:asfar/data/refs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('حزمة التعلّم: كل درس بمصدر، وكل خطوة تامة، وكل مرجع يُفهم', () {
    final raw = File('assets/learn.json').readAsStringSync();
    final p = LearnPack.parse(raw);
    expect(p.dropped, isEmpty, reason: p.dropped.join(' | '));
    expect(p.courses, isNotEmpty);
    var lessons = 0, steps = 0, refs = 0;
    for (final c in p.courses) {
      expect(c.title.trim(), isNotEmpty);
      for (final u in c.units) {
        expect(u.lessons, isNotEmpty, reason: u.title);
        for (final l in u.lessons) {
          lessons++;
          expect(l.source.trim(), isNotEmpty, reason: 'درس بلا مصدر: ${l.title}');
          for (final s in l.steps) {
            steps++;
            expect(LearnStep.kinds.contains(s.kind), isTrue);
            for (final r in s.refs) {
              refs++;
              expect(parseRef(r), isNotNull, reason: 'مرجع غير مفهوم: $r');
            }
          }
          expect(l.exercises, greaterThan(0), reason: 'درس بلا تمرين: ${l.title}');
        }
      }
    }
    expect(lessons, greaterThanOrEqualTo(5));
    expect(steps, greaterThan(15));
    expect(refs, greaterThan(0));
    final kinds = <String>{};
    for (final c in p.courses) {
      for (final u in c.units) {
        for (final l in u.lessons) {
          for (final s in l.steps) {
            kinds.add(s.kind);
          }
        }
      }
    }
    expect(kinds, containsAll(LearnStep.kinds));
  });

  test('خطوة ناقصة تُسقط وتُذكر', () {
    const bad = '{"version":1,"courses":[{"id":"c","title":"ت","units":[{"id":"u","title":"و","lessons":['
        '{"id":"l","title":"د","source":"مصدر","steps":[{"kind":"choice","prompt":"س","options":["أ"]}]}]}]}]}';
    final p = LearnPack.parse(bad);
    expect(p.courses, isEmpty);
    expect(p.dropped, isNotEmpty);
  });
}
