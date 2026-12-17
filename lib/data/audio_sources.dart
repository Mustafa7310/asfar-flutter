import 'dart:convert';

import 'package:http/http.dart' as http;
import '../core/num_safe.dart';

/// روابط الصوت ونسب المصادر في مكان واحد.
///
/// القرآن: تلاوة آية آية بالبث من مضيفي مؤسسة القرآن. النمط مُتحقَّق منه فعلًا
/// (`.../AbdulBaset/Murattal/mp3/002255.mp3` يرجّع 206).
///
/// الكتاب المقدس: صوت لكل إصحاح (لا آية) من أصول GitHub release. لا توقيتات آيات
/// في الإصدار: قياسها لم يكن ثابتًا بين الأسطر (٠٫٢٤ث في مرقس و٠٫٥٢ث في يهوذا،
/// وأسوأ حالة ١٫١٦ث)، فالتطبيق لا يقفز إلى حدّ آية محسوب.
///
/// الحديث والسنة والتقليدان: لا صوت. لا تسجيل مرخّص لها، ولا صوت جهاز في التطبيق.

const kQuranAudioBase = 'https://verses.quran.com/AbdulBaset';
const kQuranReciterMurattal = 'عبد الباسط عبد الصمد (مرتل)';
const kQuranReciterMujawwad = 'عبد الباسط عبد الصمد (مجود)';
const kQuranAudioCredit = 'الصوت: عبد الباسط عبد الصمد — من مضيفي مؤسسة القرآن (verses.quran.com)';

/// رابط تلاوة آية واحدة. رقم السورة والآية بثلاث خانات كما في مضيف المؤسسة.
String quranAyahUrl(int surah, int ayah, {bool mujawwad = false}) =>
    '$kQuranAudioBase/${mujawwad ? 'Mujawwad' : 'Murattal'}/mp3/${surah.toString().padLeft(3, '0')}${ayah.toString().padLeft(3, '0')}.mp3';

/// ⚠️ مكان عنوان الصوت الوحيد في التطبيق.
/// أصل ملفات صوت الكتاب المقدس (١١٨٩ إصحاحًا، ٦٦ سفرًا، ٢٫٧٥ جيجا)، ونوع المحتوى
/// application/octet-stream فالتعويل على امتداد .mp3 لا على النوع.
///
/// قاعدة ثابتة: هذا الملف وحده يعرف المضيف. لا يُبنى رابط أصل في أي مكان آخر،
/// ولا تُستنتج أسماء الملفات: التطبيق يقرأ `url` من الفهرس كما هو. فلو انتقل
/// الاستضافة (مثلًا لو صار مستودع التطبيق خاصًا) يتغيّر هذا السطر وحده.
const kBibleAudioBase = 'https://github.com/Mustafa7310/asfar-flutter/releases/download/audio-ot-v1';

const kBibleAudioTranslation = 'Biblica® Open New Arabic Version 2012 — نسخة صوتية';
const kBibleAudioCredit = 'الصوت: Biblica® — حقوق التسجيل Biblica وDavar Partners International — رخصة CC BY-SA 4.0. '
    'حوّله أسفار إلى MP3 بجودة 64 kbps أحادي القناة، فالمقاطع ليست ملف الناشر الأصلي.';
const kBibleAudioSourceUrl = 'https://open.bible/bibles/biblica-open-new-arabic-version-audio-version';
/// مشتق من الأصل أعلاه، لا عنوان ثانٍ يُحرَّر يدويًا.
const kBibleAudioIndexUrl = '$kBibleAudioBase/index.json';

/// صوت القرآن سورة سورة: ملف واحد لكل سورة كاملة من مضيف QuranicAudio
/// (تلاوة عبد الباسط عبد الصمد، مرتل) — نفس القارئ الذي يُبَث منه الآية آية،
/// فما ينزل من التنزيلات يعمل بلا إنترنت وبنفس الصوت الذي سمعه المستخدم.
/// النمط مُتحقَّق منه فعلًا: /abdul_basit_murattal/001.mp3 يرجّع audio/mpeg.
const kQuranSurahBase = 'https://download.quranicaudio.com/quran/abdul_basit_murattal';

/// رابط سورة كاملة. رقم السورة بثلاث خانات كما في مضيف المصدر.
String quranSurahUrl(int surah) => '$kQuranSurahBase/${surah.toString().padLeft(3, '0')}.mp3';

