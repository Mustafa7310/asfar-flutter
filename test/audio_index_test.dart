import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/data/audio_sources.dart';

/// شكل الفهرس الحقيقي المنشور (audio-nt-v1) — نموذج مصغّر من أول سفرين.
const _real = '''
{
  "schema": "asfar.audio.bible/1",
  "translation": "Biblica Open New Arabic Version 2012 (Arabic audio edition)",
  "attribution": {"publisher": "Biblica, Inc.", "license": "CC BY-SA 4.0", "modified": true},
  "books": [
    {"book": "PHM", "chapters": [{"chapter": 1, "url": "https://github.com/Mustafa7310/asfar-flutter/releases/download/audio-nt-v1/PHM-001.mp3", "duration": 230.64, "bytes": 1845549}]},
    {"book": "MAT", "chapters": [
      {"chapter": 1, "url": "https://github.com/Mustafa7310/asfar-flutter/releases/download/audio-nt-v1/MAT-001.mp3", "duration": 230.64, "bytes": 1845549},
      {"chapter": 2, "url": "https://github.com/Mustafa7310/asfar-flutter/releases/download/audio-nt-v1/MAT-002.mp3", "duration": 200.1, "bytes": 1600000}
    ]}
  ]
}
''';

void main() {
  test('فهرس الصوت الحقيقي يُقرأ ويُفهرس بالسفر والإصحاح', () {
    final idx = BibleAudioIndex.parse(_real);
    expect(idx, isNotNull);
    expect(idx!.byBook.length, 2);
    expect(idx.chaptersOf('MAT').length, 2);
    expect(idx.chapter('MAT', 2)!.url.endsWith('MAT-002.mp3'), isTrue);
    expect(idx.chapter('PHM', 1)!.duration, closeTo(230.64, 0.001));
    expect(idx.totalBytes, 1845549 + 1845549 + 1600000);
    expect(idx.translation.contains('Biblica'), isTrue);
  });

  test('الفهرس يرفض الصيغ الخاطئة', () {
    expect(BibleAudioIndex.parse('{ليس JSON'), isNull);
    expect(BibleAudioIndex.parse('{"schema":"asfar.audio.bible/2","books":[]}'), isNull);
    expect(BibleAudioIndex.parse('{"schema":"asfar.audio.bible/1","books":[]}'), isNull);
    final noUrl = jsonEncode({
      'schema': 'asfar.audio.bible/1',
      'books': [
        {'book': 'MAT', 'chapters': [{'chapter': 1, 'duration': 10, 'bytes': 5}]}
      ]
    });
    expect(BibleAudioIndex.parse(noUrl), isNull, reason: 'إصحاح بلا رابط لا يُدخل');
  });

  test('اسم ملف الإصحاح المنزَّل ثابت بين التنزيل والتشغيل', () {
    expect(audioFileName('PHM', 1), 'audio_PHM_1.mp3');
    expect(audioFileName('1CO', 13), 'audio_1CO_13.mp3');
  });

  test('روابط القرآن بالصيغة المتحقق منها', () {
    expect(quranAyahUrl(2, 255), 'https://verses.quran.com/AbdulBaset/Murattal/mp3/002255.mp3');
    expect(quranAyahUrl(1, 1, mujawwad: true), 'https://verses.quran.com/AbdulBaset/Mujawwad/mp3/001001.mp3');
  });

  test('أصل صوت الكتاب المقدس منشور ولا شيء يعتمد على نوع المحتوى', () {
    expect(bibleAudioReady, isTrue);
    expect(kBibleAudioBase.contains('/releases/download/audio-nt-v1'), isTrue);
    expect(kBibleAudioIndexUrl.endsWith('/index.json'), isTrue);
  });
}
