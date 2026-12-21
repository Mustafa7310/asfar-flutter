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
import 'package:asfar/screens/bible.dart';
import 'package:asfar/screens/quran.dart';

/// صورة نافذة الملاحظة من داخل شاشة القسم نفسها، لا من حامل اختبار.
/// النص يُزرع في ذاكرة القارئ، ثم يُضغط العدد، فتُفتح النافذة الموحّدة.
WidgetTester? tester0;

/// يمنع أي طلب شبكة داخل الاختبار: يفشل فوراً بدل أن ينتظر مهلة ٢٥ ثانية،
/// فتبقى الخطوة ثوانٍ لا دقائق، ويظهر سبب الفشل بدل تعليق.
class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _DeadClient();
}

class _DeadClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName.toString().contains('getUrl') ||
        invocation.memberName.toString().contains('openUrl') ||
        invocation.memberName.toString().contains('open')) {
      return Future<HttpClientRequest>.error(const SocketException('لا شبكة في الاختبار'));
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> boot(WidgetTester tester) async {
    HttpOverrides.global = _NoNetwork();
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
    // الشاشة تفتح افتراضياً على arb_gna، فالفهرس والإصحاح يُزرعان بهذا المعرّف.
    await DiskCache.write(
      'asfar_bible_books_arb_gna',
      jsonEncode({
        'books': [
          {'id': 'GEN', 'commonName': 'التكوين', 'numberOfChapters': 50},
        ],
      }),
    );
    await TranslationStore.save('arb_gna', {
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

  Future<void> capture(GlobalKey key, String name) async {
    await tester0!.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final d = await img.toByteData(format: ui.ImageByteFormat.png);
      Directory('out').createSync(recursive: true);
      File('out/$name.png').writeAsBytesSync(d!.buffer.asUint8List());
    });
  }

  testWidgets('صورة نافذة الملاحظة — الكتاب المقدس', (tester) async {
    tester0 = tester;
    await boot(tester);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: BibleScreen(onSourceBack: () {}),
      ),
    ));
    await settle(tester, 16);
    // صورة تشخيصية أولاً: تُظهر حال الشاشة كما هي، حتى لو فشل الزرع أو الضغط.
    await capture(key, 'note_bible_before');
    final verse = find.textContaining('في البدء خلق الله', findRichText: true);
    if (verse.evaluate().isNotEmpty) {
      await tester.tap(verse.first);
      await settle(tester, 10);
    }
    await capture(key, 'note_bible');
    expect(verse, findsWidgets, reason: 'نص الإصحاح يجب أن يُرسم من الذاكرة المزروعة');
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('صورة نافذة الملاحظة — القرآن', (tester) async {
    tester0 = tester;
    await boot(tester);
    final key = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: QuranScreen(onSourceBack: () {}),
      ),
    ));
    await settle(tester, 16);
    await capture(key, 'note_quran_before');
    final ayah = find.textContaining('الْحَمْدُ لِلَّهِ', findRichText: true);
    if (ayah.evaluate().isNotEmpty) {
      await tester.tap(ayah.first);
      await settle(tester, 10);
    }
    await capture(key, 'note_quran_panel');
    final noteBtn = find.textContaining('اكتب ملاحظتك على هذه الآية', findRichText: true);
    if (noteBtn.evaluate().isNotEmpty) {
      await tester.tap(noteBtn.first);
      await settle(tester, 10);
    }
    await capture(key, 'note_quran');
    expect(ayah, findsWidgets, reason: 'نص السورة يجب أن يُرسم من الذاكرة المزروعة');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
