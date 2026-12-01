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
    final loader = FontLoader('AsfarMessiri')
      ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
    await loader.load();
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await boundary.toImage(pixelRatio: 1);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync();
      File('out/home.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}
