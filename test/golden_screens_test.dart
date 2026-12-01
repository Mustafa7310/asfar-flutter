import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  for (final id in ['library', 'notes', 'saved', 'compare', 'sunna', 'ai', 'parallels', 'concepts', 'church', 'jewish', 'tafsir_bible', 'database', 'guide', 'sources']) {
    testWidgets('screen $id', (tester) async {
      tester.view.physicalSize = const Size(824, 1830);
      tester.view.devicePixelRatio = 2;
      await tester.runAsync(() async {
        final l = FontLoader('AsfarMessiri')..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
        await l.load();
        final body = FontLoader('Roboto')
          ..addFont(File('/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)))
          ..addFont(File('/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
        await body.load();
      });
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
      await tester.pump(const Duration(milliseconds: 300));
      (tester.state(find.byType(HomePage)) as HomePageState).go(id);
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('out').createSync();
        File('out/s_$id.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    });
  }
}
