import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/search_engine.dart';

void main() {
  test('parseCompleteSimple builds 1-based book/chapter/verse map from HelloAO complete.simple', () {
    final j = jsonDecode(jsonEncode({
      'books': [
        {'id': 'GEN', 'chapters': [
          {'chapter': {'number': 1, 'content': [
            {'type': 'line_break'},
            {'type': 'verse', 'number': 1, 'text': 'في البدء خلق الله'},
            {'type': 'verse', 'number': 2, 'text': '  وكانت   الأرض '},
          ]}},
          {'chapter': {'number': 2, 'content': [
            {'type': 'verse', 'number': 1, 'text': 'واكتملت'},
          ]}},
        ]},
        {'id': 'XXX', 'chapters': []},
        {'id': 'MAT', 'chapters': [
          {'chapter': {'number': 1, 'content': [
            {'type': 'verse', 'number': 1, 'text': 'كتاب ميلاد يسوع'},
          ]}},
        ]},
      ],
    }));
    final out = SearchEngine.parseCompleteSimple(j);
    expect(out.keys, containsAll([1, 40]));
    expect(out[1]![1]![1], 'في البدء خلق الله');
    expect(out[1]![1]![2], 'وكانت الأرض');
    expect(out[1]![2]![1], 'واكتملت');
    expect(out[40]![1]![1], 'كتاب ميلاد يسوع');
  });

  test('parseCompleteSimple handles the real HelloAO payload shape', () async {
    // الحمولة الحقيقية لترجمة كاملة تقارب الميجابايتات، فلا تُحفظ في المستودع.
    // تُقرأ من test/fixtures أو /tmp، وإن غابت يُتخطّى الاختبار بدل أن يفشل.
    File? src;
    for (final p in ['test/fixtures/helloao_complete.json', '/tmp/g.json']) {
      final f = File(p);
      if (f.existsSync()) {
        src = f;
        break;
      }
    }
    if (src == null) {
      markTestSkipped('لا حمولة HelloAO محلية (test/fixtures/helloao_complete.json أو /tmp/g.json)');
      return;
    }
    final raw = await src.readAsString();
    final out = SearchEngine.parseCompleteSimple(jsonDecode(raw));
    expect(out.length, greaterThan(60));
    expect(out[1]![1]![1]!.isNotEmpty, true);
    expect(out[43]![3]![16]!.isNotEmpty, true); // يوحنا 3:16 موجود في أي ترجمة كاملة
  });
}
