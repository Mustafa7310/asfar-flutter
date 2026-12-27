import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/search_index/online_index.dart';

/// المسار الكامل: جلب الشارد بالشبكة (خادم محلي) → فكّه → ترتيب بالتغطية →
/// تحويل أرقام المستندات إلى كتب وصفحات. الملفات حقيقية من الفهرس المبني.
void main() {
  test('بحث أونلاين كامل على شارد حقيقي', () async {
    final dir = await Directory.systemTemp.createTemp('online_fixture');
    final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final root = Directory('test/fixtures/online');
    srv.listen((req) async {
      final p = File('${root.path}${req.uri.path}');
      if (await p.exists()) {
        req.response.statusCode = 200;
        req.response.add(await p.readAsBytes());
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
    addTearDown(() async {
      await srv.close(force: true);
      await dir.delete(recursive: true);
    });

    final idx = OnlineIndex(base: 'http://127.0.0.1:${srv.port}', cacheDir: dir);
    final hits = await idx.search(['الصلاه'], limit: 5);
    expect(hits, isNotEmpty);
    for (var i = 1; i < hits.length; i++) {
      expect(hits[i].score, lessThanOrEqualTo(hits[i - 1].score));
    }
    expect(hits.first.page, greaterThan(0));
    expect(hits.first.terms, contains('الصلاه'));
    final books = await idx.books();
    expect(books.length, 1020);
    expect(books[hits.first.book]['title'], isNotEmpty);
    final again = await idx.search(['الصلاه'], limit: 5);
    expect(again.length, hits.length);
    expect(await idx.search(['قققققققق'], limit: 5), isEmpty);
    expect(File('${dir.path}/s/b_386.pack.gz').existsSync(), isTrue);
    expect(jsonDecode(await File('${dir.path}/manifest.json').readAsString())['bucket_count'], 512);
  });
}
