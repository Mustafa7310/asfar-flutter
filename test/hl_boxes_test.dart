import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/core/hl_text.dart';

/// صورة الشريط: كلمة عادية، وسطر بارتفاع القرآن (٢٫٤em)، ومقطع ينكسر على سطرين.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('شريط التمييز', (tester) async {
    tester.view.physicalSize = const Size(900, 1500);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final body = FontLoader('Masiri')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await body.load();
    });
    const style = TextStyle(fontFamily: 'Masiri', fontSize: 22, height: 1.9, color: Color(0xFFEDEDED));
    const quran = TextStyle(fontFamily: 'Masiri', fontSize: 26, height: 2.4, color: Color(0xFFEDEDED));
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          backgroundColor: const Color(0xFF141414),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // ١: كلمة مميّزة في سطر عادي.
              HlText(
                style: style,
                spans: const [TextSpan(text: 'في البدء خلق الله السماوات والأرض وكانت الأرض خربة')],
                runs: const [(start: 0, end: 9, color: Color(0x66FACC15))],
              ),
              const SizedBox(height: 18),
              // ٢: سطر بارتفاع القرآن ٢٫٤em — الشريط لا يقصّ الحروف.
              HlText(
                style: quran,
                spans: const [TextSpan(text: 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ')],
                runs: const [(start: 0, end: 17, color: Color(0x66FACC15))],
              ),
              const SizedBox(height: 18),
              // ٣: مقطع ينكسر على سطرين — مربّع لكل سطر لا مربّع واحد يغطيهما.
              HlText(
                style: style,
                spans: const [TextSpan(text: 'وكانت الأرض خربة وخالية وعلى وجه الغمر ظلمة وروح الله ترفرف على وجه المياه')],
                runs: const [(start: 0, end: 60, color: Color(0x6622C55E))],
              ),
            ]),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/hl_boxes.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  }, timeout: const Timeout(Duration(minutes: 3)));
}
