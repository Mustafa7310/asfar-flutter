# نشر كَاتَالُوج الإضافات

التطبيق يقرأ الكَاتَالُوج من عنوان ثابت في `lib/data/packs.dart`:

```
https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/main/packs/catalog.json
```

المستودع `Mustafa7310/asfar-flutter` عام، فلا يحتاج الملف أي خدمة إضافية ولا GitHub Pages، ولا يُمسّ مستودع الموقع `asfar-web`.

## خطوات النشر

1. أنشئ مجلدًا باسم `packs` في جذر فرع `main` من `asfar-flutter`.
2. ضع فيه `catalog.json` (هذا الملف) وملفًا لكل حزمة، مثل `packs/usul-tafsir.json`.
3. أضف سطرًا لكل حزمة في `catalog.json`، بعنوانها الخام:

```json
{
  "v": 1,
  "packs": [
    {
      "id": "usul-tafsir",
      "title": "أصول التفسير",
      "summary": "سطر واحد يشرح الحزمة",
      "version": "1.0",
      "minApp": "0.16.1",
      "tracks": ["general", "analysis"],
      "url": "https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/main/packs/usul-tafsir.json"
    }
  ]
}
```

4. ارفع التغيير. بعد دقائق يظهر في التطبيق عند «حدّث الكَاتَالُوج».

تنبيه: أي دفعة إلى `main` تشغّل `build-apk` في GitHub Actions. فالأفضل أن يُنشر الكَاتَالُوج مع أول دفعة بناء مسموح بها، لا وحده.
لو أردت النشر الآن بلا بناء: أنشئ فرعًا باسم `data` وضع فيه `packs/catalog.json`، والفرع `data` غير مذكور في مشغّلات `build.yml` فلا يبني. ساعتها يتغيّر سطر واحد في `lib/data/packs.dart`:

```dart
const kPacksCatalogUrl = 'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/data/packs/catalog.json';
```

## صيغة الحزمة (asfar.pack/1)

| الحقل | مطلوب | القاعدة |
| --- | --- | --- |
| `schema` | نعم | `asfar.pack/1` بالحرف |
| `id` | نعم | حروف إنجليزية صغيرة وأرقام و`-` أو `_`، من ٣ إلى ٤٠ |
| `title` | نعم | من ٢ إلى ٨٠ حرفًا |
| `instructions` | نعم | من ٢٠ إلى ٦٠٠٠ حرف |
| `summary` | لا | حتى ٢٠٠ حرف |
| `version` | لا | مثل `1` أو `1.2` أو `1.2.3` |
| `minApp` | لا | رقم نسخة؛ الحزمة تُرفض في نسخة أقدم برسالة تذكر النسختين |
| `tracks` | لا | من: general, analysis, discussion, variants, compare, canon, sources, roots. بلا مسارات = كل المسارات |

أي خطأ يُعرض في التطبيق بالعربية مع اسم الحقل، فلا تُنشر حزمة لا تُقرأ.

## ملاحظات

- التعليمات تُرسل مع كل طلب، فالحزمة الطويلة تستهلك من حدّ اليوم المجاني أو من رصيد مفتاح المستخدم. المرسل في الطلب الواحد ٤٠٠٠ حرف كحد أقصى، وما زاد يُقطع ويُذكر ذلك في الطلب.
- الحزم تُخزَّن في الجهاز وتدخل النسخة الاحتياطية، ولا كود فيها ولا صلاحيات.
- ملف `example-pack.json` هنا للتوضيح فقط؛ استبدل عنوانه وتعليماته أو احذفه.
- `tool/pack_check.dart` يفحص المنطق، ويمكن فحص أي ملف حزمة قبل نشره بنفس الدالة `parsePack`.
