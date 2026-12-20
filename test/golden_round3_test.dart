import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:asfar/main.dart';
import 'package:asfar/core/theme.dart';
import 'package:asfar/core/hl_text.dart';
import 'package:asfar/core/bubbles.dart';

/// لقطات بلا محاكي: الشاشات الحقيقية تُرسم في اختبار ويدجت وتُكتب PNG،
/// فلا تتوقف على بقاء محاكي CI دقيقتين. كل شاشة في اختبار مستقل.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> fonts() async {
    final l = FontLoader('AsfarMessiri')..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
    await l.load();
    final body = FontLoader('Roboto')
      ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)))
      ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
    await body.load();
  }

  Future<void> settle(WidgetTester tester, int rounds) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> save(WidgetTester tester, GlobalKey key, String name) async {
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/$name.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(824, 1830); // 412x915 css عند 2x
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({'asfar_first_run_done_v1': true});
  });

  // البند 20: دليل الاستخدام وأيقوناته، والمساعد أولًا.
  testWidgets('guide tiles', (tester) async {
    phone(tester);
    await tester.runAsync(fonts);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pump(const Duration(milliseconds: 300));
    (tester.state(find.byType(HomePage)) as HomePageState).go('guide');
    await settle(tester, 6);
    for (var i = 1; i <= 3; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -520));
      await settle(tester, 3);
      await save(tester, key, '84_guide_tiles_$i');
    }
  });

  // البند 17: نافذة النوتة العائمة بألوان الثيم المختار (ذهبي) لا بالبرتقالي الافتراضي.
  testWidgets('note window with chosen palette', (tester) async {
    tester.view.physicalSize = const Size(760, 1240); // نافذة عائمة، لا شاشة كاملة
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(fonts);
    await tester.runAsync(() async {
      await ThemeController.instance.load();
      ThemeController.instance.mode = ThemeMode.dark;
      ThemeController.instance.palette = 'p2'; // ذهبي
    });
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: asfarTheme().copyWith(
          textTheme: asfarTheme().textTheme.apply(fontFamily: 'AsfarMessiri'),
          primaryTextTheme: asfarTheme().primaryTextTheme.apply(fontFamily: 'AsfarMessiri'),
        ),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        home: Scaffold(backgroundColor: AsfarPalette.bg, body: const BubbleNoteScreen()),
      ),
    ));
    await settle(tester, 8);
    await save(tester, key, '17_note_window');
  });

  // التمييز: مربّعان متلاصقان بلون واحد يُدْرَسان مربّعًا واحدًا بزوايا مدوّرة،
  // ومربّع العدد الكامل (الكتاب المقدس/القرآن) يبقى مستطيلًا كما طلب.
  testWidgets('rounded merged highlight', (tester) async {
    phone(tester);
    await tester.runAsync(fonts);
    await tester.runAsync(() async {
      await ThemeController.instance.load();
      ThemeController.instance.mode = ThemeMode.dark;
      ThemeController.instance.palette = 'p2';
    });
    const text = 'هذا نص للتمحيص: كلمتان متلاصقتان ثم كلمة ثالثة.';
    final i1 = text.indexOf('كلمتان');
    final i2 = text.indexOf('ثم');
    final i3 = text.indexOf('كلمة ثالثة');
    final gold = AsfarPalette.accent.withValues(alpha: .28);
    final blue = const Color(0xFF2E7DD1).withValues(alpha: .30);
    final runs = <({int start, int end, Color color})>[
      (start: i1, end: i1 + 'كلمتان متلاصقتان'.length, color: gold),
      (start: i1, end: i1 + 'كلمتان'.length, color: gold), // مقطع متلاصق باللون نفسه: يُدمج
      (start: i3, end: i3 + 'كلمة ثالثة'.length, color: blue),
    ];
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: asfarTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: AsfarPalette.bg,
            body: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('التمييز الكلمي في المقارنة والقراءة', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 14, color: AsfarPalette.muted)),
                const SizedBox(height: 10),
                HlText(
                  spans: const [TextSpan(text: text)],
                  runs: runs,
                  style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, height: 1.9, color: AsfarPalette.text),
                ),
                const SizedBox(height: 26),
                Text('العدد الكامل في الكتاب المقدس والقرآن (مستطيل كما هو)', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 14, color: AsfarPalette.muted)),
                const SizedBox(height: 10),
                RichText(
                  textDirection: TextDirection.rtl,
                  text: TextSpan(
                    children: [
                      const TextSpan(text: 'وَكَانَ فِي تِلْكَ '),
                      TextSpan(
                        text: 'الأَيَّامِ أَنَّهُ خَرَجَ إِلَى الْجَبَلِ',
                        style: TextStyle(backgroundColor: AsfarPalette.accent.withValues(alpha: .28)),
                      ),
                      const TextSpan(text: ' لِيُصَلِّيَ.'),
                    ],
                    style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, height: 1.9, color: AsfarPalette.text),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    ));
    await settle(tester, 4);
    await save(tester, key, '06_hl_rounded');
  });
}
