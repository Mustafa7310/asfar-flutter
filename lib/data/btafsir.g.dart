// Generated from the page catalog (ctx.COMMENTARIES, 30 books). Sources: helloao (per-chapter JSON), aquifer and sword (HTML items, not wired in the app yet).
class BTafsirBook {
  final String id, source, nameAr, author, school, lang, note, attribution;
  const BTafsirBook(this.id, this.source, this.nameAr, this.author, this.school, this.lang, this.note, this.attribution);
  bool get supported => source == 'helloao';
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
