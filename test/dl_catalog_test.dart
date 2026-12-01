import 'package:asfar/data/beblia_repo.dart';
import 'package:asfar/data/dl_catalog.dart';
import 'package:asfar/data/translation_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BebliaRepo.parseAll parses books, chapters and verses', () {
    final xml = '<t><BIBLEBOOK bnumber="1" bname="Genesis"><CHAPTER cnumber="1"><VERSE vnumber="1">In the beginning &amp; more</VERSE><VERSE vnumber="2">  </VERSE></CHAPTER><CHAPTER cnumber="2"><VERSE vnumber="1">Second</VERSE></CHAPTER></BIBLEBOOK><BIBLEBOOK bnumber="40" bname="Matthew"><CHAPTER cnumber="1"><VERSE vnumber="1">Book of the genealogy</VERSE></CHAPTER></BIBLEBOOK></t>';
    final all = BebliaRepo.parseAll(xml);
    expect(all.keys, [1, 40]);
    expect(all[1]![1]![1], 'In the beginning & more');
    expect(all[1]![1]!.containsKey(2), isFalse); // empty verse dropped
    expect(all[1]![2]![1], 'Second');
    expect(all[40]![1]![1], 'Book of the genealogy');
  });

  test('catalog has the 0.11.0 groups and key editions', () {
    final groups = {for (final v in dlVersions) v.group};
    for (final g in ['العربية', 'الإنجليزية', 'الفرنسية', 'الألمانية', 'اليونانية', 'العبرية', 'اللاتينية', 'السريانية', 'المخطوطات', 'اللهجات العربية']) {
      expect(groups, contains(g));
    }
    expect(dlVersions.any((v) => v.id == 'BEBLIA_GNA' && v.file == 'ArabicGNABible.xml'), isTrue);
    expect(dlVersions.any((v) => v.bundle != null), isTrue);
    expect(dlPlaceholders.length, 18);
    expect(dlBookChapters.length, 66);
    expect(dlBookChapters[0], 50);
    expect(dlBookChapters[65], 22);
  });

  test('osisIndex maps OSIS codes to 1..66', () {
    expect(osisIndex('GEN'), 1);
    expect(osisIndex('SNG'), 22);
    expect(osisIndex('MAT'), 40);
    expect(osisIndex('rev'), 66);
    expect(osisIndex('XXX'), 0);
  });
}
