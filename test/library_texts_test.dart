import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:crypto/crypto.dart';
import 'package:asfar/data/library_store.dart';
import 'package:asfar/data/library_texts.dart';
import 'package:asfar/data/search_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support, docs;

  setUp(() async {
    final base = await Directory.systemTemp.createTemp('asfar_texts');
    support = Directory('${base.path}/support')..createSync(recursive: true);
    docs = Directory('${base.path}/docs')..createSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      return call.method == 'getApplicationSupportDirectory' ? support.path : docs.path;
    });
    SharedPreferences.setMockInitialValues({});
    LibraryTexts.forgetQuoteTextsCache();
  });

  /// نصوص الاقتباسات كما هي في الملف الجانبي (imageId → النص).
  Map<String, String> textsFile() {
    final f = File('${docs.path}/${LibraryTexts.quoteTextsFileName}');
    if (!f.existsSync()) return {};
    final j = jsonDecode(f.readAsStringSync());
    final items = (j is Map ? j['items'] : null) as Map? ?? const {};
    return {for (final e in items.entries) '${e.key}': '${e.value}'};
  }

  Future<File> cacheFile(String name) async {
    final d = Directory('${support.path}/packs')..createSync(recursive: true);
    return File('${d.path}/$name');
  }

  test('تفريغ فيديو يُحفظ ويُقرأ بمفتاح معرّف الفيديو', () async {
    await LibraryTexts.saveVideoText(const VideoText(
      videoId: 'abc123',
      url: 'https://youtu.be/abc123',
      title: 'حديث عن الإيمان',
      segments: [VideoSegment(0, 8, 'مقدمة'), VideoSegment(12, 20, 'والإيمان يزيد بالطاعة')],
      status: 'done',
      at: 10,
    ));
    final all = await LibraryTexts.videoTexts();
    expect(all.keys, contains('abc123'));
    expect(all['abc123']!.plain, contains('الإيمان يزيد'));
    expect(all['abc123']!.timeOf('يزيد'), 12);
  });

  test('دمج ملف السيرفر: الأحدث يفوز', () async {
    await LibraryTexts.saveVideoText(const VideoText(videoId: 'v1', title: 'قديم', segments: [VideoSegment(0, 5, 'نص قديم')], at: 5));
    await (await cacheFile('video-texts.json')).writeAsString(jsonEncode({
      'v1': {'title': 'جديد', 'status': 'done', 'at': 50, 'segments': [{'t0': 0, 't1': 5, 'text': 'نص جديد'}]},
      'v2': {'title': 'ثانٍ', 'status': 'done', 'at': 20, 'segments': [{'t0': 1, 't1': 3, 'text': 'مقطع'}]},
    }));
    await LibraryTexts.mergeVideosFromServer();
    final all = await LibraryTexts.videoTexts();
    expect(all['v1']!.title, 'جديد', reason: 'الأحدث بـ at يفوز');
    expect(all.containsKey('v2'), isTrue);
  });

  /// صورة PNG حقيقية مرسومة (لا بايتات عشوائية): نفس الرسمة بحجمين تُحاكي
  /// إعادة ترميز/تصغيرًا لنفس الصورة.
  Future<Uint8List> draw(int size, {bool other = false}) async {
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()), Paint()..color = const Color(0xFFFFFFFF));
    if (other) {
      // بنية مختلفة فعلًا (dHash يقيس البنية لا اللون): خطوط رأسية.
      for (var i = 0; i < 4; i++) {
        c.drawRect(Rect.fromLTWH(i * size / 4, 0, size / 8, size.toDouble()), Paint()..color = const Color(0xFF222222));
      }
    } else {
      c.drawRect(Rect.fromLTWH(0, 0, size.toDouble(), size / 4), Paint()..color = const Color(0xFF777777));
      c.drawCircle(Offset(size / 2, size * 0.65), size / 4, Paint()..color = const Color(0xFF333333));
    }
    final img = await rec.endRecording().toImage(size, size);
    final d = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return d!.buffer.asUint8List();
  }

  Future<String> writeImage(String id, List<int> bytes) async {
    // نكتب عبر مخزن التطبيق نفسه (له مسار مخبَّأ ثابت)، فالهاش يُقرأ من نفس المكان.
    await LibraryStore.putBlob('img', id, Uint8List.fromList(bytes));
    return sha256.convert(bytes).toString();
  }

  group('قرار المطابقة (chooseMatchMse)', () {
    test('تحت العتبة يُقبل، وفوقها لا ربط', () {
      final r = LibraryTexts.chooseMatchMse([(mse: 0.4, key: 'a')]);
      expect(r?.key, 'a');
      expect(r?.mse, 0.4);
      expect(LibraryTexts.chooseMatchMse([]), isNull);
      expect(LibraryTexts.chooseMatchMse([(mse: 3, key: 'a')]), isNull,
          reason: 'فوق العتبة (٢)');
    });
    test('أفضل مرشح لازم يكون أقل من نص تاني أفضل مرشح', () {
      expect(
          LibraryTexts.chooseMatchMse([(mse: 1, key: 'a'), (mse: 3, key: 'b')])?.key,
          'a',
          reason: '١ < ٣÷٢');
      expect(
          LibraryTexts.chooseMatchMse([(mse: 1, key: 'a'), (mse: 1.8, key: 'b')]),
          isNull,
          reason: '١ ليس أقل من ٠٫٩');
      expect(
          LibraryTexts.chooseMatchMse([(mse: 0, key: 'a'), (mse: 0, key: 'b')]),
          isNull,
          reason: 'تطابقان تامان = التباس');
      expect(
          LibraryTexts.chooseMatchMse([(mse: 1.2, key: 'b'), (mse: 0.3, key: 'a')])?.key,
          'a',
          reason: 'الترتيب لا يهم');
    });
    test('العتبة والنسبة ثابتان مسمّيان', () {
      expect(LibraryTexts.quoteMatchMaxMse, 2);
      expect(LibraryTexts.quoteMatchRatio, 2);
    });
    test('mse72: نفس الشبكة = ٠، وشبكة ناقصة = ∞', () {
      final g = [for (var i = 0; i < 72; i++) i * 3.0];
      expect(LibraryTexts.mse72(g, g), 0);
      final g2 = [for (var i = 0; i < 72; i++) i * 3.0 + 10];
      expect(LibraryTexts.mse72(g, g2), closeTo(100, 1e-9));
      expect(LibraryTexts.mse72(g, [1, 2, 3]), double.infinity);
    });
  });

  test('المرحلة ١: تطابق sha256 تام', () async {
    final bytes = await draw(120);
    final h = await writeImage('img1', bytes);
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'img1', 'folder': '', 'name': 'صورة ١', 'at': 2},
        {'id': 'img2', 'folder': '', 'name': 'صورة ٢', 'at': 3},
      ]
    });
    await (await cacheFile('quotes-text.json')).writeAsString(jsonEncode({
      h: {'text': 'الإيمان نور يهدي القلب', 'status': 'done', 'folder': 'x', 'name': 'a.png'}
    }));
    expect(await LibraryTexts.applyQuoteTexts(), 1);
    final q = await LibraryStore.readQuotes();
    final imgs = {for (final i in (q['images'] as List)) '${i['id']}': i};
    expect(textsFile()['img1'], 'الإيمان نور يهدي القلب', reason: 'النص في الملف الجانبي');
    expect(imgs['img1']!.containsKey('text'), isFalse, reason: 'ولا يُخزن في سجل SharedPreferences');
    expect(imgs['img1']!['sha256'], h);
    expect((imgs['img1']!['grid72'] as List).length, 72, reason: 'الشبكة محفوظة في السجل');
    expect(imgs['img1']!['matchMSE'], -1, reason: 'تطابق تام');
    expect(imgs['img2']!.containsKey('text'), isFalse);
  });

  test('المرحلة ٢: الشبكة تطابق نفس الصورة بعد التصغير/إعادة الترميز', () async {
    final big = await draw(400);
    final small = await draw(160);
    final other = await draw(400, other: true);
    await writeImage('big', big);
    await writeImage('small', small);
    await writeImage('other', other);
    final hBig = await LibraryTexts.quoteSha256('big');
    expect(hBig, isNot(await LibraryTexts.quoteSha256('small')),
        reason: 'البايتات مختلفة فالبصمة مختلفة');
    final gBig = await LibraryTexts.quoteGrid72('big');
    final gSmall = await LibraryTexts.quoteGrid72('small');
    final gOther = await LibraryTexts.quoteGrid72('other');
    expect(gBig.length, 72);
    expect(LibraryTexts.mse72(gBig, gSmall), lessThan(LibraryTexts.quoteMatchMaxMse),
        reason: 'نفس الصورة بحجم آخر: MSE تحت العتبة');
    expect(LibraryTexts.mse72(gBig, gOther), greaterThan(LibraryTexts.quoteMatchMaxMse),
        reason: 'صورة مختلفة: MSE فوق العتبة');

    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'small', 'folder': '', 'name': 'نسخة مصغّرة', 'at': 2},
        {'id': 'other', 'folder': '', 'name': 'صورة أخرى', 'at': 3},
      ]
    });
    await (await cacheFile('quotes-text.json')).writeAsString(jsonEncode({
      hBig: {'text': 'نص منشور للأصل', 'status': 'done', 'grid': gBig}
    }));
    expect(await LibraryTexts.applyQuoteTexts(), 1);
    final q = await LibraryStore.readQuotes();
    final imgs = {for (final i in (q['images'] as List)) '${i['id']}': i};
    expect(textsFile()['small'], 'نص منشور للأصل', reason: 'الشبكة ربطت المصغّرة بالأصل');
    expect(imgs['small']!['matchMSE'], isA<num>());
    expect((imgs['small']!['matchMSE'] as num) >= 0, isTrue);
    expect(imgs['other']!.containsKey('text'), isFalse);
  });

  test('النوع يُخزَّن مع النص، والغائب = page', () async {
    await writeImage('k1', await draw(120));
    await writeImage('k2', await draw(130, other: true));
    await writeImage('k3', await draw(140));
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'k1', 'folder': '', 'name': 'غلاف', 'at': 1},
        {'id': 'k2', 'folder': '', 'name': 'صفحة', 'at': 2},
        {'id': 'k3', 'folder': '', 'name': 'قديمة', 'at': 3},
      ]
    });
    final g1 = await LibraryTexts.quoteGrid72('k1');
    final g2 = await LibraryTexts.quoteGrid72('k2');
    final g3 = await LibraryTexts.quoteGrid72('k3');
    await (await cacheFile('quotes-text.json')).writeAsString(jsonEncode({
      'a1': {'text': 'غلاف الكتاب', 'status': 'done', 'kind': 'cover', 'grid': g1},
      'a2': {'text': 'نص صفحة مقتبسة', 'status': 'done', 'kind': 'page', 'grid': g2},
      'a3': {'text': 'نص بلا نوع', 'status': 'done', 'grid': g3},
    }));
    expect(await LibraryTexts.applyQuoteTexts(), 3);
    final q = await LibraryStore.readQuotes();
    final imgs = {for (final i in (q['images'] as List)) '${i['id']}': i};
    expect(imgs['k1']!['kind'], 'cover');
    expect(imgs['k2']!['kind'], 'page');
    expect(imgs['k3']!['kind'], 'page', reason: 'ملف قديم بلا kind');
    expect(textsFile()['k1'], 'غلاف الكتاب', reason: 'النص يُحفظ للعرض');
  });

  test('البحث يرجّع صفحات الاقتباس فقط، وكل الصور تبقى في السجل', () async {
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'p1', 'folder': '', 'name': 'ص', 'at': 1, 'text': 'الغلاطيون مذعورون', 'status': 'done', 'kind': 'page'},
        {'id': 'c1', 'folder': '', 'name': 'غ', 'at': 2, 'text': 'الغلاطيون مذعورون', 'status': 'done', 'kind': 'cover'},
        {'id': 'm1', 'folder': '', 'name': 'م', 'at': 3, 'text': 'الغلاطيون مذعورون', 'status': 'done', 'kind': 'manuscript'},
        {'id': 'b1', 'folder': '', 'name': 'ف', 'at': 4, 'text': 'الغلاطيون مذعورون', 'status': 'done', 'kind': 'blank'},
        {'id': 'ph1', 'folder': '', 'name': 'خ', 'at': 5, 'text': 'الغلاطيون مذعورون', 'status': 'done', 'kind': 'photo'},
        {'id': 'o1', 'folder': '', 'name': 'ق', 'at': 6, 'text': 'الغلاطيون مذعورون', 'status': 'done'},
      ]
    });
    final out = await SearchEngine.searchAll('الغلاطيون');
    final ids = [for (final h in (out.groups['اقتباساتي'] ?? const [])) h.target!.id]..sort();
    expect(ids, ['o1', 'p1'], reason: 'page + سجل قديم بلا نوع فقط');
    final q = await LibraryStore.readQuotes();
    expect((q['images'] as List).length, 6, reason: 'كل الصور باقية في السجل');
  });

  test('صورة منشورة واحدة لا تُسند لنصّين محليّين', () async {
    await writeImage('c1', await draw(200));
    await writeImage('c2', await draw(200));
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'c1', 'folder': '', 'name': '١', 'at': 1},
        {'id': 'c2', 'folder': '', 'name': '٢', 'at': 2},
      ]
    });
    final g1 = await LibraryTexts.quoteGrid72('c1');
    await (await cacheFile('quotes-text.json')).writeAsString(jsonEncode({
      'pub1': {'text': 'نص واحد', 'status': 'done', 'grid': g1}
    }));
    expect(await LibraryTexts.applyQuoteTexts(), 1, reason: 'واحد فقط يأخذ النص');
    expect(textsFile().length, 1, reason: 'نص واحد فقط في الملف');
  });

  test('حساب الهاش على دفعات: صورة واحدة لكل تشغيل', () async {
    await writeImage('a1', await draw(70));
    await writeImage('a2', await draw(90, other: true));
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'a1', 'folder': '', 'name': 'أ', 'at': 1},
        {'id': 'a2', 'folder': '', 'name': 'ب', 'at': 2},
      ]
    });
    await (await cacheFile('quotes-text.json')).writeAsString(jsonEncode({'nohit': {'text': 'س'}}));
    await LibraryTexts.applyQuoteTexts(maxHashPerRun: 1);
    var q = await LibraryStore.readQuotes();
    var imgs = {for (final i in (q['images'] as List)) '${i['id']}': i};
    final first = imgs.values.where((i) => '${i['sha256'] ?? ''}'.isNotEmpty).length;
    expect(first, 1, reason: 'دفعة واحدة في المرة');
    await LibraryTexts.applyQuoteTexts(maxHashPerRun: 1);
    q = await LibraryStore.readQuotes();
    imgs = {for (final i in (q['images'] as List)) '${i['id']}': i};
    expect(imgs.values.where((i) => '${i['sha256'] ?? ''}'.isNotEmpty).length, 2, reason: 'الباقي في المرة التالية');
  });

  test('دالة التشخيص ترجّع هاش أول ٣ صور بأسمائها', () async {
    await writeImage('d1', await draw(80));
    await writeImage('d2', await draw(90, other: true));
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'd1', 'folder': '', 'name': 'لقطة ١.png', 'at': 1},
        {'id': 'd2', 'folder': '', 'name': 'لقطة ٢.jpg', 'at': 2},
      ]
    });
    final rows = await LibraryTexts.diagnosticQuoteHashes();
    expect(rows.length, 2);
    expect(rows.first.name, 'لقطة ١.png');
    expect(rows.first.sha256.length, 64);
    expect(rows.first.bytes, greaterThan(0));
    expect(rows.first.grid72.length, 72, reason: 'التشخيص يرجّع الشبكة لا البصمة');
    expect(rows.map((r) => r.sha256).toSet().length, 2, reason: 'كل صورة هاشها مختلف');
  });

  test('ترحيل مرة واحدة: نص في السجل ← ملف، والسجل يبقى ميتاداتا', () async {
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [
        {'id': 'm1', 'folder': '', 'name': 'أ', 'at': 1, 'text': 'نص قديم في السجل', 'status': 'done'},
        {'id': 'm2', 'folder': '', 'name': 'ب', 'at': 2, 'text': '', 'status': 'pending'},
      ]
    });
    expect(textsFile(), isEmpty, reason: 'لا ملف قبل الترحيل');
    final t = await LibraryTexts.quoteTexts();
    expect(t['m1']!.text, 'نص قديم في السجل');
    expect(textsFile()['m1'], 'نص قديم في السجل');
    final q = await LibraryStore.readQuotes();
    for (final img in (q['images'] as List)) {
      expect(img.containsKey('text'), isFalse, reason: 'حُذف من السجل');
    }
    final p = await SharedPreferences.getInstance();
    expect(p.getInt('asfar_quote_texts_moved_v1'), 1);
    LibraryTexts.forgetQuoteTextsCache();
    expect((await LibraryTexts.quoteTexts())['m1']!.text, 'نص قديم في السجل');
  });

  test('الدفعة الافتراضية ١٠ صور في التشغيل', () async {
    for (var k = 0; k < 12; k++) {
      await writeImage('n$k', await draw(60 + k));
    }
    await LibraryStore.writeQuotes({
      'folders': [],
      'images': [for (var k = 0; k < 12; k++) {'id': 'n$k', 'folder': '', 'name': 'ص$k', 'at': k}]
    });
    await (await cacheFile('quotes-text.json')).writeAsString(jsonEncode({'x': {'text': 'لا يطابق'}}));
    await LibraryTexts.applyQuoteTexts();
    var q = await LibraryStore.readQuotes();
    var done = (q['images'] as List).where((i) => '${i['sha256'] ?? ''}'.isNotEmpty).length;
    expect(done, 10, reason: '١٠ في التشغيل الأول');
    await LibraryTexts.applyQuoteTexts();
    q = await LibraryStore.readQuotes();
    done = (q['images'] as List).where((i) => '${i['sha256'] ?? ''}'.isNotEmpty).length;
    expect(done, 12, reason: 'الباقي في التشغيل التالي');
  });

  test('البحث الشامل يشمل نص الاقتباس وتفريغ الفيديو', () async {
    await LibraryStore.writeQuotes({
      'folders': [
        {'id': 'f1', 'name': 'اقتباسات الإيمان', 'parent': '', 'cat': '', 'at': 1}
      ],
      'images': [
        {'id': 'img1', 'folder': 'f1', 'name': 'صورة ١', 'at': 2, 'text': 'الإيمان نور يهدي القلب', 'status': 'done'}
      ]
    });
    await LibraryTexts.saveVideoText(const VideoText(
      videoId: 'vid9',
      title: 'شرح الإيمان',
      segments: [VideoSegment(0, 9, 'مقدمة'), VideoSegment(12, 21, 'والإيمان يزيد بالطاعة')],
      status: 'done',
      at: 1,
    ));
    final out = await SearchEngine.searchAll('الإيمان');
    expect(out.groups['اقتباساتي'], isNotNull, reason: 'نص الاقتباس يدخل البحث');
    expect(out.groups['فيديوهاتي'], isNotNull, reason: 'تفريغ الفيديو يدخل البحث');
    final v = out.groups['فيديوهاتي']!.first;
    expect(v.where, contains('0:12'), reason: 'الزمن يظهر في سطر النتيجة');
    expect(v.target?.kind, 'video');
    expect(v.target?.id, 'vid9');
    expect(v.target?.a, 12);
    final q = out.groups['اقتباساتي']!.first;
    expect(q.target?.kind, 'quote');
    expect(q.target?.id, 'img1');
    expect(q.where, contains('اقتباسات الإيمان'), reason: 'اسم المجلد يظهر مع الصورة');
  });
}
