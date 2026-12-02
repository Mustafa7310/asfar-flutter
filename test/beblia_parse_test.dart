import 'package:asfar/data/beblia_repo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseAll reads the legacy BIBLEBOOK format', () {
    final doc = '<?xml version="1.0"?><bible>'
        '<BIBLEBOOK bnumber="1"><CHAPTER cnumber="1">'
        '<VERSE vnumber="1">في البدء</VERSE><VERSE vnumber="2">آية ثانية</VERSE>'
        '</CHAPTER></BIBLEBOOK>'
        '<BIBLEBOOK bnumber="40"><CHAPTER cnumber="1"><VERSE vnumber="1">Matthew one</VERSE></CHAPTER></BIBLEBOOK>'
        '</bible>';
    final m = BebliaRepo.parseAll(doc);
    expect(m[1]![1]![1], 'في البدء');
    expect(m[1]![1]!.length, 2);
    expect(m[40]![1]![1], 'Matthew one');
  });

  test('parseAll reads the current lowercase book/chapter/verse format', () {
    final doc = '<?xml version="1.0" encoding="UTF-8"?>\n<bible translation="Arabic Bible (GNA)">\n'
        '\t<testament name="Old">\n\t\t<book number="1">\n\t\t\t<chapter number="1">\n'
        '\t\t\t\t<verse number="1">في البَدْءِ خلَقَ اللهُ</verse>\n\t\t\t\t<verse number="2">وكانتِ الأرضُ</verse>\n'
        '\t\t\t</chapter>\n\t\t</book>\n\t</testament>\n'
        '\t<testament name="New">\n\t\t<book number="40">\n\t\t\t<chapter number="13">\n'
        '\t\t\t\t<verse number="1">وملك شاؤل</verse>\n\t\t\t</chapter>\n\t\t</book>\n\t</testament>\n</bible>';
    final m = BebliaRepo.parseAll(doc);
    expect(m.length, 2);
    expect(m[1]![1]![1], 'في البَدْءِ خلَقَ اللهُ');
    expect(m[1]![1]!.length, 2);
    expect(m[40]![13]![1], 'وملك شاؤل');
  });

  test('parseAll unescapes entities and strips inline markup', () {
    final doc = '<book number="1"><chapter number="1"><verse number="1">a &amp; b <note>x</note>c</verse></chapter></book>';
    expect(BebliaRepo.parseAll(doc)[1]![1]![1], 'a & b xc');
  });
}
