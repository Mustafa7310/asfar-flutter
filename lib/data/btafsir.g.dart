// Generated from the page catalog (ctx.COMMENTARIES, 30 books). Sources: helloao (per-chapter JSON), aquifer and sword (HTML items, not wired in the app yet).
class BTafsirBook {
  final String id, source, nameAr, author, school, lang, note, attribution;
  const BTafsirBook(this.id, this.source, this.nameAr, this.author, this.school, this.lang, this.note, this.attribution);
  bool get supported => true;
}

const btafsirSchools = <String, String>{
  "patristic": "آبائية", "critical": "نقدية", "grammatical": "تاريخية-نحوية", "linguistic": "لغوية", "devotional": "تعبدية ووعظية", "simplified": "مبسطة وعربية",
};

const btafsirLangNames = <String, String>{"ar": "العربية", "en": "الإنجليزية", "de": "الألمانية", "nl": "الهولندية", "la": "اللاتينية"};

const btafsirBooks = <BTafsirBook>[
  BTafsirBook("catena", "helloao", "كاتينا أوريا (السلسلة الذهبية)", "توما الأكويني", "patristic", "en", "أقوال الآباء على الأناجيل", ""),
  BTafsirBook("spurious", "helloao", "المقاطع المشكوك فيها في العهد الجديد اليوناني", "تيشندورف", "critical", "en", "", ""),
  BTafsirBook("jamieson-fausset-brown", "helloao", "تفسير جيميسون وفوسيت وبراون", "", "grammatical", "en", "", ""),
  BTafsirBook("john-gill", "helloao", "شرح جون جيل للكتاب كله", "", "grammatical", "en", "", ""),
  BTafsirBook("keil-delitzsch", "helloao", "تفسير كايل ودليتش للعهد القديم", "", "grammatical", "en", "", ""),
  BTafsirBook("adam-clarke", "helloao", "تفسير آدم كلارك", "", "grammatical", "en", "", ""),
  BTafsirBook("barnes", "helloao", "ملاحظات بارنز على العهد الجديد", "", "grammatical", "en", "", ""),
  BTafsirBook("john-calvin", "helloao", "تفاسير كالفن", "", "grammatical", "en", "", ""),
  BTafsirBook("calvincommentaries", "helloao", "مجموعة تفاسير كالفن", "", "grammatical", "en", "", ""),
  BTafsirBook("lightfoot", "helloao", "تفسير جون لايتفوت (خلفية يهودية تلمودية)", "", "grammatical", "en", "", ""),
  BTafsirBook("luther", "helloao", "لوثر: تعليق على مقاطع مختارة", "", "grammatical", "en", "", ""),
  BTafsirBook("geneva", "helloao", "حواشي ترجمة جنيف", "", "grammatical", "en", "", ""),
  BTafsirBook("dutkant", "helloao", "حواشي الترجمة الهولندية الرسمية (Statenvertaling)", "", "grammatical", "nl", "", ""),
  BTafsirBook("rieger", "helloao", "تفسير كارل هاينريش ريغر", "", "grammatical", "de", "", ""),
  BTafsirBook("mak", "helloao", "تفسير ماتياس أنسورغ", "", "grammatical", "de", "", ""),
  BTafsirBook("abbott", "helloao", "العهد الجديد المصوّر، لايمان أبوت", "", "grammatical", "en", "", ""),
  BTafsirBook("quoting-passages", "sword", "المقاطع الكتابية التي تقتبس من الكتاب (إحالات)", "David Troidl · Andrew Thule", "simplified", "en", "إحالات الاقتباس والتلميح بين أسفار الكتاب (وليست شرحًا) · ترقيم الإنجليزية", "CrossWire SWORD · QuotingPassages 1.2.1 · David Troidl, Andrew Thule"),
  BTafsirBook("glossa-ordinaria", "sword", "الشرح العادي (Glossa ordinaria، طبعة Migne)", "Migne (تحرير) · إعداد النص: Steven Killings (VulSearch)", "patristic", "la", "تفسير لاتيني من العصور الوسطى يجمع أقوال الآباء، وليس مجموعة آبائية مستقلة · مرجع فصول فولجاتا، لا محاذاة عددية مع الإنجليزية؛ تُعرض مادة الفصل كاملة. ١٠٧ مداخل بلا فصل مقابل لم تُضمّن، والأسفار القانونية الثانية خارج نطاق القارئ الحالي", "CrossWire SWORD · VulgGlossa 1.0.1 · VulSearch / Steven Killings"),
  BTafsirBook("dtn", "helloao", "ملاحظات ترجمة داربي", "داربي", "linguistic", "en", "", ""),
  BTafsirBook("matthew-henry", "helloao", "تفسير متى هنري", "", "devotional", "en", "", ""),
  BTafsirBook("burkitt", "helloao", "ملاحظات بيركيت التفسيرية", "", "devotional", "en", "", ""),
  BTafsirBook("biblica-arb", "aquifer", "ملاحظات بيبليكا الدراسية بالعربي", "بيبليكا", "simplified", "ar", "ترجمة آلية غير مراجعة بشريًا", "© Biblica، CC BY-SA 4.0"),
  BTafsirBook("aquifer-osn-arb", "aquifer", "ملاحظات أكويفر الدراسية المفتوحة بالعربي", "أكويفر", "simplified", "ar", "ترجمة آلية غير مراجعة بشريًا", "أكويفر / unfoldingWord، CC BY-SA 4.0"),
  BTafsirBook("uw-tn-arb", "aquifer", "ملاحظات المترجمين (unfoldingWord) بالعربي", "unfoldingWord", "simplified", "ar", "ترجمة آلية غير مراجعة بشريًا · حجم كبير", "أكويفر / unfoldingWord، CC BY-SA 4.0"),
  BTafsirBook("pnt", "helloao", "العهد الجديد للشعب", "", "simplified", "en", "", ""),
  BTafsirBook("family", "helloao", "ملاحظات الكتاب العائلي", "", "simplified", "en", "", ""),
  BTafsirBook("tfg", "helloao", "الإنجيل الرباعي وتفسير أعمال الرسل", "", "simplified", "en", "", ""),
  BTafsirBook("scofield", "helloao", "ملاحظات سكوفيلد (طبعة ١٩١٧)", "", "simplified", "en", "", ""),
  BTafsirBook("tyndale", "helloao", "ملاحظات تندل الدراسية المفتوحة", "", "simplified", "en", "", ""),
  BTafsirBook("tsk", "helloao", "كنز المعرفة الكتابية (مراجع تقاطعية وليس شرحًا)", "", "simplified", "en", "", ""),
];

