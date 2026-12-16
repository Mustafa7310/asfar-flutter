import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/nav_target.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({'asfar_first_run_done_v1': true});
  testWidgets('home render for parity check', (tester) async {
    tester.view.physicalSize = const Size(824, 1830); // 412x915 css px at 2x
    tester.view.devicePixelRatio = 2;
    await tester.runAsync(() async {
      final loader = FontLoader('AsfarMessiri')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await loader.load();
      final body = FontLoader('Roboto')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)))
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await body.load();
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync();
      File('out/home.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });

  testWidgets('drawer render for parity check', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    await tester.runAsync(() async {
      for (final f in [['AsfarMessiri', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf']]) {
        final l = FontLoader(f[0])..addFont(File(f[1]).readAsBytes().then((b) => ByteData.view(b.buffer)));
        await l.load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    tester.state<ScaffoldState>(find.byType(Scaffold)).openEndDrawer();
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync();
      File('out/drawer.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });

  testWidgets('read hub render for parity check', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    await tester.runAsync(() async {
      for (final f in [['AsfarMessiri', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf']]) {
        final l = FontLoader(f[0])..addFont(File(f[1]).readAsBytes().then((b) => ByteData.view(b.buffer)));
        await l.load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pump();
    // go to the read page through the real state
    final st = tester.state(find.byType(HomePage)) as dynamic;
    st.go('read');
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync();
      File('out/read.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });

  testWidgets('quran render for parity check', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    SharedPreferences.setMockInitialValues({
      'asfar_quran_surahs_v1': File('test/fixtures/list.json').readAsStringSync(),
      'asfar_quran_hafs_1': File('test/fixtures/s1.json').readAsStringSync(),
    });
    await tester.runAsync(() async {
      for (final f in [['AsfarMessiri', 'assets/fonts/Masiri.ttf'], ['AsfarQuranUnicode', 'assets/fonts/AsfarQuranUnicode.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf']]) {
        final l = FontLoader(f[0])..addFont(File(f[1]).readAsBytes().then((b) => ByteData.view(b.buffer)));
        await l.load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pump();
    (tester.state(find.byType(HomePage)) as dynamic).go('quran');
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync();
      File('out/quran.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });

  testWidgets('downloads render for parity check', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    SharedPreferences.setMockInitialValues({'asfar_first_run_done_v1': true});
    await tester.runAsync(() async {
      for (final f in [['AsfarMessiri', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf']]) {
        final l = FontLoader(f[0])..addFont(File(f[1]).readAsBytes().then((b) => ByteData.view(b.buffer)));
        await l.load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pump();
    (tester.state(find.byType(HomePage)) as dynamic).go('downloads');
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      File('out/downloads.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });

  // لقطة تبويب الإضافات: تُقارن قبل/بعد إرجاع ما أُضيف بلا طلب.
  testWidgets('addons tab renders for parity check', (tester) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    SharedPreferences.setMockInitialValues({'asfar_first_run_done_v1': true});
    await tester.runAsync(() async {
      for (final f in [['AsfarMessiri', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf'], ['Roboto', 'assets/fonts/Masiri.ttf']]) {
        final l = FontLoader(f[0])..addFont(File(f[1]).readAsBytes().then((b) => ByteData.view(b.buffer)));
        await l.load();
      }
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pump();
    NavTarget.downloadsTab = 8; // تبويب «الإضافات» في downloadTabs
    (tester.state(find.byType(HomePage)) as dynamic).go('downloads');
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      File('out/addons.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}
