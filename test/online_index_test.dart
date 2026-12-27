import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/search_index/online_index.dart';

/// قارئ الشارد الأونلاين على ملف حقيقي من الفهرس المبني (bucket 386).
/// اللفظ «الصلاه» (بعد التطبيع: ة→ه) موجود فيه بـ٤٢١٨ مستندًا في البناء الكامل؛
/// هنا نتحقق من القراءة والمستندات الأولى لا من العدد الكلي.
void main() {
  test('شارد حقيقي: البحث الثنائي يجد اللفظ ويقرأ postings صحيحة', () {
    final shard = OnlineShard.parse(Uint8List.fromList(gzip.decode(File('test/fixtures/online/b_386.pack.gz').readAsBytesSync())));
    expect(shard.bucket, 386);
    final terms = shard.terms('t');
    expect(terms, isNotEmpty);
    // اللفظ موجود فعلًا في القاموس، ومستنداته غير فارغة ومرتبة تصاعديًا.
    expect(terms.contains('الصلاه'), isTrue);
    final docs = shard.postings('t', 'الصلاه');
    expect(docs, isNotEmpty);
    final ids = docs.keys.toList();
    for (var i = 1; i < ids.length; i++) {
      expect(ids[i], greaterThan(ids[i - 1]));
    }
    // لفظ غير موجود لا يرمي.
    expect(shard.postings('t', 'لفظمشموجودxyz'), isEmpty);
  });

  test('رقم الشارد يُحسب من اللفظ بنفس دالة البناء', () {
    expect(bucketOf('الصلاه', 512), 386);
    expect(bucketOf('موسي', 512), 352);
    expect(bucketOf('التوراه', 512), 440);
  });

  test('جدول المستندات الحقيقي يربط المستند بكتاب وصفحة', () {
    final docs = OnlineDocs.fromFile(File('test/fixtures/online/docs.json.gz'));
    expect(docs.length, 11656); // صف لكل حزمة، لا لكل صفحة
    // أرقام المستندات متباعدة: أول صف موجود هو أول حزمة في أول ملف.
    final row = docs.lookup(0);
    expect(row, isNotNull);
    final (book, pages) = row!;
    expect(book, 0);
    expect(pages, isNotEmpty);
    expect(pages.first, greaterThan(0));
  });
}
