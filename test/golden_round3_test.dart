import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:asfar/core/theme.dart';
import 'package:asfar/screens/guide.dart';
import 'package:asfar/screens/notebook.dart';

/// لقطات بلا محاكي: تُرسم الشاشات الحقيقية في اختبار ويدجت وتُكتب PNG،
/// فلا تعتمد على بقاء محاكي CI دقيقتين. كل شاشة في اختبار مستقل.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> loadFonts() async {
    for (final f in const [
      ['AsfarMessiri', 'assets/fonts/Masiri.ttf'],
      ['Roboto', 'assets/fonts/Masiri.ttf'],
    ]) {
      final l = FontLoader(f[0])..addFont(File(f[1]).readAsBytes().then((b) => ByteData.view(b.buffer)));
      await l.load();
    }
  }

  Future<void> shoot(WidgetTester tester, Widget screen, String name) async {
    tester.view.physicalSize = const Size(824, 1830); // 412x915 css at 2x
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(loadFonts);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: asfarTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        home: Directionality(textDirection: TextDirection.rtl, child: screen),
      ),
    ));
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'asfar_first_run_done_v1': true,
      'asfar_theme_mode': 'dark',
      'asfar_palette': 'p2', // ذهبي
    });
  });

  testWidgets('guide screen with line icons', (tester) async {
    await shoot(tester, const GuideScreen(), '84_guide_tiles');
  });

  testWidgets('notebook section with theme colours', (tester) async {
    await shoot(tester, const NotebookSection(), '17_notebook_theme');
  });
}
