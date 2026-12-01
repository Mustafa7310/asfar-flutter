import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/main.dart';

void main() {
  testWidgets('home render for parity check', (tester) async {
    tester.view.physicalSize = const Size(824, 1830); // 412x915 css px at 2x
    tester.view.devicePixelRatio = 2;
    await tester.runAsync(() async {
      final loader = FontLoader('AsfarMessiri')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await loader.load();
      final body = FontLoader('Roboto')
        ..addFont(File('/usr/share/fonts/truetype/noto/NotoSansArabic-Regular.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)))
        ..addFont(File('/usr/share/fonts/truetype/noto/NotoSansArabic-Bold.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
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
}
