import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/ocr.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('ocr read style with bundled naskh', (t) async {
    t.view.physicalSize = const Size(412 * 2, 500 * 2);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      final l = FontLoader('AsfarNaskh')..addFont(File('assets/fonts/NotoNaskhArabic.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await l.load();
    });
    const txt = 'بسم الله الرحمن الرحيم. الحمد لله رب العالمين، الرحمن الرحيم، مالك يوم الدين. '
        'إياك نعبد وإياك نستعين، اهدنا الصراط المستقيم، صراط الذين أنعمت عليهم.';
    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(txt, style: ocrReadStyle.copyWith(color: Colors.white)),
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/zz_naskh.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  });
}
