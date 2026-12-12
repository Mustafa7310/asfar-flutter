# صيغة ملفات الصوت (asfar.audio.bible/1)

القرار: صوت الكتاب المقدس لكل **إصحاح** كامل، ولا توقيتات آيات. قياس التوقيتات المحسوبة لم يكن ثابتًا بين الأسطر (٠٫٢٤ ثانية متوسط الخطأ في مرقس، ٠٫٥٢ في يهوذا، وأسوأ حالة ١٫١٦ ثانية)، فلا يقفز التطبيق إلى حدّ آية محسوب ولا يقصّ الصوت على آية.

- الآية الواحدة ← لا صوت لها: لا قصّ ولا توقيت محسوب.
- إصحاح كامل ← ملف صوت الإصحاح من أوله، موسوم بصراحة أنه الإصحاح.
- لا صوت جهاز (TTS) في التطبيق إطلاقًا، ولا في الحديث والسنة والتقليدان: لا أيقونة سماعة أصلًا حيث لا تسجيل مرخّص.

## مكان الملفات في الـrelease

المنشور فعلًا (إصدار audio-nt-v1، ٢٧ سفرًا و٢٦٠ إصحاحًا و٦٥٣٬٩٤٠٬٠٨٤ بايت):

```
<base>/index.json      https://github.com/Mustafa7310/asfar-flutter/releases/download/audio-nt-v1/index.json
<base>/PHM-001.mp3     أسماء مسطحة BOOK-CHAPTER.mp3 (شرطة، وثلاث خانات للإصحاح)
<base>/MAT-001.mp3 …
```

التطبيق لا يبني أسماء الملفات بنفسه: يقرأ `url` من الفهرس كما هو، فأي تغيير في التسمية يكفي أن ينعكس في الفهرس. وأصول GitHub تُخدم بنوع `application/octet-stream`، فالمشغّل يعتمد على امتداد `.mp3` لا على نوع المحتوى، والأصول تخدم طلبات النطاق (206) وهو ما يحتاجه البث.

`<base>` مضبوط في `kBibleAudioBase` في `lib/data/audio_sources.dart` على إصدار audio-nt-v1.

## الفهرس

```json
{
  "schema": "asfar.audio.bible/1",
  "translation": "Biblica® Open New Arabic Version 2012 — نسخة صوتية",
  "attribution": {
    "publisher": "Biblica",
    "rights_holder": "Davar Audio Bibles",
    "license": "CC BY-SA 4.0",
    "license_url": "https://creativecommons.org/licenses/by-sa/4.0/",
    "source_url": "https://open.bible/bibles/biblica-open-new-arabic-version-audio-version",
    "modified": true,
    "modification": "حُوّل إلى 64 kbps أحادي القناة، والمقاطع ليست ملف الناشر الأصلي"
  },
  "books": [
    {
      "book": "PHM",
      "chapters": [
        { "chapter": 1, "url": "https://…/PHM/1.mp3", "duration": 92.4, "bytes": 741376 }
      ]
    }
  ]
}
```

## قواعد يتحقق منها التطبيق

- `schema` بالحرف `asfar.audio.bible/1`.
- `book` رمز OSIS بثلاثة أحرف كما في `p84Codes` في التطبيق (GEN, EXO, … MAT, MRK, LUK, JHN, ACT, ROM … REV).
- لكل إصحاح عنصر واحد: `chapter` رقم صحيح، `url` عنوان https كامل، `duration` بالثواني، `bytes` حجم الملف (يُعرض في قسم التنزيلات).
- الترقيم كما في نص الترجمة العربية نفسها، لا كما في ترقيم آخر.
- المضيف يخدم طلبات النطاق (GitHub release assets تخدمها) لأن التشغيل بثّ.
- الإصحاح الناقص يُحذف من الفهرس ولا يُذكر بعنوان فارغ.

## كيف يعمل في التطبيق

- التشغيل افتراضيًا بثّ: يُفتح `url` مباشرة، بلا تنزيل شيء.
- التنزيل اختياري من تبويب التنزيلات: قسم صوتي مقسّم بالسفر، يعرض حجم كل إصحاح ومجموع السفر، ويحفظ `BOOK_CHAPTER.mp3` في مجلد `asfar_audio` داخل التطبيق.
- الفهرس يُحفظ مرة واحدة (`bible_index.json`)، فيعمل قسم التنزيلات وتشغيل الإصحاح بلا إنترنت في الفهرس.
- التشغيل يفضّل الملف المنزَّل إن وُجد، وإلا يبثّ من العنوان.
- القرآن لا يدخل هذا الملف: تلاوة الآية تُبثّ من `verses.quran.com/AbdulBaset/{Murattal|Mujawwad}/mp3/SSSAAA.mp3` بلا فهرس وبلا تنزيل.
- الحديث والسنة والتقليدان: بلا صوت وبلا أيقونة سماعة.