/// Unavailable commentaries listed on the page (COMMENTARY_PLACEHOLDERS): school, name, reason.
const btafsirPlaceholders = <(String, String, String)>[
  ('patristic', 'قاعدة أقوال الآباء بالآية (HistoricalChristianFaith)', 'قيد التجهيز: تحتاج فلترة حقوق وتحويلًا لحجم صغير، المصدر ١٨٥ ميجا'),
  ('patristic', 'كاتينا بايبل (Catena Bible)', 'لا توجد واجهة بيانات والموقع يمنع النسخ الآلي'),
  ('patristic', 'شرح الأناجيل لابن الطيب', 'لا يوجد نص رقمي مفتوح'),
  ('patristic', 'تفسير الآباء الأولين، القمص تادرس يعقوب ملطي', 'حقوق النشر محفوظة'),
  ('patristic', 'عظات ذهبي الفم (New Advent)', 'لا يوجد تنزيل للبيانات والموقع محفوظ الحقوق'),
  ('patristic', 'شرح الآباء بالفرنسية: ذهبي الفم وأغسطينوس وجيروم', 'قيد التجهيز: مصدر آخر لم يُربط بعد'),
  ('critical', 'تفسير ماير النقدي والتفسيري للعهد الجديد (H.A.W. Meyer)', 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('critical', 'تفسير ألفورد للعهد الجديد اليوناني', 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('critical', 'جهاز الاختلافات المخطوطية للعهد الجديد', 'قيد التجهيز: مصدر آخر لم يُربط بعد'),
  ('grammatical', 'تفسير كامبردج للمدارس والكليات', 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('grammatical', 'ملاحظات بارنز على العهد القديم', 'قيد التجهيز: المصدر الحالي للعهد الجديد فقط'),
  ('grammatical', 'تفاسير يهودية (راشي، رمبان، ابن عزرا وغيرهم)', 'قيد التجهيز: تحتاج فلترة تراخيص النصوص'),
  ('linguistic', 'دراسات فنسنت في كلمات العهد الجديد', 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('linguistic', "شرح العهد الجديد اليوناني (Expositor's Greek Testament)", 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('linguistic', 'صور كلمات العهد الجديد، أ.ت. روبرتسون', 'قيد التجهيز: المتاح بأمان من متى إلى أعمال الرسل فقط، والرسائل محمية بحقوق النشر'),
  ('devotional', 'كنز داود، سبرجن', 'قيد التجهيز: مصدر آخر لم يُربط بعد'),
  ('devotional', 'تفسير المنبر (Pulpit Commentary)', 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('devotional', 'شروحات ألكسندر ماكلارين للكتاب المقدس', 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('devotional', 'ف.ب. ماير: عبر الكتاب المقدس يومًا بيوم', 'قيد التجهيز: يحتاج تحويل من صيغة SWORD'),
  ('simplified', 'تفاسير عربية معروفة (أنطونيوس فكري، ويليام مكدونالد، ويليام باركلي)', 'حقوق النشر محفوظة'),
];

const _btafsirNt = {'catena', 'spurious', 'lightfoot', 'barnes', 'abbott', 'burkitt', 'tfg', 'pnt', 'family'};

/// The page's commentaryCoverage badge text.
String btafsirCoverage(String id) {
  if (id == 'glossa-ordinaria') return 'جزئي: ٦٦ سفرًا ضمن نطاق التطبيق، ترقيم فولجاتا';
  if (id == 'quoting-passages') return '٦٠ سفرًا';
  if (_btafsirNt.contains(id)) return 'العهد الجديد';
  if (id == 'keil-delitzsch') return 'العهد القديم';
  return 'الكتاب كله';
}

const _aquiferRepos = {'biblica-arb': 'BiblicaStudyNotes', 'aquifer-osn-arb': 'AquiferOpenStudyNotes', 'uw-tn-arb': 'UWTranslationNotes'};

/// The page's meta line: author · language · المصدر · license (trailing · when a license link follows).
String btafsirMetaLine(BTafsirBook b) {
  final author = b.author.isNotEmpty ? b.author : 'المؤلف غير محدد في بيانات المصدر';
  final lang = btafsirLangNames[b.lang] ?? b.lang;
  if (b.source == 'helloao') return '$author · $lang · المصدر: HelloAO · الترخيص غير محدد ·';
  if (b.source == 'sword') return '$author · $lang · المصدر: CrossWire (SWORD) · ملكية عامة ·';
  return '$author · $lang · المصدر: أكويفر · المستودع ${_aquiferRepos[b.id]} · CC BY-SA 4.0';
}

/// The page appends a «صفحة الترخيص» link for HelloAO/SWORD items only.
bool btafsirHasLicenseLink(BTafsirBook b) => b.source != 'aquifer';
