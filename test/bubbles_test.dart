import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/bubbles.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ch = MethodChannel('asfar/bubbles');
  final calls = <String>[];
  var overlay = false;

  setUp(() {
    calls.clear();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      calls.add(c.method);
      switch (c.method) {
        case 'hasOverlayPermission':
          return overlay;
        case 'sync':
          return overlay ? 'ok' : 'no_overlay';
        case 'status':
          return 'ok';
        case 'miuiBackgroundPopup':
          return 'allowed';
      }
      return null;
    });
  });

  test('enabling without overlay permission asks for it and stays off', () async {
    overlay = false;
    await Bubbles.setNotebook(true);
    expect(Bubbles.notebookOn.value, isFalse);
    expect(calls, contains('requestOverlayPermission'));
  });

  test('enabling works without init having run, once permission is granted', () async {
    overlay = true;
    await Bubbles.setAbd(true);
    expect(Bubbles.abdOn.value, isTrue);
    expect(calls, contains('sync'));
    expect(Bubbles.problem.value, isNull);
    final p = await SharedPreferences.getInstance();
    expect(p.getString(Bubbles.abdKey), 'on');
  });
}
