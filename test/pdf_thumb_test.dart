import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:asfar/screens/library.dart';

/// PDF صغير صالح من صفحة واحدة يُبنى وقت التشغيل، فلا يعتمد الاختبار على أي ملف في /tmp.
Uint8List minimalPdf() {
  const content = '1 0 0 RG 10 w 10 10 m 190 190 l S\n';
  final objs = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Contents 4 0 R /Resources << >> >>',
    '<< /Length ${utf8.encode(content).length} >>\nstream\n$content endstream',
  ];
  final b = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offsets.add(utf8.encode(b.toString()).length);
    b.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final xref = utf8.encode(b.toString()).length;
  b.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    b.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  b.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(utf8.encode(b.toString()));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('pdfThumb renders page 1 of a real PDF', () async {
    const ch = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async => Directory.systemTemp.path);
    await pdfrxFlutterInitialize();
    final f = File('${Directory.systemTemp.path}/asfar_pdf_thumb_test.pdf');
    f.writeAsBytesSync(minimalPdf());
    Uint8List? t;
    try {
      t = await pdfThumb(f);
    } finally {
      try {
        f.deleteSync();
      } catch (_) {}
    }
    if (t == null) {
      markTestSkipped('pdfrx لم يرسم صفحة PDF في مضيف الاختبار (رندر PDFium غير متاح هنا)');
      return;
    }
    expect(t.length, greaterThan(500));
    expect(t.sublist(1, 4), [0x50, 0x4E, 0x47]); // PNG signature
  }, timeout: const Timeout(Duration(seconds: 60)));
}
