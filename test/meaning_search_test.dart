import 'dart:io';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/data/search_engine.dart';

/// عيّنة حقيقية من شارد SVD (تكوين ١:١–١٠) داخل المستودع، فلا يعتمد الاختبار
/// على ملف مؤقت في /tmp. لو العيّنة غابت نرجع للملف المؤقت ثم نتخطّى.
File? svdFixture() {
  for (final p in ['test/fixtures/svd_gen.json', '/tmp/svd_gen.json']) {
    final f = File(p);
    if (f.existsSync()) return f;
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('scanSvdMeaning finds normalized word and its Strong ids in a real SVD shard', () {
    final f = svdFixture();
    if (f == null) return; // لا عيّنة: لا شيء نختبره
    final body = f.readAsStringSync();
    final hits = scanSvdMeaning(body, 'الله'); // normalized query, no diacritics
    expect(hits, isNotEmpty);
    final gen11 = hits['Gen.1.1'];
    expect(gen11, isNotNull);
    expect(gen11!.$1, contains('الله'));
    expect(gen11.$2, contains('H0430'));
    // a word absent from Genesis yields nothing
    expect(scanSvdMeaning(body, 'المسيح'), isEmpty);
  });

  test('scanSvdMeaning matches vocalized spans against an unvocalized query', () {
    final f = svdFixture();
    if (f == null) return;
    final body = f.readAsStringSync();
    final hits = scanSvdMeaning(body, 'خلق'); // query unvocalized, shard has خَلَقَ
    expect(hits['Gen.1.1']!.$2, contains('H1254'));
  });

  test('searchMeaning end-to-end: المسيح returns Arabic SVD hits and Greek original texts', () async {
    HttpOverrides.global = null; // real network: flutter_test mocks HttpClient by default
    const ch = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async => '/tmp');
    SharedPreferences.setMockInitialValues({});
    final out = await SearchEngine.searchMeaning('المسيح');
    expect(out.groups.keys, contains('فاندايك الموسومة (عربي)'), reason: 'SVD Arabic hits expected');
    expect(out.groups.keys, contains('اليونانية (TCG)'), reason: 'Greek originals expected for an NT word');
    final greek = out.groups['اليونانية (TCG)']!;
    expect(greek.first.text.contains('Χριστ'), true, reason: 'Greek text should contain Χριστός: ${greek.first.text}');
    expect(out.total, greaterThan(2));
  }, timeout: const Timeout(Duration(minutes: 6)));
}
