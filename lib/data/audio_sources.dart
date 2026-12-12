import 'dart:convert';

import 'package:http/http.dart' as http;

/// روابط الصوت ونسب المصادر في مكان واحد.
///
/// القرآن: آية آية من مضيفي مؤسسة القرآن. النمط مُتحقَّق منه فعلًا
/// (`.../AbdulBaset/Murattal/mp3/002255.mp3` يرجّع 206).
/// الكتاب المقدس: سفر كامل من أصول GitHub release، مع ملف توقيتات لكل سفر
/// يحدد بداية ونهاية كل آية داخل ملف السفر.

const kQuranAudioBase = 'https://verses.quran.com/AbdulBaset';
const kQuranReciterMurattal = 'عبد الباسط عبد الصمد (مرتل)';
const kQuranReciterMujawwad = 'عبد الباسط عبد الصمد (مجود)';
const kQuranAudioCredit = 'الصوت: عبد الباسط عبد الصمد — من مضيفي مؤسسة القرآن (verses.quran.com)';

/// رابط تلاوة آية واحدة. رقم السورة والآية بثلاث خانات كما في مضيف المؤسسة.
String quranAyahUrl(int surah, int ayah, {bool mujawwad = false}) =>
    '$kQuranAudioBase/${mujawwad ? 'Mujawwad' : 'Murattal'}/mp3/${surah.toString().padLeft(3, '0')}${ayah.toString().padLeft(3, '0')}.mp3';

/// أصل ملفات صوت الكتاب المقدس وتوقيتاته (بلا شرطة أخيرة).
/// يُملأ عند إنشاء الـrelease، وبلا قيمة يبقى زر الاستماع يقول إن الصوت لسه مش منشور.
const kBibleAudioBase = '';

const kBibleAudioTranslation = 'Biblica® Open New Arabic Version 2012 — نسخة صوتية';
const kBibleAudioCredit = 'الصوت: Biblica® — حقوق التسجيل Davar Audio Bibles — رخصة CC BY-SA 4.0. '
    'حُوّل الملف إلى 64 kbps أحادي القناة، فالمقاطع ليست ملف الناشر الأصلي.';
const kBibleAudioSourceUrl = 'https://open.bible/bibles/biblica-open-new-arabic-version-audio-version';

String bibleAudioUrl(String book) => '$kBibleAudioBase/$book.mp3';
String bibleTimingsUrl(String book) => '$kBibleAudioBase/timings/$book.json';

/// هل الصوت منشور أصلًا؟ الزر يعتمد على هذا بدل ما يوعد بشيء غير موجود.
bool get bibleAudioReady => kBibleAudioBase.trim().isNotEmpty;

class VerseSpan {
  final double start, end;
  const VerseSpan(this.start, this.end);
  Duration get startAt => Duration(milliseconds: (start * 1000).round());
}

class BibleTimings {
  final String book, audioUrl, translation;
  final double duration;
  final Map<String, VerseSpan> spans; // مفتاح «إصحاح:آية»
  const BibleTimings({required this.book, required this.audioUrl, required this.translation, required this.duration, required this.spans});

  VerseSpan? span(int chapter, int verse) => spans['$chapter:$verse'];

  /// يقرأ ملف التوقيتات (asfar.audio.timings/1). يرجع null لو الشكل غير مفهوم.
  static BibleTimings? parse(Object? raw) {
    Object? j = raw;
    if (j is String) {
      try {
        j = jsonDecode(j);
      } catch (_) {
        return null;
      }
    }
    if (j is! Map) return null;
    if ('${j['schema'] ?? ''}' != 'asfar.audio.timings/1') return null;
    final book = '${j['book'] ?? ''}'.trim();
    final audio = j['audio'];
    if (book.isEmpty || audio is! Map) return null;
    final url = '${audio['url'] ?? ''}'.trim();
    final dur = (audio['duration'] is num) ? (audio['duration'] as num).toDouble() : 0.0;
    final verses = j['verses'];
    if (url.isEmpty || dur <= 0 || verses is! List) return null;
    final spans = <String, VerseSpan>{};
    for (final e in verses) {
      if (e is! Map) continue;
      final v = '${e['v'] ?? ''}'.trim(); // BOOK.CHAPTER.VERSE
      final p = v.split('.');
      if (p.length != 3) continue;
      final ch = int.tryParse(p[1]), vs = int.tryParse(p[2]);
      final s = (e['start'] is num) ? (e['start'] as num).toDouble() : null;
      final t = (e['end'] is num) ? (e['end'] as num).toDouble() : null;
      if (ch == null || vs == null || s == null || t == null || t <= s) continue;
      spans['$ch:$vs'] = VerseSpan(s, t);
    }
    if (spans.isEmpty) return null;
    return BibleTimings(book: book, audioUrl: url, translation: '${j['translation'] ?? kBibleAudioTranslation}', duration: dur, spans: spans);
  }
}

class TimingsFetch {
  final BibleTimings? timings;
  final String? raw;
  final String? error;
  const TimingsFetch({this.timings, this.raw, this.error});
}

/// ينزّل توقيتات سفر ويرجّع النص الخام مع النسخة المقروءة (ليُحفظ النص كما هو).
Future<TimingsFetch> fetchBibleTimings(String book, {http.Client? client}) async {
  if (!bibleAudioReady) return const TimingsFetch(error: 'صوت الكتاب المقدس لسه مش منشور.');
  final c = client ?? http.Client();
  try {
    final r = await c.get(Uri.parse(bibleTimingsUrl(book))).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return TimingsFetch(error: 'تعذر تنزيل توقيتات السفر (رمز ${r.statusCode}).');
    final text = utf8.decode(r.bodyBytes);
    final t = BibleTimings.parse(text);
    if (t == null) return TimingsFetch(raw: text, error: 'ملف توقيتات السفر غير مفهوم.');
    return TimingsFetch(timings: t, raw: text);
  } catch (e) {
    return const TimingsFetch(error: 'تعذر تنزيل توقيتات السفر. تأكد من الاتصال.');
  } finally {
    if (client == null) c.close();
  }
}
