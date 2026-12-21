import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:asfar/data/disk_cache.dart';
import 'package:asfar/data/translation_store.dart';
import 'package:asfar/main.dart';

/// صورة نافذة الملاحظة من داخل شاشة القسم نفسها، لا من حامل اختبار.
/// النص يُزرع في ذاكرة القارئ، ثم يُضغط العدد، فتُفتح النافذة الموحّدة.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> boot(WidgetTester tester) async {
    const ch = MethodChannel('plugins.flutter.io/path_provider');
    final dir = Directory.systemTemp.createTempSync('asfar_shots');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async => dir.path);
    SharedPreferences.setMockInitialValues({
      'asfar_first_run_done_v1': true,
      'asfar_theme_mode': 'dark',
      'asfar_palette': 'p2',
    });
    // فهرس الأسفار وإصحاح واحد بالعربية، فيُرسم النص بلا شبكة.
    await DiskCache.write(
      'asfar_bible_books_SVD',
      jsonEncode({
        'books': [
          {'id': 'GEN', 'commonName': 'التكوين', 'numberOfChapters': 50},
        ],
      }),
    );
    await TranslationStore.save('SVD', {
      'complete': true,
      'chapters': {
        '1': {
          '1': {'1': 'في البدء خلق الله السماوات والأرض.', '2': 'وكانت الأرض خربة وخالية، وعلى وجه الغمر ظلمة.'},
        },
      },
    });
    // فهرس سور وأول سورة، فيُرسم نص القرآن من الذاكرة أيضاً.
    await DiskCache.write('asfar_quran_surahs_v1', jsonEncode({
      'data': [
        {'number': 1, 'name': 'سورة الفاتحة', 'numberOfAyahs': 7},
        {'number': 2, 'name': 'سورة البقرة', 'numberOfAyahs': 286},
      ],
    }));
    await DiskCache.write('asfar_quran_hafs_1', jsonEncode({
      'data': {
        'ayahs': [
          {'text': 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ'},
          {'text': 'الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ'},
          {'text': 'الرَّحْمَٰنِ الرَّحِيمِ'},
        ],
      },
    }));
    tester.view.physicalSize = const Size(824, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final body = FontLoader('Roboto')
        ..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)))
        ..addFont(File('test/fonts/DejaVuSans.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await body.load();
      final m = FontLoader('AsfarMessiri')..addFont(File('assets/fonts/Masiri.ttf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await m.load();
      final mi = FontLoader('MaterialIcons')..addFont(File('test/fonts/MaterialIcons-Regular.otf').readAsBytes().then((b) => ByteData.view(b.buffer)));
      await mi.load();
    });
  }

  Future<void> settle(WidgetTester tester, [int rounds = 10]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('صورة نافذة الملاحظة — الكتاب المقدس', (tester) async {
    await boot(tester);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pump(const Duration(milliseconds: 300));
    (tester.state(find.byType(HomePage)) as HomePageState).go('bible');
    await settle(tester, 16);
    final verse = find.textContaining('في البدء خلق الله', findRichText: true);
    expect(verse, findsWidgets, reason: 'نص الإصحاح يجب أن يُرسم من الذاكرة المزروعة');
    await tester.tap(verse.first);
    await settle(tester, 10);
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/note_bible.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  });

  testWidgets('صورة نافذة الملاحظة — القرآن', (tester) async {
    await boot(tester);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: key, child: const AsfarApp()));
    await tester.pump(const Duration(milliseconds: 300));
    (tester.state(find.byType(HomePage)) as HomePageState).go('quran');
    await settle(tester, 16);
    final ayah = find.textContaining('الْحَمْدُ لِلَّهِ', findRichText: true);
    expect(ayah, findsWidgets, reason: 'نص السورة يجب أن يُرسم من الذاكرة المزروعة');
    await tester.tap(ayah.first);
    await settle(tester, 10);
    final noteBtn = find.textContaining('اكتب ملاحظتك على هذه الآية', findRichText: true);
    expect(noteBtn, findsWidgets, reason: 'لوحة الآية يجب أن تعرض زر الملاحظة الموحّد');
    await tester.tap(noteBtn.first);
    await settle(tester, 10);
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/note_quran.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  });
}
