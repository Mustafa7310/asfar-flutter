import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:asfar/screens/library.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('pdfThumb renders page 1 of a real PDF', () async {
    const ch = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async => '/tmp');
    await pdfrxFlutterInitialize();
    final t = await pdfThumb(File('/tmp/thumb_test.pdf'));
    expect(t, isNotNull, reason: 'pdfrx should render page 1 to PNG bytes');
    expect(t!.length, greaterThan(500));
    expect(t.sublist(1, 4), [0x50, 0x4E, 0x47]); // PNG signature
  }, timeout: const Timeout(Duration(seconds: 60)));
}
