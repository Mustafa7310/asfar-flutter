# صيغة ملفات توقيتات الصوت (asfar.audio.timings/1)

التطبيق يبثّ ملف السفر كاملًا من عنوانه، ويقرأ ملف توقيتات صغير لكل سفر ليعرف من أين تبدأ كل آية وتنتهي، فيبدأ التشغيل من موضع الآية ويتوقف عند نهايتها. ملف التوقيتات لا يحتاج تنزيل الصوت، والتشغيل لا يحتاج تنزيل السفر.

## مكان الملفات في الـrelease

```
<base>/MAT.mp3                  ملف صوت السفر (64 kbps أحادي القناة)
<base>/timings/MAT.json         توقيتات سفر متى
<base>/timings/index.json       فهرس السفر (اختياري لكن مفيد لشاشة التنزيلات)
```

`<base>` هو عنوان الـrelease، ويوضع في `kBibleAudioBase` في `lib/data/audio_sources.dart` بلا شرطة أخيرة.

## ملف السفر

```json
{
  "schema": "asfar.audio.timings/1",
  "book": "PHM",
  "translation": "Biblica® Open New Arabic Version 2012 — نسخة صوتية",
  "audio": {
    "url": "https://github.com/Mustafa7310/asfar-flutter/releases/download/audio-v1/PHM.mp3",
    "duration": 92.40,
    "bitrate_kbps": 64,
    "channels": 1,
    "sample_rate": 22050
  },
  "attribution": {
    "publisher": "Biblica",
    "rights_holder": "Davar Audio Bibles",
    "license": "CC BY-SA 4.0",
    "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
    "source_url": "https://open.bible/bibles/biblica-open-new-arabic-version-audio-version",
    "modified": true,
    "modification": "حُوّل إلى 64 kbps أحادي القناة، والمقاطع ليست ملف الناشر الأصلي"
  },
  "verses": [
    { "v": "PHM.1.1", "start": 0.00, "end": 3.12 },
    { "v": "PHM.1.2", "start": 3.12, "end": 6.80 }
  ]
}
```

## ملف الفهرس

```json
{
  "schema": "asfar.audio.index/1",
  "translation": "Biblica® Open New Arabic Version 2012 — نسخة صوتية",
  "books": [
    { "book": "PHM", "audio": ".../PHM.mp3", "timings": ".../timings/PHM.json", "duration": 92.40, "bytes": 741376, "verses": 25 }
  ]
}
```

## قواعد يتحقق منها التطبيق

- `schema` بالحرف `asfar.audio.timings/1`، و`book` رمز OSIS بثلاثة أحرف كما في `p84Codes` في التطبيق (GEN, EXO, … MAT, MRK, LUK, JHN, ACT, ROM … REV).
- `v` بصيغة `BOOK.CHAPTER.VERSE` بأرقام بلا أصفار بادئة.
- `start` و`end` بالثواني، عشريان بخانتين، و`end > start`.
- الترتيب تصاعدي، وبداية الآية التالية لا تسبق نهاية السابقة (التساوي مسموح).
- `end` الأخيرة لا تتجاوز `audio.duration`.
- كل آية في نص السفر تظهر مرة واحدة. الآية غير المسموعة تُذكر بـ`start = end` مساوية لنهاية السابقة مع `"silent": true` بدل حذفها، حتى لا ينزاح ترقيم ما بعدها.
- `audio.url` عنوان كامل (https) للملف نفسه، و`audio.duration` بطول الملف الحقيقي بفارق لا يزيد على نصف ثانية.

## ما يعتمد عليه التطبيق

- البث: `audio.url` يُفتح مباشرة، والتطبيق يقفز إلى `start` بطلب نطاق (range)، فيلزم أن يخدم المضيف النطاقات (GitHub release assets تخدمها).
- التوقيتات تُنزَّل مرة وتُحفظ في الجهاز (كيلوبايتات)، فالسفر يعمل بعدها بلا إنترنت في التوقيتات.
- التنزيل الكامل لسفر (من تبويب التنزيلات) يحفظ `BOOK.mp3` مع `timings_BOOK.json`، والتشغيل يفضّل الملف المحلي إن وُجد.
- القرآن لا يدخل هذا الملف: تلاوة الآية تُبثّ من `verses.quran.com/AbdulBaset/{Murattal|Mujawwad}/mp3/SSSAAA.mp3` بلا توقيتات وبلا تنزيل.
- الحديث والسنة والتقليدان: قراءة بجهاز المستخدم (TTS) موسومة «تجريبي»، بلا ملفات ولا تنزيل.
