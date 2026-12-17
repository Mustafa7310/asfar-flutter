import 'dart:convert';
import 'dart:io';

import 'package:asfar/core/num_safe.dart';
import 'package:asfar/data/concepts_pack.dart';
import 'package:asfar/data/hadith_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// حارس النوع: حقول البيانات الرقمية يجب أن تكون أرقامًا.
///
/// العيب الذي وُلد منه هذا الاختبار: `arabicnumber` في صحيح مسلم نص في ٧٢١٩
/// حديثًا ("8.01")، و`as num` كان يرمي استثناءً فيسقط الكتاب كله.
void main() {
  // الحقول التي يقرأها التطبيق أرقامًا من ملفات البيانات المثبتة.
  const numericKeys = {
    'version', 'size_mb', 'pages', 'book_count', 'other_count', 'entries_total',
    'bytes', 'duration', 'y1', 'y2', 'la', 'lo', 'offset', 'chapters',
  };

  test('كل حقل رقمي في ملفات البيانات المثبتة نوعه رقم', () {
    final files = Directory('assets')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList();
    expect(files, isNotEmpty, reason: 'لا ملفات بيانات في assets');

    final bad = <String>[];
    for (final f in files) {
      final doc = jsonDecode(utf8.decode(f.readAsBytesSync()));
      void walk(Object? node, String path) {
        if (node is Map) {
          node.forEach((k, v) {
            final p = '$path/$k';
            if (numericKeys.contains(k) && v != null && v is! num) {
              bad.add('${f.path}$p = ${v.runtimeType} (${v.toString().length > 40 ? '…' : v})');
            }
            walk(v, p);
          });
        } else if (node is List) {
          for (var i = 0; i < node.length; i++) {
            walk(node[i], '$path[$i]');
          }
        }
      }

      walk(doc, '');
    }
    expect(bad, isEmpty, reason: 'حقول رقمية بنوع غير رقمي:\n${bad.take(20).join('\n')}');
  });

  test('حزمة المفاهيم: رقم الإصدار رقم فعليًا', () {
    final raw = File('assets/concepts.json').readAsStringSync();
    final pack = ConceptsPack.parse(raw);
    expect(pack.version, greaterThan(0));
    expect(pack.concepts, isNotEmpty);
  });

  test('صحيح مسلم: arabicnumber نص لا يمنع قراءة الحديث', () {
    const raw = '''
{"metadata":{"sections":{"1":"كتاب الإيمان"}},
 "hadiths":[
  {"hadithnumber":92,"text":"حديث بلا رقم عربي","reference":{"book":1,"hadith":92}},
  {"hadithnumber":93,"arabicnumber":"8.01","text":"أول حديث برقم مرجعي نصي","reference":{"book":1,"hadith":93}},
  {"hadithnumber":94,"arabicnumber":"8.02","text":"حديث ثانٍ","reference":{"book":1,"hadith":94}},
  {"arabicnumber":"9.1","text":"حديث برقم مرجعي وحده","reference":{"book":1,"hadith":95}}
 ]}''';
    final d = parseHadithJsonForTest(raw);
    expect(d.h.length, 4);
    // المعرّف من hadithnumber لا من النص المرجعي.
    expect(d.h.map((x) => x.n).toList(), [92, 93, 94, 9]);
    expect(d.h[1].text, 'أول حديث برقم مرجعي نصي');
  });

  test('التحويل المرن: نص رقمي وغياب وقيمة غريبة', () {
    expect(asInt('8.01'), 8);
    expect(asInt('12'), 12);
    expect(asInt(7), 7);
    expect(asInt(null), 0);
    expect(asInt('غير رقم', fallback: 5), 5);
    expect(asInt('٤٢'), 0, reason: 'الأرقام الهندية ليست نصًّا رقميًا لـint.tryParse');
    expect(asDouble('2.5'), 2.5);
    expect(asDouble(null), 0);
    expect(asNumOrNull('abc'), isNull);
    expect(asNumOrNull('3'), 3);
  });
}
