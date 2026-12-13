import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/concepts_pack.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('حزمة المفاهيم: كل شاهد له مرجع مفهوم، ولا رأي بلا مصدر، ولا نفي في الإسلام', () {
    final raw = File('assets/concepts.json').readAsStringSync();
    final p = ConceptsPack.parse(raw);
    expect(p.concepts.length, greaterThanOrEqualTo(100));
    expect(p.dropped, isEmpty, reason: p.dropped.join(' | '));
    for (final c in p.concepts) {
      if (c.status == 'solid') expect(c.evidences, isNotEmpty, reason: c.title);
      for (final e in c.evidences) {
        expect(e.parsed, isNotNull, reason: '${c.title}: ${e.ref}');
      }
      for (final v in c.views) {
        expect(v.source.trim(), isNotEmpty, reason: '${c.title}: ${v.holder}');
        expect(v.holder.trim(), isNotEmpty);
      }
      if (c.religion == 'islam') expect(c.refutations, isEmpty, reason: c.title);
      if (c.status == 'solid' &&
          const {'christianity-divinity', 'christianity-trinity', 'christianity-salvation',
                 'christianity-nature', 'judaism-shema', 'judaism-mashiach', 'judaism-torah'}.contains(c.id)) {
        expect(c.refutations, isNotEmpty, reason: 'لا بد من نصوص تبطله: ${c.title}');
      }
      for (final v in c.views) {
        if (v.sourceRef.isNotEmpty) expect(v.parsedRef, isNotNull, reason: '${c.title}: ${v.holder}');
      }
    }
    final div = p.concepts.firstWhere((c) => c.id == 'christianity-divinity');
    expect(div.refutations.length, greaterThanOrEqualTo(5));
    final tw = p.concepts.firstWhere((c) => c.id == 'islam-tawhid');
    expect(tw.views.first.status, 'adopted');
    final torah = p.concepts.firstWhere((c) => c.id == 'judaism-torah');
    expect(torah.views.where((v) => v.parsedRef != null), isNotEmpty);
    expect(p.concepts.firstWhere((c) => c.id == 'judaism-torah').refutations, isNotEmpty);
    expect(p.concepts.where((c) => c.status == 'in_progress'), isNotEmpty);
    expect(p.completedCount + p.inProgressCount, p.concepts.length);
    for (final c in p.concepts) {
      for (final v in c.views) {
        if (v.status == 'solid' || v.status == 'adopted') continue;
        expect(v.status, 'needs_verification', reason: '${c.title}: ${v.holder}');
      }
    }
  });
}
