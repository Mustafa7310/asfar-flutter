import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:asfar/main.dart';

/// صور شاشات الأقسام لمُرشد الدليل: رسم حقيقي للتطبيق نفسه بلا محاكي.
/// كل شاشة في اختبار مستقل، والخرج PNG ثم يُحوَّل WebP عند إضافته للأصول.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // مفتاح قسم الدليل ← صفحة التطبيق التي تُرسم.
  const shots = <String, String>{
    'ai': 'ai',
    'compare': 'compare',
    'bible': 'bible',
    'quran': 'quran',
    'jewish': 'jewish',
    'church': 'church',
    'notes': 'notes',
    'saved': 'saved',
    'downloads': 'downloads',
    'database': 'database',
    'concepts': 'concepts',
    'library': 'library',
    'sources': 'sources',
  };

  for (final e in shots.entries) {
    testWidgets('shot ${e.key}', (tester) async {
      SharedPreferences.setMockInitialValues({
        'asfar_first_run_done_v1': true,
        'asfar_theme_mode': 'dark',
        'asfar_palette': 'p2',
      });
      tester.view.physicalSize = const Size(824, 1830); // 412x915 css عند 2x
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        final l = FontLoader('AsfarMessiri')..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
        await l.load();
        // خط أيقونات التطبيق: بدونه تُرسم الأيقونات مربّعات فارغة في اللقطة.
        final mi = FontLoader('MaterialIcons')
          ..addFont(File('test/fonts/MaterialIcons-Regular.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
        await mi.load();
        final body = FontLoader('Roboto')
          ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)))
          ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
        await body.load();
      });
      final key = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
      await tester.pump(const Duration(milliseconds: 300));
      (tester.state(find.byType(HomePage)) as HomePageState).go(e.value);
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.runAsync(() async {
        final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 2);
        final d = await img.toByteData(format: ui.ImageByteFormat.png);
        Directory('out').createSync(recursive: true);
        File('out/g_${e.key}.png').writeAsBytesSync(d!.buffer.asUint8List());
      });
    });
  }
}
