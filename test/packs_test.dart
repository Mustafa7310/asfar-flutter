import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/core/update_check.dart';
import 'package:asfar/data/packs.dart';
import 'package:asfar/screens/abd.dart' show abdTracks;

AbdPack _pack({String id = 'usul-tafsir', bool enabled = true, List<String> tracks = const []}) => AbdPack(
      id: id,
      title: 'أصول التفسير',
      instructions: 'التزم بترتيب: المسألة ثم الحكم ثم الدليل ثم الأثر، ولا تخرج عن حدود النص.',
      tracks: tracks,
      enabled: enabled,
    );

void main() {
  setUp(() => appVersion = '0.16.1');

  group('صيغة الحزمة', () {
    test('حزمة صحيحة تُقبل وتُقلَّم', () {
      final r = parsePack({
        'schema': kPackSchema,
        'id': 'naqd-nassi',
        'title': '  النقد النصي  ',
        'instructions': '  اذكر الشاهد والمخطوط قبل الحكم، ولا تجزم بما لا دليل عليه.  ',
        'version': '1.2',
        'tracks': ['variants', 'analysis'],
      });
      expect(r.error, isNull);
      expect(r.pack!.id, 'naqd-nassi');
      expect(r.pack!.title, 'النقد النصي');
      expect(r.pack!.instructions.startsWith('اذكر'), isTrue);
      expect(r.pack!.tracks, ['variants', 'analysis']);
      expect(r.pack!.enabled, isTrue);
    });

    test('schema مطلوب', () {
      expect(parsePack({'id': 'abc-pack', 'title': 'عنوان', 'instructions': 'x' * 40}).error, contains('schema'));
    });

    test('معرف غير صالح مرفوض', () {
      expect(parsePack({'schema': kPackSchema, 'id': 'AB', 'title': 'عنوان', 'instructions': 'x' * 40}).error, contains('id'));
      expect(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40}).pack, isNotNull);
    });

    test('تعليمات قصيرة أو طويلة جدًا مرفوضة', () {
      expect(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'قصير'}).error, contains('قصيرة'));
      expect(parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * (kPackMaxChars + 1)}).error, contains('أطول'));
    });

    test('مسار غير معروف مرفوض', () {
      final r = parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'tracks': ['unknown']});
      expect(r.error, contains('مسار غير معروف'));
    });

    test('minApp أحدث من التطبيق مرفوض', () {
      final r = parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'minApp': '0.17.0'}, appVersion: appVersion);
      expect(r.error, contains('أحدث'));
      final ok = parsePack({'schema': kPackSchema, 'id': 'ok-id', 'title': 'عنوان', 'instructions': 'x' * 40, 'minApp': '0.16.0'}, appVersion: appVersion);
      expect(ok.pack, isNotNull);
    });

    test('نص غير JSON مرفوض', () {
      expect(parsePack('{ليس JSON').error, contains('JSON'));
      expect(parsePack('[1,2]').error, contains('كائن JSON'));
    });

    test('التصدير يعيد صيغة تُقرأ من جديد', () {
      final p = _pack(tracks: ['analysis']);
      final again = parsePack(p.exportText(), appVersion: appVersion);
      expect(again.pack!.id, p.id);
      expect(again.pack!.tracks, ['analysis']);
    });
  });

  test('مقارنة النسخ', () {
    expect(versionAtLeast('0.16.1', '0.16.1'), isTrue);
    expect(versionAtLeast('0.17.0', '0.16.9'), isTrue);
    expect(versionAtLeast('0.16.0', '0.16.1'), isFalse);
    expect(versionAtLeast('1.0', '0.99.99'), isTrue);
  });

  group('الحقن في تعليمات العبد', () {
    setUp(() {
      PackStore.instance.packs.clear();
      PackStore.instance.packs.addAll([_pack(id: 'all-on'), _pack(id: 'off', enabled: false), _pack(id: 'variants-only', tracks: ['variants'])]);
    });

    test('الحزم الموقوفة لا تُحقن', () {
      final s = PackStore.instance.injectPrompt('الأصل', track: 'general');
      expect(s, contains('الأصل'));
      expect(s, contains('أصول التفسير'));
      expect(RegExp('## أصول التفسير').allMatches(s).length, 1, reason: 'حزمة واحدة فقط مفعّلة وفيها كل المسارات');
    });

    test('حزمة المسار المحدد تُحقن في مسارها فقط', () {
      final general = PackStore.instance.injectPrompt('', track: 'general');
      final variants = PackStore.instance.injectPrompt('', track: 'variants');
      expect(RegExp('## أصول التفسير').allMatches(general).length, 1);
      expect(RegExp('## أصول التفسير').allMatches(variants).length, 2);
    });

    test('لا يزيد عن حد الطلب ويذكر القطع', () {
      PackStore.instance.packs.clear();
      PackStore.instance.packs.add(AbdPack(id: 'long-pack', title: 'طويلة', instructions: 'ا' * kPackMaxChars));
      final s = PackStore.instance.injectPrompt('', track: 'general');
      expect(s.length, lessThan(kPackPromptBudget + 400));
      expect(s, contains('لم يُرسل لضيق الحدّ'));
    });

    test('لا حقن حين لا حزمة مفعّلة', () {
      PackStore.instance.packs.clear();
      expect(PackStore.instance.injectPrompt('نص', track: 'general'), 'نص');
    });
  });

  test('مسارات الحزم تطابق مسارات العبد', () {
    expect(kPackTracks, [for (final t in abdTracks) t.id]);
  });
}
