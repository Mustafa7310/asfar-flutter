import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/log.dart';
import 'library_texts.dart';

/// ترجمة يوتيوب نصيًا من الجهاز: لا تنزيل صوت ولا أي API مدفوع.
///
/// الخطوات: صفحة المشاهدة ← `captionTracks` من `ytInitialPlayerResponse` ←
/// رابط الترجمة بصيغة json3 (أو XML كبديل). الترجمة العربية اليدوية أولًا،
/// ثم التلقائية، وإلا لا نص.
class YtCaptions {
  /// عميل HTTP قابل للاستبدال في الاختبارات.
  static http.Client client = http.Client();

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Pixel 6) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  static Map<String, String> get _headers => {
        'User-Agent': _ua,
        'Accept-Language': 'ar,en;q=0.6',
      };

  /// الحالات المخزنة مع كل محاولة.
  static const stDone = 'done'; // نص موجود
  static const stNone = 'none'; // لا ترجمة عربية متاحة
  static const stBlocked = 'blocked'; // حجب/حد طلبات
  static const stFailed = 'failed'; // شبكة أو صيغة غير مفهومة

  /// نتيجة محاولة واحدة لفيديو واحد.
  static Future<YtResult> fetch(String videoId, {http.Client? c, Duration timeout = const Duration(seconds: 20)}) async {
    final cl = c ?? client;
    if (!RegExp(r'^[\w-]{6,20}$').hasMatch(videoId)) {
      return const YtResult(status: stFailed, error: 'معرّف فيديو غير صالح');
    }
    http.Response page;
    try {
      page = await cl
          .get(Uri.parse('https://www.youtube.com/watch?v=$videoId&hl=ar&has_verified=1'), headers: _headers)
          .timeout(timeout);
    } catch (e) {
      return YtResult(status: stFailed, error: 'شبكة: $e');
    }
    if (page.statusCode == 429 || page.statusCode == 403) {
      return YtResult(status: stBlocked, error: 'HTTP ${page.statusCode}');
    }
    if (page.statusCode != 200) {
      return YtResult(status: stFailed, error: 'HTTP ${page.statusCode}');
    }
    final body = page.body;
    if (body.contains('consent.youtube.com') || body.contains('before you continue')) {
      return const YtResult(status: stBlocked, error: 'صفحة موافقة/تحقق');
    }
    final player = playerResponse(body);
    final play = '${(player?['playabilityStatus'] as Map?)?['status'] ?? ''}';
    if (player == null) return const YtResult(status: stFailed, error: 'لا استجابة مشغّل');
    if (play == 'LOGIN_REQUIRED') {
      // يوتيوب يطلب تسجيل دخول/تحقق بوت: لا نعيد المحاولة قبل أسبوع.
      return const YtResult(status: stBlocked, error: 'LOGIN_REQUIRED (تحقق بوت)');
    }
    if (play.isNotEmpty && play != 'OK') {
      return YtResult(status: stBlocked, error: 'المشغّل: $play');
    }
    final tracks = captionTracks(body);
    final pick = pickArabic(tracks);
    if (pick == null) {
      return YtResult(status: stNone, error: tracks.isEmpty ? 'لا ترجمة للفيديو' : 'لا ترجمة عربية');
    }
    var base = '${pick['baseUrl'] ?? ''}'.trim();
    if (base.isEmpty) return const YtResult(status: stFailed, error: 'رابط الترجمة فارغ');
    // صفحة الجوال تعطي المسار نسبيًا (/api/timedtext…) — يُكمَّل بالمضيف.
    if (base.startsWith('/')) base = 'https://www.youtube.com$base';
    final url = base.contains('fmt=') ? base : '$base&fmt=json3';
    http.Response cap;
    try {
      cap = await cl.get(Uri.parse(url), headers: _headers).timeout(timeout);
    } catch (e) {
      return YtResult(status: stFailed, error: 'شبكة: $e');
    }
    if (cap.statusCode == 429 || cap.statusCode == 403) {
      return YtResult(status: stBlocked, error: 'HTTP ${cap.statusCode}');
    }
    if (cap.statusCode != 200) {
      return YtResult(status: stFailed, error: 'HTTP ${cap.statusCode}');
    }
    var segs = parseJson3(cap.body);
    if (segs.isEmpty) segs = parseXml(cap.body);
    if (segs.isEmpty) return const YtResult(status: stFailed, error: 'ترجمة فارغة');
    final kind = '${pick['kind'] ?? ''}';
    return YtResult(
      status: stDone,
      source: kind == 'asr' ? 'auto' : 'manual',
      lang: '${pick['languageCode'] ?? 'ar'}',
      segments: segs,
    );
  }

  /// مسارات الترجمة من صفحة المشاهدة. تفشل بهدوء وتعيد قائمة فارغة.
  static List<Map<String, dynamic>> captionTracks(String html) {
    final player = playerResponse(html);
    if (player == null) return const [];
    try {
      final caps = player['captions'];
      if (caps is! Map) return const [];
      final list = caps['playerCaptionsTracklistRenderer'];
      if (list is! Map) return const [];
      final tracks = list['captionTracks'];
      if (tracks is! List) return const [];
      return [
        for (final t in tracks)
          if (t is Map) Map<String, dynamic>.from(t),
      ];
    } catch (e) {
      quietCatch(e);
      return const [];
    }
  }

  /// `ytInitialPlayerResponse` من HTML الصفحة. الصفحة الحقيقية فيها الحدّ أكثر من
  /// مرة، وأولها غالبًا `var ytInitialPlayerResponse = null;` — فنتخطى أي قيمة
  /// ليست كائنًا، ونقبل أول كائن فيه `playabilityStatus` أو `videoDetails`.
  static Map<String, dynamic>? playerResponse(String html) {
    var from = 0;
    while (true) {
      final at = html.indexOf('ytInitialPlayerResponse', from);
      if (at < 0) return null;
      from = at + 1;
      var j = at + 'ytInitialPlayerResponse'.length;
      while (j < html.length && ' \t\r\n=:'.contains(html[j])) {
        j++;
      }
      if (j >= html.length || html[j] != '{') continue;
      final raw = objectAt(html, j);
      if (raw == null) continue;
      try {
        final o = jsonDecode(raw);
        if (o is! Map) continue;
        final m = Map<String, dynamic>.from(o);
        if (m.containsKey('playabilityStatus') || m.containsKey('videoDetails') || m.containsKey('captions')) {
          return m;
        }
      } catch (e) {
        quietCatch(e);
      }
    }
  }

  /// الجزء المتوازن من [s] بدءًا من قوس فتح عند [open].
  static String? objectAt(String s, int open) {
    if (open < 0 || open >= s.length || s[open] != '{') return null;
    var depth = 0;
    var inStr = false;
    var esc = false;
    for (var i = open; i < s.length; i++) {
      final c = s[i];
      if (inStr) {
        if (esc) {
          esc = false;
        } else if (c == r'\') {
          esc = true;
        } else if (c == '"') {
          inStr = false;
        }
        continue;
      }
      if (c == '"') {
        inStr = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) return s.substring(open, i + 1);
      }
    }
    return null;
  }

  /// اختيار المسار: عربية يدوية أولًا، ثم عربية تلقائية، وإلا لا شيء.
  /// عند التعدد يُفضّل `ar` بالضبط على `ar-EG` ونحوها.
  static Map<String, dynamic>? pickArabic(List<Map<String, dynamic>> tracks) {
    bool isAr(Map<String, dynamic> t) => '${t['languageCode'] ?? ''}'.toLowerCase().startsWith('ar');
    bool isManual(Map<String, dynamic> t) => '${t['kind'] ?? ''}' != 'asr';
    final manual = tracks.where((t) => isAr(t) && isManual(t)).toList();
    if (manual.isNotEmpty) return _preferExact(manual);
    final auto = tracks.where((t) => isAr(t) && !isManual(t)).toList();
    if (auto.isNotEmpty) return _preferExact(auto);
    return null;
  }

  static Map<String, dynamic> _preferExact(List<Map<String, dynamic>> ts) {
    for (final t in ts) {
      if ('${t['languageCode'] ?? ''}'.toLowerCase() == 'ar') return t;
    }
    return ts.first;
  }

  /// ترجمة بصيغة json3: كل حدث له tStartMs وdDurationMs ومقاطع نص.
  static List<VideoSegment> parseJson3(String body) {
    final out = <VideoSegment>[];
    try {
      final j = jsonDecode(body);
      final events = j is Map ? (j['events'] as List? ?? const []) : const [];
      for (final e in events) {
        if (e is! Map) continue;
        final segs = e['segs'];
        if (segs is! List) continue;
        final text = segs
            .map((s) => s is Map ? '${s['utf8'] ?? ''}' : '')
            .join()
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (text.isEmpty) continue;
        final t0 = ((e['tStartMs'] as num?)?.toDouble() ?? 0) / 1000;
        final d = ((e['dDurationMs'] as num?)?.toDouble() ?? 0) / 1000;
        out.add(VideoSegment(t0, t0 + d, text));
      }
    } catch (e) {
      quietCatch(e);
    }
    return out;
  }

  /// ترجمة بصيغة XML القديمة (بديل لو json3 غير متاح). الخصائص تُقرأ منفصلة
  /// لأن `dur` قد تأتي بعد خصائص أخرى، فلا يصلح تعبير واحد اختياري.
  static List<VideoSegment> parseXml(String body) {
    final out = <VideoSegment>[];
    final re = RegExp(r'<text([^>]*)>([\s\S]*?)</text>');
    for (final m in re.allMatches(body)) {
      final attrs = m.group(1) ?? '';
      final st = RegExp(r'\bstart="([\d.]+)"').firstMatch(attrs)?.group(1);
      final du = RegExp(r'\bdur="([\d.]+)"').firstMatch(attrs)?.group(1);
      if (st == null) continue;
      final t0 = double.tryParse(st) ?? 0;
      final d = double.tryParse(du ?? '') ?? 0;
      final text = _unescape(m.group(2) ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      out.add(VideoSegment(t0, t0 + d, text));
    }
    return out;
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
        final n = int.tryParse(m.group(1) ?? '');
        return n == null || n <= 0 || n > 0x10FFFF ? m.group(0)! : String.fromCharCode(n);
      });
}

/// نتيجة محاولة جلب ترجمة.
class YtResult {
  final String status; // YtCaptions.stDone / stNone / stBlocked / stFailed
  final String source; // manual | auto
  final String lang;
  final List<VideoSegment> segments;
  final String error;

  const YtResult({
    required this.status,
    this.source = '',
    this.lang = '',
    this.segments = const [],
    this.error = '',
  });

  bool get ok => status == YtCaptions.stDone && segments.isNotEmpty;
}
