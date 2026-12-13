import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/concepts_pack.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('حزمة المفاهيم: كل شاهد له مرجع مفهوم، ولا رأي بلا مصدر، ولا نفي في الإسلام', () {
    final raw = File('assets/concepts.json').readAsStringSync();
    final p = ConceptsPack.parse(raw);
    expect(p.concepts.length, greaterThanOrEqualTo(6));
    expect(p.dropped, isEmpty, reason: p.dropped.join(' | '));
    for (final c in p.concepts) {
      expect(c.evidences, isNotEmpty, reason: c.title);
      for (final e in c.evidences) {
        expect(e.parsed, isNotNull, reason: '${c.title}: ${e.ref}');
      }
      for (final v in c.views) {
        expect(v.source.trim(), isNotEmpty, reason: '${c.title}: ${v.holder}');
        expect(v.holder.trim(), isNotEmpty);
      }
      if (c.religion == 'islam') expect(c.refutations, isEmpty, reason: c.title);
    }
    final div = p.concepts.firstWhere((c) => c.id == 'christianity-divinity');
    expect(div.refutations.length, greaterThanOrEqualTo(5));
    final tw = p.concepts.firstWhere((c) => c.id == 'islam-tawhid');
    expect(tw.views.first.status, 'adopted');
  });
}
