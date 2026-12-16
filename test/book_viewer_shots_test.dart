import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/screens/book_viewer.dart';

/// لقطات القارئ الداخلي: epub وdocx وcbz تُصنع هنا في الذاكرة (بيانات تجريبية)
/// وتُعرض عبر الشاشة نفسها التي يفتحها التطبيق، فتُرى بالنص والتنسيق فعلًا.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> shot(WidgetTester tester, String path, String title, String out) async {
    // خط عربي من أصول التطبيق، وإلا ظهر النص مربعات فارغة في لقطات CI.
    await tester.runAsync(() async {
      final l = FontLoader('AsfarMessiri')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await l.load();
      final body = FontLoader('Roboto')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await body.load();
    });
    final key = GlobalKey();
    // داخل MaterialApp كما في التطبيق: AppBar يحتاج MaterialLocalizations.
    await tester.pumpWidget(RepaintBoundary(
        key: key, child: MaterialApp(home: BookViewerPage(path: path, title: title))));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync();
      File('out/$out.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  }

  testWidgets('viewer epub', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    late String path;
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('asfar_viewer');
      final f = File('${dir.path}/sample.epub');
      await f.writeAsBytes(_epub());
      path = f.path;
    });
    await shot(tester, path, 'sample.epub', 'viewer_epub');
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('viewer docx', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    late String path;
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('asfar_viewer');
      final f = File('${dir.path}/sample.docx');
      await f.writeAsBytes(_docx());
      path = f.path;
    });
    await shot(tester, path, 'sample.docx', 'viewer_docx');
  }, timeout: const Timeout(Duration(minutes: 2)));

  testWidgets('viewer cbz', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    late String path;
    await tester.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('asfar_viewer');
      final f = File('${dir.path}/sample.cbz');
      await f.writeAsBytes(_cbz());
      path = f.path;
    });
    await shot(tester, path, 'sample.cbz', 'viewer_cbz');
  }, timeout: const Timeout(Duration(minutes: 2)));
}

// --- مولّدات عيّنات zip صغيرة (stored, بلا ضغط) ---

Uint8List _zip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var offset = 0;
  files.forEach((name, data) {
    final nb = utf8.encode(name);
    final crc = _crc32(data);
    final local = BytesBuilder()
      ..add(_u32(0x04034b50))
      ..add(_u16(20))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u32(crc))
      ..add(_u32(data.length))
      ..add(_u32(data.length))
      ..add(_u16(nb.length))
      ..add(_u16(0))
      ..add(nb)
      ..add(data);
    final bytes = local.toBytes();
    out.add(bytes);
    central
      ..add(_u32(0x02014b50))
      ..add(_u16(20))
      ..add(_u16(20))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u32(crc))
      ..add(_u32(data.length))
      ..add(_u32(data.length))
      ..add(_u16(nb.length))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u32(0))
      ..add(_u32(offset))
      ..add(nb);
    offset += bytes.length;
  });
  final c = central.toBytes();
  final body = out.toBytes();
  final end = BytesBuilder()
    ..add(_u32(0x06054b50))
    ..add(_u16(0))
    ..add(_u16(0))
    ..add(_u16(files.length))
    ..add(_u16(files.length))
    ..add(_u32(c.length))
    ..add(_u32(body.length))
    ..add(_u16(0));
  return Uint8List.fromList([...body, ...c, ...end.toBytes()]);
}

List<int> _u16(int v) => [v & 0xff, (v >> 8) & 0xff];
List<int> _u32(int v) => [v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff];

int _crc32(List<int> data) {
  var crc = 0xffffffff;
  for (final b in data) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}

Uint8List _epub() => _zip({
      'mimetype': utf8.encode('application/epub+zip'),
      'META-INF/container.xml': utf8.encode(
          '<?xml version="1.0"?><container><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>'),
      'OEBPS/content.opf': utf8.encode(
          '<?xml version="1.0"?><package><manifest>'
          '<item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>'
          '<item id="c2" href="ch2.xhtml" media-type="application/xhtml+xml"/>'
          '</manifest><spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>'),
      'OEBPS/ch1.xhtml': utf8.encode(
          '<html><body><h1>الفصل الأول</h1><p>هذا نص تجريبي من ملف epub يُعرض داخل التطبيق.</p>'
          '<p>الفقرة الثانية تُظهر أن الفقرات تبقى منفصلة.</p></body></html>'),
      'OEBPS/ch2.xhtml': utf8.encode('<html><body><h1>الفصل الثاني</h1><p>فصل آخر للتنقل بين الفصول.</p></body></html>'),
    });

Uint8List _docx() => _zip({
      '[Content_Types].xml': utf8.encode('<?xml version="1.0"?><Types/>'),
      'word/document.xml': utf8.encode(
          '<?xml version="1.0"?><w:document><w:body>'
          '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr><w:r><w:t>عنوان المستند</w:t></w:r></w:p>'
          '<w:p><w:r><w:t>فقرة أولى من ملف docx تُعرض داخل التطبيق.</w:t></w:r></w:p>'
          '<w:p><w:r><w:t>الفقرة الثانية</w:t></w:r><w:r><w:br/></w:r><w:r><w:t>بعد فاصل سطر</w:t></w:r></w:p>'
          '</w:body></w:document>'),
    });

Uint8List _cbz() => _zip({
      '001.png': _pngSolid(600, 900, 0x2b, 0x3a, 0x55),
      '002.png': _pngSolid(600, 900, 0x55, 0x2b, 0x3a),
    });

/// صورة PNG بلون واحد بحجم صفحة، لتُرى الصفحة فعلًا في اللقطة.
List<int> _pngSolid(int w, int h, int r, int g, int b) {
  final raw = BytesBuilder();
  for (var y = 0; y < h; y++) {
    raw.addByte(0);
    for (var x = 0; x < w; x++) {
      raw
        ..addByte(r)
        ..addByte(g)
        ..addByte(b);
    }
  }
  final idat = ZLibCodec().encode(raw.toBytes());
  final ihdr = <int>[
    ..._u32(w), ..._u32(h),
    8, 2, 0, 0, 0,
  ];
  List<int> chunk(String type, List<int> data) {
    final t = ascii.encode(type);
    return [..._u32(data.length), ...t, ...data, ..._u32(_crc32([...t, ...data]))];
  }

  return Uint8List.fromList([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
    ...chunk('IHDR', ihdr),
    ...chunk('IDAT', idat),
    ...chunk('IEND', const []),
  ]);
}
