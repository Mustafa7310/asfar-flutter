import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/refs.dart';

void main() {
  test('every curated ref round-trips through the editor text', () {
    final d = ParallelsData.instance;
    final all = [for (final s in d.sets) ...(s['items'] as List).map((x) => Ref.fromJson(x as Map)), for (final l in d.concepts.values) ...l];
    var n = 0;
    for (final r in all) {
      if (r.c == 'external') continue;
      n++;
      final back = parseRef(refEditorText(r));
      expect(back, isNotNull, reason: refEditorText(r));
      expect(back!.c, r.c, reason: refEditorText(r));
      if (r.c == 'bible') { expect([back.b, back.ch, back.v1, back.v2], [r.b, r.ch, r.v1, r.v2 == r.v1 ? r.v1 : r.v2], reason: refEditorText(r)); }
      if (r.c == 'quran') { expect([back.s, back.a1, back.a2], [r.s, r.a1, r.a2], reason: refEditorText(r)); }
    }
    print('checked $n');
    expect(parseRef('يو 3:16')!.b, 43);
    expect(parseRef('البقرة 255')!.s, 2);
    expect(parseRef('q 2:255')!.a1, 255);
    expect(parseRef('1 كو 13:4-7')!.b, 46);
    expect(parseRef('صحيح البخاري 6018')!.c, 'hadith');
    expect(parseRef('sefaria: Pirkei Avot 1:2')!.c, 'sefaria');
    expect(markRegex('الغراب').hasMatch('فَبَعَثَ اللَّهُ غُرَابًا'), false);
    expect(markRegex('الله').hasMatch('فَبَعَثَ اللَّهُ غُرَابًا'), true);
  });
}
