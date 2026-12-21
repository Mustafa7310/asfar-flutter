import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:asfar/core/verse_marks.dart';

/// صورة نافذة الملاحظة الموحّدة: نفس النافذة التي يفتحها كل قسم.
/// الخرج PNG في out/note_window.png.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('نافذة الملاحظة الموحّدة', (tester) async {
    SharedPreferences.setMockInitialValues({
      'asfar_theme_mode': 'dark',
      'asfar_palette': 'p2',
      'asfar_verse_notes_v1': '{"BIBLE|1|1":"ملاحظة محفوظة على العدد الأول"}',
    });
    tester.view.physicalSize = const Size(824, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final l = FontLoader('AsfarMessiri')..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await l.load();
      final body = FontLoader('Roboto')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)))
        // خط فيه علامة ✕ وغيرها من الرموز، وإلا خرجت مربّعات فارغة في اللقطة.
        ..addFont(File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await body.load();
      final mi = FontLoader('MaterialIcons')
        ..addFont(File('test/fonts/MaterialIcons-Regular.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await mi.load();
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: Builder(builder: (c) {
          return Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => VerseMarks.showActions(c, 'BIBLE|1|1', 'تكوين ١:١'),
                child: const Opacity(opacity: 0, child: Text('افتح')),
              ),
            ),
          );
        }),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('افتح'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(milliseconds: 80));
    }
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/note_window.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  });
}
