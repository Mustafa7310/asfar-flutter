import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/ar_root.dart';
import 'package:asfar/data/search_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('جذر الكلمة', () {
    test('كلمات من جذر واحد تتطابق', () {
      expect(arSameRoot('الرحمن', 'رحمة'), isTrue);
      expect(arSameRoot('المرحومين', 'رحمة'), isTrue);
      expect(arSameRoot('استغفار', 'غفر'), isTrue);
      expect(arSameRoot('مكتبة', 'كتب'), isTrue);
      expect(arSameRoot('الصابرين', 'صبر'), isTrue);
    });

    test('كلمات من جذور مختلفة لا تتطابق', () {
      expect(arSameRoot('كتب', 'كذب'), isFalse);
      expect(arSameRoot('رحمة', 'رحل'), isFalse);
      // حروف المضارعة المفردة لا تُحذف: «نبات» ليست «بات» وليست «بيت».
      expect(arSameRoot('نبات', 'بيت'), isFalse);
      expect(arSkeleton('نبات'), isNot(arSkeleton('بيت')));
    });

    test('التطبيع يوحّد الهمزات والتاء المربوطة والألف المقصورة', () {
      expect(arSkeleton('إحسان'), arSkeleton('احسان'));
      expect(arSkeleton('هدى'), arSkeleton('هدي'));
      expect(arSkeleton('رحمة'), arSkeleton('رحمه'));
    });
  });

  group('البحث: الجذر يوسّع ولا يشهد', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('asfar_roots_test');
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
      final dir = Directory('${tmp.path}/asfar_tr')..createSync(recursive: true);
      File('${dir.path}/van.json').writeAsStringSync(jsonEncode({
        'id': 'van',
        'name': 'فان دايك',
        'complete': true,
        'chapters': {
          '19': {
            '1': {
              '1': 'طوبى للمرحومين في الارض',
              '2': 'الرب رحيم ورؤوف',
              '3': 'في البدء خلق الله السماوات',
              '4': 'رحمته واسعة الى الابد',
              '5': 'رحمة الله قريبة من المتقين',
            }
          }
        }
      }));
    });

    test('البحث الموضوعي يشهد بألفاظ الفهرس فقط، ولا نتيجة بالجذر', () async {
      final out = await SearchEngine.searchBible('الرحمة', topical: true);
      final hits = out.groups['الكتاب المقدس'] ?? const [];
      expect(hits.any((h) => h.byRoot), isFalse, reason: 'الشاهد الموضوعي لا يكون بالجذر');
      expect(hits.any((h) => h.text.contains('رحيم')), isTrue);
      expect(hits.any((h) => h.text.contains('السماوات')), isFalse);
    });

    test('البحث النصي يتوسّع بالجذر، والمطابقة الحرفية تسبقها', () async {
      final out = await SearchEngine.searchBible('رحمة', topical: false);
      final hits = out.groups['الكتاب المقدس'] ?? const [];
      expect(hits.length, greaterThanOrEqualTo(2), reason: 'الجذر يجيب «المرحومين» و«رحمته»');
      expect(hits.first.byRoot, isFalse, reason: 'المطابقة الحرفية أولًا');
      expect(hits.first.text.contains('رحمة الله'), isTrue);
      final rootHits = hits.where((h) => h.byRoot).toList();
      expect(rootHits.isNotEmpty, isTrue);
      expect(rootHits.first.text.contains('مرحومين'), isTrue);
      expect(hits.map((h) => h.text).join(' ').contains('السماوات'), isFalse);
      // الوسم ظاهر في سطر الموضع
      expect(rootHits.first.where.contains('مطابقة جذر'), isTrue);
    });
  });
}
