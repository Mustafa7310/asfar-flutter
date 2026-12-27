import 'dart:convert';
import 'dart:io';

import 'package:asfar/data/library_answer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('يستخرج الصفحات المطلوبة فقط من ملف نص كتاب', () {
    final raw = [
      jsonEncode({'p': '1', 't': 'صفحة أولى'}),
      jsonEncode({'p': '2', 't': '  الصلاة عمود الدين  '}),
      jsonEncode({'p': '3', 't': ''}),
      jsonEncode({'p': '4', 't': 'صفحة رابعة'}),
    ].join('\n');
    final gz = gzip.encode(utf8.encode(raw));
    final got = parseOcrPages(gz, {2, 4, 9});
    expect(got.keys.toSet(), {2, 4});
    expect(got[2], 'الصلاة عمود الدين');
  });

  test('ملف تالف يرجع فاضي بدل ما يرمي', () {
    expect(parseOcrPages(<int>[1, 2, 3], {1}), isEmpty);
  });

  test('خريطة النصوص المقروءة تغطي كتب الفهرس', () async {
    final f = File('test/fixtures/online/texts_map.json.gz');
    if (!f.existsSync()) return; // العيّنة اختيارية
    final j = jsonDecode(utf8.decode(gzip.decode(f.readAsBytesSync()))) as Map;
    final books = (j['books'] as Map).cast<String, dynamic>();
    final idx = jsonDecode(utf8.decode(gzip.decode(File('test/fixtures/online/books.json.gz').readAsBytesSync())));
    final ids = (idx is Map ? idx['books'] : idx) as List;
    final missing = ids.where((e) => !books.containsKey(e is Map ? e['id'] : e)).toList();
    expect(missing, isEmpty, reason: 'كتب بلا ملف نص: $missing');
  });
}
