import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';

import 'package:asfar/data/library_store.dart';
import 'package:asfar/data/library_texts.dart';
import 'package:asfar/data/yt_captions.dart';

/// صفحة مشاهدة فيها `ytInitialPlayerResponse = null` أولًا ثم البيانات — كما
/// في يوتيوب الحقيقي (اكتُشف ذلك بالتجربة على صفحة فعلية).
String watchPage(List<Map<String, dynamic>> tracks, {String play = 'OK'}) {
  final player = {
    'playabilityStatus': {'status': play},
    'videoDetails': {'title': 'اختبار'},
    if (tracks.isNotEmpty)
      'captions': {
        'playerCaptionsTracklistRenderer': {'captionTracks': tracks}
      },
  };
  return '<html><script>var ytInitialPlayerResponse = null;</script>'
      '<script>var ytInitialPlayerResponse = ${jsonEncode(player)};</script></html>';
}

Map<String, dynamic> track(String lang, {String? kind, String base = '/api/timedtext?x=1'}) => {
      'languageCode': lang,
      'baseUrl': base,
      if (kind != null) 'kind': kind,
      'name': {'simpleText': lang},
    };

/// استجابة بترميز UTF-8 صريح: `http.Response(String)` يرمّز latin1 فيفشل مع العربية.
http.Response _resp(String body, [int code = 200]) =>
    http.Response.bytes(utf8.encode(body), code, headers: {'content-type': 'text/plain; charset=utf-8'});

const json3 = '{"events":['
    '{"tStartMs":0,"dDurationMs":3120,"segs":[{"utf8":"بسم"},{"utf8":" الله"}]},'
    '{"tStartMs":5520,"dDurationMs":0,"segs":[]},'
    '{"tStartMs":8000,"dDurationMs":2100,"segs":[{"utf8":"رب العالمين"}]}]}';