/// اسم ملف السورة المنزَّلة (نفس الاسم في التنزيلات وفي التشغيل).
String quranSurahFileName(int surah) => 'quran_${surah.toString().padLeft(3, '0')}.mp3';

/// هل الصوت منشور أصلًا؟ الأزرار تعتمد على هذا بدل ما توعد بشيء غير موجود.
bool get bibleAudioReady => kBibleAudioBase.trim().isNotEmpty;

/// اسم ملف الإصحاح المنزَّل (نفس الاسم في التنزيلات وفي التشغيل).
String audioFileName(String book, int chapter) => 'audio_${book}_$chapter.mp3';

class BibleChapterAudio {
  final String book;
  final int chapter;
  final String url;
  final double duration;
  final int bytes;
  const BibleChapterAudio({required this.book, required this.chapter, required this.url, required this.duration, required this.bytes});
}

/// فهرس صوت الكتاب المقدس: إصحاح لكل عنصر، مجمّعًا بالسفر.
class BibleAudioIndex {
  final String translation;
  final Map<String, List<BibleChapterAudio>> byBook;
  const BibleAudioIndex({required this.translation, required this.byBook});

  List<BibleChapterAudio> chaptersOf(String book) => byBook[book] ?? const [];
  BibleChapterAudio? chapter(String book, int ch) => chaptersOf(book).where((c) => c.chapter == ch).firstOrNull;
  int get totalBytes => byBook.values.expand((e) => e).fold(0, (s, c) => s + c.bytes);

  static BibleAudioIndex? parse(Object? raw) {
    Object? j = raw;
    if (j is String) {
      try {
        j = jsonDecode(j);
      } catch (_) {
        return null;
      }
    }
    if (j is! Map || '${j['schema'] ?? ''}' != 'asfar.audio.bible/1') return null;
    final books = j['books'];
    if (books is! List) return null;
    final byBook = <String, List<BibleChapterAudio>>{};
    for (final b in books) {
      if (b is! Map) continue;
      final book = '${b['book'] ?? ''}'.trim();
      final chs = b['chapters'];
      if (book.isEmpty || chs is! List) continue;
      final list = <BibleChapterAudio>[];
      for (final c in chs) {
        if (c is! Map) continue;
        final ch = c['chapter'];
        final url = '${c['url'] ?? ''}'.trim();
        if (ch is! num || url.isEmpty) continue;
        list.add(BibleChapterAudio(
          book: book,
          chapter: ch.toInt(),
          url: url,
          duration: c['duration'] is num ? asDouble(c['duration']) : 0,
          bytes: c['bytes'] is num ? asInt(c['bytes']) : 0,
        ));
      }
      if (list.isNotEmpty) byBook[book] = list..sort((a, b) => a.chapter.compareTo(b.chapter));
    }
    if (byBook.isEmpty) return null;
    return BibleAudioIndex(translation: '${j['translation'] ?? kBibleAudioTranslation}', byBook: byBook);
  }
}

class IndexFetch {
  final BibleAudioIndex? index;
  final String? raw;
  final String? error;
  const IndexFetch({this.index, this.raw, this.error});
}

/// ينزّل فهرس صوت الكتاب المقدس ويرجّع النص الخام (ليُحفظ كما هو).
Future<IndexFetch> fetchBibleAudioIndex({http.Client? client}) async {
  if (!bibleAudioReady) return const IndexFetch(error: 'صوت الكتاب المقدس غير منشور بعد.');
  final c = client ?? http.Client();
  try {
    final r = await c.get(Uri.parse(kBibleAudioIndexUrl)).timeout(const Duration(seconds: 20));
    if (r.statusCode == 404 || r.statusCode == 403) {
      return IndexFetch(error: 'فهرس الصوت غير متاح من مصدره الحالي (رمز ${r.statusCode}) — يبدو أن المصدر غيّر موقعه.');
    }
    if (r.statusCode != 200) return IndexFetch(error: 'تعذر تنزيل فهرس الصوت (رمز ${r.statusCode}).');
    final text = utf8.decode(r.bodyBytes);
    final idx = BibleAudioIndex.parse(text);
    if (idx == null) return IndexFetch(raw: text, error: 'ملف فهرس الصوت غير مفهوم.');
    return IndexFetch(index: idx, raw: text);
  } catch (e) {
    return const IndexFetch(error: 'تعذر تنزيل فهرس الصوت. تأكد من الاتصال.');
  } finally {
    if (client == null) c.close();
  }
}
