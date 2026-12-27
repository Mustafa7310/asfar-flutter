import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/downloader.dart';
import 'package:asfar/screens/library_catalog.dart' show streamUrlExpired;

/// فحص دعم النطاقات: عليه يتوقف فتح الكتاب صفحةً صفحة بدل تنزيله كله.
void main() {
  test('يُكتشف الخادم الذي يدعم النطاقات والذي لا يدعمها', () async {
    final ranged = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    ranged.listen((r) {
      final h = r.headers.value('range');
      if (h != null && h.startsWith('bytes=0-0')) {
        r.response.statusCode = 206;
        r.response.headers.set('content-range', 'bytes 0-0/1000');
        r.response.contentLength = 1;
        r.response.add([0x25]);
      } else {
        r.response.statusCode = 200;
        r.response.contentLength = 1000;
        r.response.add(List<int>.filled(1000, 0x20));
      }
      r.response.close();
    });
    final plain = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    plain.listen((r) {
      r.response.statusCode = 200;
      r.response.contentLength = 1000;
      r.response.add(List<int>.filled(1000, 0x20));
      r.response.close();
    });
    addTearDown(() async {
      await ranged.close(force: true);
      await plain.close(force: true);
    });

    expect(await httpSupportsRange(Uri.parse('http://127.0.0.1:${ranged.port}/a.pdf')), isTrue);
    expect(await httpSupportsRange(Uri.parse('http://127.0.0.1:${plain.port}/a.pdf')), isFalse);
    expect(await httpSupportsRange(Uri.parse('http://127.0.0.1:1/x.pdf'), timeout: const Duration(seconds: 2)), isFalse);
  });

  test('الرابط الموقّع المنتهي يُكتشف قبل استعماله', () {
    final now = DateTime.utc(2026, 12, 27, 12);
    String u(String se) => 'https://release-assets.githubusercontent.com/x.pdf?se=$se&sig=a';
    expect(streamUrlExpired(u('2026-12-27T11%3A00%3A00Z'), now: now), isTrue); // انتهى
    expect(streamUrlExpired(u('2026-12-27T13%3A00%3A00Z'), now: now), isFalse); // صالح
    expect(streamUrlExpired('https://example.com/x.pdf', now: now), isFalse); // بلا توقيع
  });
}