const xml = '<transcript><text start="0" dur="3.12">بسم الله</text>'
    '<text start="8" dur="2.1">رب العالمين</text></transcript>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory support;
  setUp(() async {
    final base = await Directory.systemTemp.createTemp('yt');
    support = Directory('${base.path}/support')..createSync(recursive: true);
    Directory('${base.path}/docs').createSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      return call.method == 'getApplicationSupportDirectory' ? support.path : '${base.path}/docs';
    });
    SharedPreferences.setMockInitialValues({});
  });

  group('تحليل صفحة يوتيوب', () {
    test('يتخطى ytInitialPlayerResponse = null ويقرأ المسارات', () {
      final html = watchPage([
        track('en'),
        track('ar-EG', kind: 'asr'),
        track('ar'),
      ]);
      final t = YtCaptions.captionTracks(html);
      expect(t.length, 3);
      expect(YtCaptions.pickArabic(t)!['languageCode'], 'ar', reason: 'اليدوي العربي أولًا');
    });

    test('التلقائي العربي يُقبل لو لا يوجد يدوي', () {
      final t = YtCaptions.captionTracks(watchPage([track('en'), track('ar', kind: 'asr')]));
      final p = YtCaptions.pickArabic(t)!;
      expect(p['languageCode'], 'ar');
      expect(p['kind'], 'asr');
    });

    test('لا عربي ← لا مسار', () {
      final t = YtCaptions.captionTracks(watchPage([track('en'), track('fr')]));
      expect(YtCaptions.pickArabic(t), isNull);
    });

    test('json3: أزمنة صحيحة والأحداث الفارغة تُتجاهل', () {
      final s = YtCaptions.parseJson3(json3);
      expect(s.length, 2);
      expect(s.first.t0, 0);
      expect(s.first.t1, closeTo(3.12, .001));
      expect(s.first.text, 'بسم الله');
      expect(s.last.t0, 8);
    });

    test('XML: المدة تُقرأ (dur بعد start)', () {
      final s = YtCaptions.parseXml(xml);
      expect(s.length, 2);
      expect(s.first.t1, closeTo(3.12, .001));
      expect(s.last.text, 'رب العالمين');
    });
  });

  group('جلب الترجمة', () {
    test('نجاح: نص يدوي عربي ومصدره manual', () async {
      final c = MockClient((r) async {
        if (r.url.path.contains('timedtext')) return _resp(json3);
        return _resp(watchPage([track('en'), track('ar')]));
      });
      final r = await YtCaptions.fetch('dQw4w9WgXcQ', c: c);
      expect(r.status, YtCaptions.stDone);
      expect(r.source, 'manual');
      expect(r.lang, 'ar');
      expect(r.segments.length, 2);
    });

    test('429 ← blocked، وLOGIN_REQUIRED ← blocked، ولا مسارات ← none', () async {
      final busy = MockClient((r) async => _resp('', 429));
      expect((await YtCaptions.fetch('dQw4w9WgXcQ', c: busy)).status, YtCaptions.stBlocked);

      final login = MockClient((r) async => _resp(watchPage([], play: 'LOGIN_REQUIRED')));
      expect((await YtCaptions.fetch('dQw4w9WgXcQ', c: login)).status, YtCaptions.stBlocked);

      final none = MockClient((r) async => _resp(watchPage([track('en')])));
      expect((await YtCaptions.fetch('dQw4w9WgXcQ', c: none)).status, YtCaptions.stNone);
    });

    test('بديل XML يعمل لو json3 غير مفهوم', () async {
      final c = MockClient((r) async {
        if (r.url.path.contains('timedtext')) return _resp(xml);
        return _resp(watchPage([track('ar')]));
      });
      final r = await YtCaptions.fetch('dQw4w9WgXcQ', c: c);
      expect(r.status, YtCaptions.stDone);
      expect(r.segments.length, 2);
    });
  });

  group('التخزين والدفعات', () {
    Future<void> videos(List<String> ids) async {
      await LibraryStore.writeVideos({
        'folders': [],
        'items': [
          for (var i = 0; i < ids.length; i++)
            {'id': 'v$i', 'url': 'https://youtu.be/${ids[i]}', 'title': 'ف$i', 'at': i}
        ]
      });
    }

    test('لينك جديد: النص يُخزَّن ويظهر في البحث بزمن المقطع', () async {
      final c = MockClient((r) async {
        if (r.url.path.contains('timedtext')) return _resp(json3);
        return _resp(watchPage([track('ar')]));
      });
      await videos(['dQw4w9WgXcQ']);
      final st = await LibraryTexts.fetchVideoTextNow('https://youtu.be/dQw4w9WgXcQ', client: c);
      expect(st, YtCaptions.stDone);
      final t = (await LibraryTexts.videoTexts())['dQw4w9WgXcQ']!;
      expect(t.source, 'manual');
      expect(t.fetchedAt, greaterThan(0));
      expect(t.plain, contains('رب العالمين'));
    });

    test('لا إعادة محاولة قبل أسبوع، وتُعاد بعده', () async {
      final c = MockClient((r) async => _resp('', 429));
      await videos(['aaaaaaaaaaa', 'bbbbbbbbbbb']);
      // محاولة أولى: الاثنان يُحجبان ويُسجَّل الوقت.
      expect(await LibraryTexts.fetchVideoTexts(batch: 2, client: c, gap: Duration.zero), 2);
      final s1 = await LibraryTexts.videoTextStats();
      expect(s1.blocked, 2);
      // محاولة ثانية فورًا: لا شيء (داخل الأسبوع).
      expect(await LibraryTexts.fetchVideoTexts(batch: 2, client: c, gap: Duration.zero), 0);
      // نُقدّم وقت المحاولة ٨ أيام: تُعاد المحاولة.
      final all = await LibraryTexts.videoTexts();
      for (final k in all.keys.toList()) {
        final old = all[k]!;
        all[k] = VideoText(
          videoId: old.videoId,
          url: old.url,
          title: old.title,
          lang: old.lang,
          segments: old.segments,
          status: old.status,
          source: old.source,
          fetchedAt: DateTime.now().subtract(const Duration(days: 8)).millisecondsSinceEpoch,
          at: old.at,
        );
      }
      await LibraryTexts.saveVideoText(all.values.first);
      for (final v in all.values) {
        await LibraryTexts.saveVideoText(v);
      }
      expect(await LibraryTexts.fetchVideoTexts(batch: 2, client: c, gap: Duration.zero), 2);
    });

    test('حد أقصى ٣ في التشغيل الواحد', () async {
      final c = MockClient((r) async => _resp('', 429));
      await videos(['aaaaaaaaaaa', 'bbbbbbbbbbb', 'ccccccccccc', 'ddddddddddd', 'eeeeeeeeeee']);
      expect(await LibraryTexts.fetchVideoTexts(client: c, gap: Duration.zero), 3);
      final s = await LibraryTexts.videoTextStats();
      expect(s.blocked, 3, reason: '٣ فقط في التشغيل');
    });

    test('الفيديو الذي له نص لا يُعاد جلبه', () async {
      final c = MockClient((r) async => _resp('', 429));
      await videos(['aaaaaaaaaaa']);
      await LibraryTexts.saveVideoText(const VideoText(
        videoId: 'aaaaaaaaaaa',
        segments: [VideoSegment(0, 2, 'نص موجود')],
        status: 'done',
      ));
      expect(await LibraryTexts.fetchVideoTexts(client: c, gap: Duration.zero), 0);
    });
  });
}
