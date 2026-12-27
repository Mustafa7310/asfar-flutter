import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/ar_root.dart';
import 'library_store.dart';
import 'library_texts.dart';
import 'beblia_repo.dart';
import 'bible_repo.dart';
import 'bolls_repo.dart';
import 'dl_catalog.dart';
import 'dl_service.dart';
import 'hadith_store.dart';
import 'church_store.dart';
import 'jewish_repo.dart';
import 'jewish_parse.dart';
import 'btafsir_parse.dart';
import 'qtafsir.g.dart';
import 'ling_online.dart';
import 'original_lang.dart';
import 'refs.dart';
import 'translation_store.dart';
import '../core/log.dart';
import '../core/num_safe.dart';

/// محرك البحث الشامل — منقول عن searchAll و executeUnifiedSearch في asfar011.html (0.11.0).
///
/// يبحث في: القرآن الكريم (متن كامل يُجلب مرة واحدة ويُخزَّن محليًا بنفس معرف الموقع
/// quran-search-corpus:v1، وعند فشل الجلب يُبحث في السور المخزنة مؤقتًا)، الترجمات
/// المنزَّلة عبر TranslationStore والفصول المقروءة المخزنة مؤقتًا (مفاتيح asfar_bible_*)،
/// كتب الحديث المنزَّلة عبر HadithStore، الملاحظات (asfar_verse_notes_v1 و
/// asfar_lexical_notes_v1)، وفي الوضع الموضوعي تُضاف شواهد المفاهيم المطابقة من
/// ParallelsData.concepts.
///
/// أقسام الموقع التي لا يملك هذا المحرك مخازنها (التقليد اليهودي، التقليد الكنسي،
/// التفاسير) لا تظهر في النتائج — انظر REPORT.md.

/// وجهة فتح نتيجة: يمرَّر إلى onOpenHit الذي يوصّله المنسّق بأقسام التطبيق.
class SearchTarget {
  final String kind; // bible | quran | hadith | note | concept
  final String id; // معرف الترجمة، أو مفتاح الملاحظة، أو فارغ
  final int a, b, c; // bible: سفر/إصحاح/آية · quran: سورة/آية · hadith: فهرس الكتاب/رقم الحديث
  final Ref? ref; // concept فقط
  const SearchTarget._(this.kind, this.id, this.a, this.b, this.c, this.ref);
  factory SearchTarget.bible(String versionId, int book, int chapter, int verse) =>
      SearchTarget._('bible', versionId, book, chapter, verse, null);
  factory SearchTarget.quran(int surah, int ayah) => SearchTarget._('quran', '', surah, ayah, 0, null);
  factory SearchTarget.hadith(int bookIndex, int n) => SearchTarget._('hadith', '', bookIndex, n, 0, null);
  factory SearchTarget.note(String key) => SearchTarget._('note', key, 0, 0, 0, null);
  factory SearchTarget.concept(Ref ref) => SearchTarget._('concept', '', 0, 0, 0, ref);
  /// صورة اقتباس: id = معرّف الصورة.
  factory SearchTarget.quote(String imageId) => SearchTarget._('quote', imageId, 0, 0, 0, null);
  /// فيديو: id = معرّف الفيديو، a = الثانية التي وردت فيها الكلمة.
  factory SearchTarget.video(String videoId, int seconds) => SearchTarget._('video', videoId, seconds, 0, 0, null);
}

class SearchHit {
  final String group; // اسم القسم كما في الموقع
  final String where; // الموضع (سطر العنوان في بطاقة النتيجة)
  final String text; // النص الكامل؛ يُقتطع عند العرض إلى 900 حرف مثل الموقع
  final int score; // ترتيب الوضع الموضوعي في بحث الترجمات
  final SearchTarget? target;
  /// مطابقة بالجذر وحده: تُعرض بعد الشواهد المباشرة وموسومة، فلا تُقدَّم شاهدًا للموضوع.
  final bool byRoot;
  const SearchHit(this.group, this.where, this.text, {this.score = 0, this.target, this.byRoot = false});
}

class SearchOutcome {
  final List<String> order = [];
  final Map<String, List<SearchHit>> groups = {};
  final Map<String, int> counts = {};
  String quranWarning = '';
  String error = '';
  bool sourcesEmpty = false; // لا ترجمات متاحة محليًا إطلاقًا (بحث نطاق الكتاب المقدس)
  List<String> topicNames = const [];
  List<String> topicRawTerms = const [];
  List<String> topicTokens = const [];
  bool get empty => groups.isEmpty;
  int get total => counts.values.fold(0, (a, b) => a + b);
}

class TopicTerms {
  final List<String> terms, rawTerms, topics, tokens;
  const TopicTerms(this.terms, this.rawTerms, this.topics, this.tokens);
}

/// normalize() في الموقع: تجريد العلامات، أحرف صغيرة، ألف موحدة، بلا تطويل، ى→ي (بلا ة→ه).
String searchNormalize(String value) {
  var s = value
      .replaceAll(RegExp('[\u0300-\u036F\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u08D3-\u08FF]'), '')
      .toLowerCase()
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('\u0640', '')
      .replaceAll('ى', 'ي');
  return s;
}

/// normalizeArabic في الموقع (لمنطق الموضوعات): يضيف ة→ه وإزالة غير الحروف.
String topicNormalize(String s) => s
    .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp('[^\\w\\s\u0600-\u06FF]'), '')
    .trim();

/// TOPIC_CATALOG في الموقع (٣٠ موضوعًا) — نفس البيانات حرفيًا.
const topicCatalog = <String, List<String>>{
  'الله وصفاته': ['الله', 'الرب', 'الإله', 'القدير', 'الرحمن', 'الرحيم', 'القداسة', 'المجد'],
  'الخلق والطبيعة': ['خلق', 'السماوات', 'الأرض', 'البدء', 'النور', 'البحر', 'الشجر', 'الحيوان'],
  'الملائكة والأرواح': ['ملاك', 'ملائكة', 'ملاك الرب', 'روح', 'أرواح', 'كاروبيم', 'سيرافيم'],
  'الوحي والنبوة': ['نبي', 'أنبياء', 'نبوة', 'رؤيا', 'وحي', 'قال الرب', 'هكذا يقول الرب'],
  'العهود والمواثيق': ['عهد', 'ميثاق', 'وعد', 'وعدت', 'قسم', 'أقسم', 'علامة العهد'],
  'الشريعة والوصايا': ['شريعة', 'وصية', 'وصايا', 'ناموس', 'أحكام', 'فرائض', 'أوصى'],
  'العبادة والطقوس': ['عبادة', 'صلاة', 'صلوا', 'يصلي', 'سجود', 'ذبيحة', 'صوم', 'ترنيم'],
  'الهيكل والمقدسات': ['هيكل', 'مقدس', 'قدس', 'مذبح', 'تابوت', 'خيمة الاجتماع', 'بيت الرب'],
  'الكهنوت والخدمة': ['كاهن', 'كهنة', 'كهنوت', 'لاوي', 'خدمة', 'خادم', 'رئيس الكهنة'],
  'الخطيئة والشر': ['خطيئة', 'خطايا', 'شر', 'إثم', 'فساد', 'معصية', 'ذنب'],
  'التوبة والخلاص': ['توبة', 'تاب', 'توبوا', 'غفر', 'مغفرة', 'خلاص', 'مخلص', 'نجاة'],
  'الإيمان والأعمال': ['إيمان', 'آمن', 'يؤمن', 'مؤمن', 'أعمال', 'بر', 'ثقة'],
  'المسيح والرسالة': ['المسيح', 'يسوع', 'ابن الإنسان', 'ابن الله', 'رسول', 'رسالة', 'إنجيل'],
  'الحكمة والأمثال': ['حكمة', 'حكيم', 'أمثال', 'مثل', 'فهم', 'عقل', 'معرفة'],
  'الأسرة والزواج': ['زواج', 'زوج', 'زوجة', 'أب', 'أم', 'أولاد', 'أبناء', 'أسرة'],
  'المرأة ومكانتها': ['امرأة', 'نساء', 'زوجة', 'ابنة', 'أم', 'أرملة', 'عذراء'],
  'المجتمع والعدالة': ['عدل', 'عدالة', 'فقير', 'مساكين', 'يتيم', 'غريب', 'ظلم', 'إنصاف'],
  'الملوك والسلطة': ['ملك', 'ملوك', 'مملكة', 'عرش', 'سلطان', 'حاكم', 'رئيس'],
  'الحرب والسلام': ['حرب', 'قتال', 'سلام', 'سلامًا', 'سيف', 'عدو', 'صلح'],
  'الموت والآخرة': ['موت', 'مات', 'قيامة', 'قبر', 'حياة أبدية', 'آخرة', 'دينونة', 'سماء'],
  'الأخلاق والفضائل': ['أخلاق', 'فضيلة', 'فضائل', 'خلق', 'تواضع', 'كرم', 'عفة'],
  'الصلاة والدعاء': ['دعاء', 'ادع', 'صلاة', 'تضرع', 'ابتهال', 'سجود'],
  'الصيام والزكاة والصدقة': ['صيام', 'صوم', 'زكاة', 'صدقة', 'عشور', 'إحسان', 'فقراء'],
  'العلم والتعلم': ['علم', 'تعلم', 'معرفة', 'عقل', 'فهم', 'تفقه'],
  'الصبر والابتلاء': ['صبر', 'ابتلاء', 'بلاء', 'محنة', 'احتمال', 'تجربة'],
  // الصيغ المشتقة مكتوبة صراحةً: البحث الموضوعي لا يشهد بالجذر، فما لم يكن
  // اللفظ في الفهرس لا يُعرض شاهدًا («الرحمن» و«المرحوم» من جذر «رحمة»).
  'الرحمة والتسامح': ['رحمة', 'رحيم', 'تسامح', 'غفران', 'عفو', 'رأفة', 'الرحمن', 'المرحوم', 'مرحوم', 'راحم', 'مترحم', 'استرحام'],
  'الأنبياء والرسل': ['نبي', 'رسول', 'رسل', 'أنبياء', 'مرسل'],
  'الشكر والنعمة': ['شكر', 'نعمة', 'حمد', 'تسبيح', 'امتنان'],
  'الأمانة والصدق': ['أمانة', 'صدق', 'كذب', 'وفاء', 'غش', 'شهادة'],
  'الإخلاص والنية': ['إخلاص', 'نية', 'رياء', 'قلب', 'خلوص'],
  // مفردات القرآن والحديث: بدونها كان البحث الموضوعي يطابق حرفيًا في هذه الأقسام
  // لأن كتالوج الموقع (٣٠ موضوعًا) مبني على لغة الكتاب المقدس.
  'التوحيد والشرك': ['توحيد', 'وحدانية', 'أحد', 'الصمد', 'شرك', 'مشرك', 'أشرك', 'وثن', 'أصنام', 'ند'],
  'الهداية والضلال': ['هدى', 'هداية', 'يهدي', 'ضلال', 'ضل', 'يضل', 'غواية', 'رشد', 'صراط'],
  'الجنة والنار': ['جنة', 'جنات', 'نار', 'جهنم', 'سعير', 'لظى', 'حور', 'نعيم', 'عذاب'],
  'اليوم الآخر': ['قيامة', 'بعث', 'نشور', 'حساب', 'ميزان', 'شفاعة', 'برزخ', 'آخرة'],
  'القدر والقضاء': ['قدر', 'قضاء', 'مكتوب', 'لوح', 'مشيئة', 'أجل', 'رزق', 'تقدير'],
  'النفاق والكفر': ['نفاق', 'منافق', 'كفر', 'كافر', 'ردة', 'تكذيب', 'جحود'],
  'الجهاد والصبر': ['جهاد', 'قتال', 'صبر', 'صابر', 'ثبات', 'رباط', 'شهادة', 'نصر', 'فتح'],
  'الحج والصلاة': ['حج', 'عمرة', 'كعبة', 'قبلة', 'صلاة', 'ركوع', 'سجود', 'أذان', 'وضوء'],
  'الزكاة والصدقة': ['زكاة', 'صدقة', 'إنفاق', 'مال', 'فقراء', 'مسكين', 'عطاء'],
  'الأسرة في القرآن': ['زواج', 'نكاح', 'طلاق', 'عدة', 'مهر', 'زوج', 'زوجة', 'والدين', 'أولاد', 'ميراث'],
  'الأخلاق القرآنية': ['تقوى', 'إحسان', 'عدل', 'صدق', 'أمانة', 'عفو', 'حلم', 'شكر'],
  'الوحي والقرآن': ['وحي', 'قرآن', 'آية', 'آيات', 'سورة', 'كتاب', 'تنزيل', 'نزل', 'جبريل'],
  'الأنبياء في القرآن': ['نبي', 'رسول', 'موسى', 'عيسى', 'إبراهيم', 'نوح', 'يوسف', 'داود', 'محمد'],
  'الخلق والإنسان': ['خلق', 'خلقنا', 'إنسان', 'بشر', 'نفس', 'طين', 'سلالة', 'ذرية'],
  'العلم والعقل': ['علم', 'يعلم', 'عقل', 'يتفكرون', 'يتدبرون', 'ألباب', 'حكمة', 'بصيرة'],
  // مواضيع عقيدية ومقارنة أديان: أكثر ما يُسأل عنه في هذه المكتبة.
  'التثليث والثالوث': ['تثليث', 'الثالوث', 'ثالوث', 'أقانيم', 'ثلاثة أقانيم', 'الآب والابن والروح القدس',
    'trinity', 'triune', 'three persons'],
  'ألوهية المسيح': ['ألوهية المسيح', 'لاهوت المسيح', 'المسيح إله', 'ابن الله', 'تجسد', 'التجسد', 'كلمة صار جسدا',
    'deity of christ', 'incarnation', 'son of god'],
  'الصلب والفداء': ['صلب', 'الصليب', 'فداء', 'الفداء', 'كفارة', 'دم المسيح', 'موت المسيح', 'قيامته',
    'crucifixion', 'atonement', 'redemption'],
  'تحريف الكتاب المقدس': ['تحريف', 'محرف', 'النسخ', 'نسخ المخطوطات', 'اختلاف المخطوطات', 'الترجمات', 'الفانديك',
    'corruption of scripture', 'textual criticism', 'manuscripts'],
  'البشارة بالنبي محمد': ['بشارة', 'بشارات', 'البشارة بمحمد', 'الفارقليط', 'البارقليط', 'باراكليت', 'نبي مثل موسى',
    'prophecy of muhammad', 'paraclete'],
  'الروح القدس والأقانيم': ['الروح القدس', 'روح القدس', 'الأقنوم', 'أقنوم', 'الانبثاق', 'انبثاق',
    'holy spirit', 'proceed'],
  'الخطيئة الأصلية': ['الخطيئة الأصلية', 'خطيئة آدم', 'السقوط', 'الفداء بالدم', 'original sin', 'fall of man'],
  'الناموس والختان': ['الناموس', 'الختان', 'الشريعة الموسوية', 'وصايا موسى', 'circumcision', 'the law'],
  'نقد بولس والرسائل': ['بولس', 'شاول', 'رسائل بولس', 'رسالة رومية', 'رسالة غلاطية', 'paul', 'epistles'],
  'الوحي والإلهام': ['الوحي', 'الإلهام', 'ملهم', 'كتبة الوحي', 'inspiration', 'revelation'],
  'الأناجيل والتناقضات': ['الأناجيل', 'الإنجيل', 'تناقض', 'تناقضات', 'اختلاف الأناجيل', 'مرقس', 'متى', 'لوقا', 'يوحنا',
    'gospels', 'contradictions'],
};

/// TOPIC_ALIASES في الموقع.
const topicAliases = <String, String>{
  'الايمان': 'الإيمان والأعمال',
  'التوحيد': 'التوحيد والشرك',
  'الشرك': 'التوحيد والشرك',
  'الجنه': 'الجنة والنار',
  'النار': 'الجنة والنار',
  'القيامه': 'اليوم الآخر',
  'القدر': 'القدر والقضاء',
  'النفاق': 'النفاق والكفر',
  'الجهاد': 'الجهاد والصبر',
  'الحج': 'الحج والصلاة',
  'الزكاه': 'الزكاة والصدقة',
  'الصدقه': 'الزكاة والصدقة',
  'الاخلاق': 'الأخلاق القرآنية',
  'الوحي': 'الوحي والقرآن',
  'الانبياء': 'الأنبياء في القرآن',
  'الخلاص': 'التوبة والخلاص',
  'النبوة': 'الوحي والنبوة',
  'الخلق': 'الخلق والطبيعة',
  'العدل': 'المجتمع والعدالة',
  'السلام': 'الحرب والسلام',
  'الموت': 'الموت والآخرة',
  'التثليث': 'التثليث والثالوث',
  'الثالوث': 'التثليث والثالوث',
  'الأقانيم': 'الروح القدس والأقانيم',
  'الفداء': 'الصلب والفداء',
  'الصلب': 'الصلب والفداء',
  'الصليب': 'الصلب والفداء',
  'التحريف': 'تحريف الكتاب المقدس',
  'البشارات': 'البشارة بالنبي محمد',
  'الخطيئة': 'الخطيئة الأصلية',
  'بولس': 'نقد بولس والرسائل',
  'التناقضات': 'الأناجيل والتناقضات',
};

/// TOPIC_ALIAS_TERMS في الموقع.
const topicAliasTerms = <String, List<String>>{
  'الصلاة': ['صلاة', 'يصلي', 'صلوا', 'صلى', 'دعاء', 'يتضرع', 'سجود', 'عبادة'],
  'صلاة': ['صلاة', 'يصلي', 'صلوا', 'صلى', 'دعاء', 'يتضرع', 'سجود', 'عبادة'],
  'المحبة': ['محبة', 'حب', 'أحب', 'يحب', 'محبوب', 'محب', 'مودة', 'رحمة', 'ود'],
  'محبة': ['محبة', 'حب', 'أحب', 'يحب', 'محبوب', 'محب', 'مودة', 'رحمة', 'ود'],
  'الحب': ['محبة', 'حب', 'أحب', 'يحب', 'محبوب', 'محب', 'مودة', 'رحمة', 'ود'],
  'الرحمة': ['رحمة', 'رحيم', 'ارحم', 'يرحم', 'رأفة'],
  'المغفرة': ['غفر', 'مغفرة', 'يغفر', 'خطايا', 'صفح'],
  'التوبة': ['توبوا', 'توبة', 'تاب', 'رجع'],
  'الحكمة': ['حكمة', 'حكيم', 'فهم', 'عقل'],
};

Map<String, List<String>>? _topicIndexCache;

/// TOPIC_SEARCH_INDEX في الموقع.
Map<String, List<String>> _topicSearchIndex() {
  final c = _topicIndexCache;
  if (c != null) return c;
  final index = <String, List<String>>{};
  for (final e in topicCatalog.entries) {
    index[topicNormalize(e.key)] = e.value;
    for (final term in e.value) {
      final k = topicNormalize(term);
      if (k.isNotEmpty && !index.containsKey(k)) index[k] = e.value;
    }
  }
  for (final e in topicAliases.entries) {
    final found = topicCatalog[e.value];
    if (found != null) index[topicNormalize(e.key)] = found;
  }
  for (final e in topicAliasTerms.entries) {
    index[topicNormalize(e.key)] = e.value;
  }
  return _topicIndexCache = index;
}

List<String> _stripPrefixes(String t) {
  final o = [t];
  for (final p in ['وبال', 'بال', 'وال', 'فال', 'كال', 'لل', 'ال', 'و']) {
    if (t.startsWith(p) && t.length - p.length >= 3) {
      o.add(t.substring(p.length));
      break;
    }
  }
  return o;
}

bool _topicNameHit(String name, List<String> termToks, List<String> variants) {
  final nameToks = topicNormalize(name).split(RegExp(r'\s+')).expand(_stripPrefixes).toList();
  return variants.any((v) =>
      v.length >= 3 &&
      (nameToks.contains(v) ||
          termToks.any((t) => t == v || (t.length >= 3 && v.length >= 3 && (t.startsWith(v) || v.startsWith(t))))));
}

/// topicTermsFor في الموقع.
TopicTerms topicTermsFor(String raw) {
  String nz(String? x) => topicNormalize(x ?? '').toLowerCase();
  final tokens = nz(raw).split(RegExp('[\\s،,؛;:.؟?!]+')).where((t) => t.length >= 2).toList();
  final variants = <String>{for (final t in tokens) ..._stripPrefixes(t)}.toList();
  final topics = <String>[], raws = <String>[];
  for (final e in topicCatalog.entries) {
    // الألفاظ المركبة («قال الرب») تُطابق كعبارة، ولا يُستعمل أحد طرفيها وحده
    // كلفظ موضوع، وإلا صار «قال» وحده شاهدًا على «الوحي والنبوة».
    final termToks = e.value.where((t) => !t.contains(' ')).map(nz).expand(_stripPrefixes).toList();
    if (_topicNameHit(e.key, termToks, variants)) {
      topics.add(e.key);
      raws.addAll(e.value);
    }
  }
  final index = _topicSearchIndex();
  for (final v in variants) {
    for (final k in [v, 'ال$v']) {
      final a = index[k];
      if (a != null) raws.addAll(a);
    }
  }
  final terms = <String>{...raws.map(nz), ...variants}.where((t) => t.length > 1).toList();
  return TopicTerms(terms, <String>{...raws}.toList(), topics, variants);
}

class _Matcher {
  final String q;
  final TopicTerms? tt;
  _Matcher(String query, bool topical)
      : q = searchNormalize(query),
        tt = topical ? topicTermsFor(query) : null;

  /// جذور ألفاظ الموضوع، تُحسب مرة واحدة لكل بحث.
  late final List<String> _termRoots = [
    for (final x in (tt?.terms ?? const <String>[])) if (arSkeleton(x).length >= 3) arSkeleton(x),
  ];

  /// هياكل كلمات النص. نحدّ الكلمات المفحوصة حتى لا يثقل النص الطويل البحث.
  static Set<String> _skeletonsOf(String normalizedText) {
    final out = <String>{};
    var n = 0;
    for (final w in normalizedText.split(RegExp(r'[^\u0600-\u06FF]+'))) {
      if (w.length < 3) continue;
      final k = arSkeleton(w);
      if (k.isNotEmpty) out.add(k);
      if (++n >= 400) break;
    }
    return out;
  }

  /// مطابقة searchAll:
  /// - بحث موضوعي: لفظ من ألفاظ الموضوع حرفيًا. الجذر لا يشهد للموضوع، فما لم
  ///   يكن لفظًا في الفهرس لا يُعرض شاهدًا (يمنع مثل «نبات» شاهدًا على «بيت»).
  /// - بحث نصي: كلمة الطلب حرفيًا أو صيغة من جذرها، فيتوسّع البحث بالجذر.
  bool hit(String text) {
    final nt = searchNormalize(text);
    final t = tt;
    if (nt.contains(q)) return true;
    if (t != null) return t.terms.any((x) => x.length > 1 && nt.contains(x));
    final k = arSkeleton(q);
    if (k.length < 3) return false;
    final sk = _skeletonsOf(nt);
    if (sk.isEmpty) return false;
    for (final s in sk) {
      if (s == k || s.contains(k) || k.contains(s)) return true;
    }
    return false;
  }

  /// هل النتيجة من الجذر وحده؟ لا لفظ من الموضوع ولا نص الطلب فيها حرفيًا.
  bool isRootOnly(String text) {
    final nt = searchNormalize(text);
    if (nt.contains(q)) return false;
    if (tt != null) return false; // البحث الموضوعي لا يقبل إلا لفظًا من الفهرس
    final k = arSkeleton(q);
    if (k.length < 3) return false;
    final sk = _skeletonsOf(nt);
    if (sk.isEmpty) return false;
    for (final s in sk) {
      if (s == k || s.contains(k) || k.contains(s)) return true;
    }
    return false;
  }

  /// صلة النتيجة بالموضوع: ألفاظ الموضوع في سطر الموضع أعلى وزنًا من ألفاظه
  /// في النص، والمطابقة الحرفية أعلى من مطابقة الجذر، وكل لفظ مختلف يزيد.
  int rank(String text, String where) {
    final nw = topicNormalize(where).toLowerCase();
    final nt = searchNormalize(text);
    final t = tt;
    var s = 0;
    if (q.length > 1 && nt.contains(q)) s += 2;
    if (q.length > 2 && nw.contains(q)) s += 4;
    if (t == null) {
      // بحث نصي: الصيغة من الجذر تُحتسب بدرجة أدنى من الكلمة نفسها.
      if (s == 0 && isRootOnly(text)) s = 1;
      return s;
    }
    final roots = _termRoots;
    final sk = roots.isEmpty ? const <String>{} : _skeletonsOf(nt);
    final distinct = <String>{};
    for (final x in t.terms) {
      if (x.length < 2) continue;
      if (nw.contains(x)) {
        s += 4;
        distinct.add(x);
        continue;
      }
      if (nt.contains(x)) {
        distinct.add(x);
        continue;
      }
      final k = arSkeleton(x);
      if (k.length < 3) continue;
      for (final w in sk) {
        if (w == k || w.contains(k) || k.contains(w)) {
          distinct.add(x);
          break;
        }
      }
    }
    s += math.min(distinct.length, 6);
    return s;
  }

  /// مطابقة executeUnifiedSearch للترجمات: تغطية موزونة لألفاظ المفهوم. يعيد 0 عند عدم التطابق.
  int score(String text) {
    final nt = searchNormalize(text);
    final t = tt;
    if (t == null) {
      if (nt.contains(q)) return 3;
      return isRootOnly(text) ? 1 : 0;
    }
    final terms = t.terms.where((x) => x.length > 1).toList();
    final hits = terms.where((x) => nt.contains(x)).length;
    final required = terms.length <= 3 ? 1 : math.max(2, (terms.length * 0.12).ceil());
    final literal = nt.contains(q);
    // مطابقة الجذر: توسّع الاستدعاء ولا تسبق المطابقة الحرفية في الترتيب.
    var rootOnly = 0;
    if (!literal && hits < terms.length && _termRoots.isNotEmpty) {
      final sk = _skeletonsOf(nt);
      for (final x in terms) {
        if (nt.contains(x)) continue;
        final k = arSkeleton(x);
        if (k.length < 3) continue;
        for (final w in sk) {
          if (w == k || w.contains(k) || k.contains(w)) {
            rootOnly++;
            break;
          }
        }
      }
    }
    final enough = literal || hits >= required || hits + rootOnly >= required;
    if (!enough) return 0;
    // التغطية مضاعف لا جمع: صفحة تغطي كل كلمات الموضوع تسبق صفحة تغطي واحدة
    // ولو تكررت. الجذر نصف تغطية، والحرفي يظل الأثقل.
    var coverage = terms.isEmpty ? 1.0 : (hits + rootOnly * 0.5) / terms.length;
    if (coverage > 1) coverage = 1;
    final base = hits * 10 + (literal ? 30 : 0) + (rootOnly > 0 ? 4 : 0);
    return (base * (0.35 + 0.65 * coverage)).round();
  }
}

class SearchEngine {
  SearchEngine._();

  static const scopeNote =
      'النطاق: البيانات المحفوظة والنصوص المحمّلة فقط. لا يعني صفر نتائج أن النص غير موجود في مصدر لم يُنزّل. تُعرض أول100 نتيجة في كل قسم مع العدد الكامل.';

  static const _selKey = 'asfar_search_trans';

  /// الترجمات المختارة للبحث؛ null تعني كل المحمّل (الوضع الافتراضي).
  static Future<Set<String>?> selectedTranslationIds() async {
    final p = await SharedPreferences.getInstance();
    final l = p.getStringList(_selKey);
    return l == null ? null : l.toSet();
  }

  static Future<void> setSelectedTranslationIds(Set<String>? ids) async {
    final p = await SharedPreferences.getInstance();
    if (ids == null) {
      await p.remove(_selKey);
    } else {
      await p.setStringList(_selKey, ids.toList());
    }
  }

  static Future<Set<String>> _effectiveIds() async {
    final dl = await TranslationStore.downloadedIds();
    final sel = await selectedTranslationIds();
    if (sel == null) return dl;
    return dl.where(sel.contains).toSet();
  }

  static Future<int> searchedTranslationCount() async => (await _effectiveIds()).length;

  static const _corpusKey = 'quran-search-corpus:v1';

  static String versionLabel(String id) {
    for (final v in bibleVersions) {
      if (v.api == id) return v.shortName;
    }
    return id;
  }

  static const _arVer = {
    'KJV': 'الملك جيمس', 'NKJV': 'الملك جيمس الجديدة', 'NIV': 'النسخة الدولية الجديدة', 'ESV': 'النسخة القياسية الإنجليزية',
    'NASB': 'الأمريكية القياسية الجديدة', 'NLT': 'الترجمة الحية الجديدة', 'RSV': 'القياسية المنقحة', 'BSB': 'بيريان القياسية',
    'ASV': 'الأمريكية القياسية', 'WEB': 'الإنجليزية العالمية', 'YLT': 'ترجمة يونغ الحرفية', 'DRA': 'دواي ريمس', 'SVD': 'فاندايك',
    'WLC': 'العبرية (WLC)', 'TCG': 'اليونانية (TCG)', 'LSB': 'الإنجليزية القياسية اللاهوتية', 'NET': 'الإنجليزية الجديدة',
  };

  /// اسم الترجمة بالعربي (من الدليل المحلي، وإلا الاسم المسجّل).
  static String arVersionName(String id, String fallback) {
    final k = id.replaceFirst('HELLOAO_', '').toUpperCase();
    final a = _arVer[k];
    return a == null ? fallback : 'ترجمة $a';
  }

  /// اسم السفر بالعربي من رقمه 1..66.
  static String arBook(int b) {
    final names = ParallelsData.instance.bookNames;
    return b >= 1 && b <= names.length ? names[b - 1] : '$b';
  }

  static Future<String> _versionName(String id) async {
    for (final v in bibleVersions) {
      if (v.api == id || 'HELLOAO_${v.api}' == id) return arVersionName(id, v.name);
    }
    final rec = await TranslationStore.record(id);
    return arVersionName(id, (rec?['name'] ?? id).toString());
  }

  static void _add(SearchOutcome out, Set<String> seen, _Matcher m, String group, String text, String where, SearchTarget? target,
      {int limit = 100}) {
    final sc = m.rank(text, where);
    if (sc <= 0) return;
    final key = jsonEncode([group, where, text]);
    if (seen.contains(key)) return;
    seen.add(key);
    out.counts[group] = (out.counts[group] ?? 0) + 1;
    final list = out.groups.putIfAbsent(group, () {
      out.order.add(group);
      return [];
    });
    final root = m.isRootOnly(text);
    final w = root ? '$where · مطابقة جذر' : where;
    if (list.length < limit) {
      list.add(SearchHit(group, w, text, score: sc, target: target, byRoot: root));
      return;
    }
    // القائمة ممتلئة: تحلّ النتيجة الأعلى صلة محل الأضعف من نوعها، فيبقى أفضل ١٠٠
    // لا أول ١٠٠، ولا يزاحم الجذريُّ الشاهدَ المباشر. ويُحجز للجذري سُدس المواضع
    // حتى يظهر توسيع البحث حين تكثر الشواهد المباشرة.
    final rootCap = math.max(1, (limit / 6).floor());
    if (root && list.where((h) => h.byRoot).length >= rootCap) return;
    var low = -1;
    for (var i = 0; i < list.length; i++) {
      if (list[i].byRoot != root) continue;
      if (low < 0 || list[i].score < list[low].score) low = i;
    }
    if (low >= 0 && sc > list[low].score) {
      list[low] = SearchHit(group, w, text, score: sc, target: target, byRoot: root);
    }
  }

  /// ترتيب نتائج كل قسم بالصلة (الأعلى أولًا)، والثابت يبقى على ترتيبه.
  static void _rankGroups(SearchOutcome out) {
    for (final g in out.groups.keys) {
      final l = out.groups[g]!;
      final idx = <SearchHit, int>{};
      for (var i = 0; i < l.length; i++) {
        idx[l[i]] = i;
      }
      l.sort((a, b) {
        if (a.byRoot != b.byRoot) return a.byRoot ? 1 : -1; // الشاهد المباشر دائمًا أولًا
        final d = b.score.compareTo(a.score);
        return d != 0 ? d : idx[a]!.compareTo(idx[b]!);
      });
    }
  }

  /// المتن القرآني الكامل: يُجلب مرة ويُحفظ بنفس معرف الموقع.
  static Future<List<dynamic>> _quranCorpus() async {
    final p = await SharedPreferences.getInstance();
    var raw = p.getString(_corpusKey);
    if (raw == null) {
      final r = await http
          .get(Uri.parse('https://api.alquran.cloud/v1/quran/quran-uthmani'))
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final data = jsonDecode(utf8.decode(r.bodyBytes));
      final dd = data is Map ? data['data'] : null;
      final surahs = dd is Map ? dd['surahs'] : null;
      if (surahs is! List || surahs.length != 114) throw Exception('المتن القرآني غير مكتمل');
      raw = jsonEncode({'id': _corpusKey, 'type': 'quran-search-corpus', 'surahs': surahs});
      await p.setString(_corpusKey, raw);
    }
    final j = jsonDecode(raw);
    return (j is Map && j['surahs'] is List) ? j['surahs'] as List : const [];
  }

  static Future<void> _searchQuranFull(SearchOutcome out, Set<String> seen, _Matcher m) async {
    try {
      final surahs = await _quranCorpus();
      for (final s in surahs) {
        if (s is! Map) continue;
        final snum = asInt(s['number']);
        for (final a in (s['ayahs'] as List? ?? const [])) {
          if (a is! Map) continue;
          final n = asInt(a['numberInSurah']);
          _add(out, seen, m, 'القرآن الكريم', '${a['text'] ?? ''}', '${s['name'] ?? ''} $n', SearchTarget.quran(snum, n));
        }
      }
    } catch (e) {
      final msg = e is Exception ? e.toString().replaceFirst('Exception: ', '') : '$e';
      out.quranWarning = 'تعذر إكمال البحث في القرآن: $msg';
      // مثل الموقع: عند الفشل يُبحث في السور المخزنة مؤقتًا فقط.
      final p = await SharedPreferences.getInstance();
      for (final k in p.getKeys()) {
        if (!k.startsWith('asfar_quran_hafs_')) continue;
        final sid = int.tryParse(k.substring('asfar_quran_hafs_'.length)) ?? 0;
        try {
          final j = jsonDecode(p.getString(k) ?? '');
          final jd = j is Map ? j['data'] : null;
          final ayahs = jd is Map ? jd['ayahs'] : null;
          if (ayahs is! List) continue;
          var n = 0;
          for (final a in ayahs) {
            n++;
            if (a is! Map) continue;
            _add(out, seen, m, 'القرآن الكريم', '${a['text'] ?? ''}', 'سورة $sid $n', SearchTarget.quran(sid, n));
          }
        } catch (e) { quietCatch(e); }
      }
    }
  }

  static Future<void> _searchDownloadedBibles(SearchOutcome out, Set<String> seen, _Matcher m) async {
    for (final id in await _effectiveIds()) {
      final rec = await TranslationStore.record(id);
      final chapters = rec?['chapters'];
      if (chapters is! Map) continue;
      final name = arVersionName(id, (rec?['name'] ?? id).toString());
      chapters.forEach((book, chs) {
        if (chs is! Map) return;
        chs.forEach((ch, verses) {
          if (verses is! Map) return;
          verses.forEach((v, text) {
            _add(out, seen, m, 'الكتاب المقدس', '$text', '$name · ${arBook(int.tryParse('$book') ?? 0)} ${arNum(int.tryParse('$ch') ?? 0)}:${arNum(int.tryParse('$v') ?? 0)}',
                SearchTarget.bible(id, int.tryParse('$book') ?? 0, int.tryParse('$ch') ?? 0, int.tryParse('$v') ?? 0));
          });
        });
      });
    }
  }

  /// فصول الترجمات المقروءة هذا التشغيل/سابقًا — bibleCache في الموقع، وتخزنها BibleRepo
  /// في مفاتيح asfar_bible_<api>_<book>_<ch>.
  static Future<void> _searchCachedBibles(SearchOutcome out, Set<String> seen, _Matcher m) async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys()) {
      if (!k.startsWith('asfar_bible_') || k.startsWith('asfar_bible_books_')) continue;
      final rest = k.substring('asfar_bible_'.length);
      final parts = rest.split('_');
      if (parts.length < 3) continue;
      final ch = parts.removeLast();
      final book = parts.removeLast();
      final id = parts.join('_');
      Map<int, String> verses;
      try {
        verses = _parseChapterPayload(p.getString(k) ?? '');
      } catch (_) {
        continue;
      }
      final name = await _versionName(id);
      for (final e in verses.entries) {
        _add(out, seen, m, 'الكتاب المقدس', e.value, '$name · ${arBook(osisIndex(book))} ${arNum(int.tryParse(ch) ?? 0)}:${arNum(e.key)}',
            SearchTarget.bible(id, osisIndex(book), int.tryParse(ch) ?? 0, e.key));
      }
    }
  }

  /// نفس parseChapterPayload في الموقع/BibleRepo لمحتوى فصل مخزن.
  static Map<int, String> _parseChapterPayload(String raw) {
    final content = (jsonDecode(raw)['chapter']?['content'] as List?) ?? [];
    final out = <int, String>{};
    for (final row in content) {
      if (row is! Map || row['type'] != 'verse') continue;
      final n = asInt(row['number']);
      if (n <= 0) continue;
      var t = '';
      final c = row['content'];
      if (c is List) {
        t = c.map((x) => x is String ? x : (x is Map ? (x['text'] ?? '') : '')).join('');
      } else if (row['text'] is String) {
        t = row['text'];
      }
      t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty) out[n] = t;
    }
    return out;
  }

  /// بحث أونلاين (بند «البحث يكون أونلاين»): الترجمات المختارة صراحة في إعدادات البحث وغير المنزّلة
  /// تُجلب من مصدرها مرة واحدة لكل جلسة — complete.simple.json من HelloAO، مسح فصول bolls.life، أو ملف Beblia كاملًا.
  /// بلا تحديد صريح يبقى البحث محليًا (السلوك السابق)، وبحد أقصى 6 ترجمات أونلاين في البحث الواحد.
  static final _onlineCorpus = <String, Map<int, Map<int, Map<int, String>>>>{};

  static Future<Map<int, Map<int, Map<int, String>>>?> _onlineCorpusFor(BibleVersion v) async {
    final hit = _onlineCorpus[v.api];
    if (hit != null) return hit;
    try {
      if (v.beblia != null) {
        final out = BebliaRepo.parseAll(await BebliaRepo().raw(v.beblia!));
        return out.isEmpty ? null : (_onlineCorpus[v.api] = out);
      }
      if (v.bolls) {
        final repo = BollsRepo();
        final out = {for (var b = 1; b <= dlBookChapters.length; b++) b: <int, Map<int, String>>{}};
        var next = 0, any = false;
        Future<void> worker() async {
          while (next < dlBookChapters.length) {
            final b = ++next;
            for (var ch = 1; ch <= dlBookChapters[b - 1]; ch++) {
              try {
                final m = await repo.chapter(v.api, b, ch);
                if (m.isNotEmpty) { out[b]![ch] = m; any = true; }
              } catch (e) { quietCatch(e); }
            }
          }
        }
        await Future.wait([for (var i = 0; i < 6; i++) worker()]);
        return any ? (_onlineCorpus[v.api] = out) : null;
      }
      final r = await http
          .get(Uri.parse('${BibleRepo.base}/${v.api}/complete.simple.json'))
          .timeout(const Duration(seconds: 90));
      if (r.statusCode != 200) return null;
      final out = parseCompleteSimple(jsonDecode(utf8.decode(r.bodyBytes)));
      return out.isEmpty ? null : (_onlineCorpus[v.api] = out);
    } catch (_) {
      return null;
    }
  }

  /// Parses HelloAO complete.simple.json into {book(1-based): {chapter: {verse: text}}}.
  static Map<int, Map<int, Map<int, String>>> parseCompleteSimple(dynamic j) {
    final out = <int, Map<int, Map<int, String>>>{};
    for (final b in (j is Map ? j['books'] : null) as List? ?? const []) {
      if (b is! Map) continue;
      final bi = osisIndex('${b['id']}');
      if (bi <= 0) continue;
      final chs = <int, Map<int, String>>{};
      for (final c in (b['chapters'] as List?) ?? const []) {
        if (c is! Map || c['chapter'] is! Map) continue;
        final chn = asInt(c['chapter']['number']);
        final verses = <int, String>{};
        for (final row in (c['chapter']['content'] as List?) ?? const []) {
          if (row is! Map || row['type'] != 'verse') continue;
          final n = asInt(row['number']);
          final t = '${row['text'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (n > 0 && t.isNotEmpty) verses[n] = t;
        }
        if (chn > 0 && verses.isNotEmpty) chs[chn] = verses;
      }
      if (chs.isNotEmpty) out[bi] = chs;
    }
    return out;
  }

  static Future<void> _searchOnlineBibles(SearchOutcome out, Set<String> seen, _Matcher m) async {
    final sel = await selectedTranslationIds();
    if (sel == null) return;
    final dl = await _effectiveIds();
    var fetched = 0;
    for (final v in bibleVersions) {
      if (fetched >= 6) break;
      final ids = [v.api, 'HELLOAO_${v.api}'];
      if (!ids.any(sel.contains) || ids.any(dl.contains)) continue;
      final corpus = await _onlineCorpusFor(v);
      if (corpus == null) continue;
      fetched++;
      corpus.forEach((b, chs) {
        chs.forEach((ch, verses) {
          verses.forEach((n, text) {
            _add(out, seen, m, 'الكتاب المقدس', text, '${arVersionName(v.api, v.name)} · ${arBook(b)} ${arNum(ch)}:${arNum(n)}', SearchTarget.bible(v.api, b, ch, n));
          });
        });
      });
    }
  }

  /// ترجمات الفهرس الحي (HelloAO) المحددة في إعدادات البحث وغير المنزّلة: تُجلب كاملة أول مرة
  /// وتبقى في ذاكرة الجلسة؛ لا تزيد حجم التطبيق ولا تُحفظ على القرص.
  static Future<void> _searchCatalogOnline(SearchOutcome out, Set<String> seen, _Matcher m) async {
    final sel = await selectedTranslationIds();
    if (sel == null) return;
    final dl = await _effectiveIds();
    final pinned = {for (final v in bibleVersions) ...[v.api, 'HELLOAO_${v.api}']};
    var fetched = 0;
    for (final id in sel) {
      if (fetched >= 6) break;
      if (!id.startsWith('HELLOAO_') || pinned.contains(id) || dl.contains(id)) continue;
      var corpus = _onlineCorpus[id];
      if (corpus == null) {
        try {
          final r = await http.get(Uri.parse('${BibleRepo.base}/${id.substring(8)}/complete.simple.json')).timeout(const Duration(seconds: 90));
          if (r.statusCode != 200) continue;
          final c = parseCompleteSimple(jsonDecode(utf8.decode(r.bodyBytes)));
          if (c.isEmpty) continue;
          corpus = _onlineCorpus[id] = c;
        } catch (_) {
          continue;
        }
      }
      fetched++;
      var name = id;
      try {
        for (final d in await DlCatalogService.all()) {
          if (d.id == id) name = d.name;
        }
      } catch (e) { quietCatch(e); }
      final nm = arVersionName(id, name);
      corpus.forEach((b, chs) {
        chs.forEach((ch, verses) {
          verses.forEach((n, text) {
            _add(out, seen, m, 'الكتاب المقدس', text, '$nm · ${arBook(b)} ${arNum(ch)}:${arNum(n)}', SearchTarget.bible(id, b, ch, n));
          });
        });
      });
    }
  }

  static Future<void> _searchHadith(SearchOutcome out, Set<String> seen, _Matcher m) async {
    for (var i = 0; i < hadithBooks.length; i++) {
      final b = hadithBooks[i];
      try {
        if (!await HadithStore.has(b)) continue;
        final all = await HadithStore.load(b);
        for (final h in all.h) {
          _add(out, seen, m, 'السنة النبوية', h.text, '${b.name} ${h.n}', SearchTarget.hadith(i, h.n));
        }
      } catch (_) {
        // كتاب تالف أو غير مقروء لا يُسقط باقي الأقسام.
      }
    }
  }

  /// التفاسير المخزنة للقرآن (سور محفوظة في التفضيلات).
  static Future<void> _searchQuranTafsir(SearchOutcome out, Set<String> seen, _Matcher m) async {
    final p = await SharedPreferences.getInstance();
    final names = {for (final b in qTafsirBooks) b.$1: b.$2};
    for (final k in p.getKeys().toList()..sort()) {
      if (!k.startsWith('asfar_qtafsir_')) continue;
      final rest = k.substring('asfar_qtafsir_'.length);
      final cut = rest.lastIndexOf('_');
      if (cut < 0) continue;
      final slug = rest.substring(0, cut);
      final surah = int.tryParse(rest.substring(cut + 1)) ?? 0;
      final raw = p.getString(k);
      if (raw == null || surah == 0) continue;
      try {
        for (final r in jsonDecode(raw) as List) {
          _add(out, seen, m, 'تفاسير القرآن الكريم', '${r[1] ?? ''}', '${names[slug] ?? slug} · سورة $surah : ${r[0]}', null);
        }
      } catch (e) { quietCatch(e); }
    }
  }

  /// التقليد الكنسي: الطبعات المحفوظة على الجهاز.
  static Future<void> _searchChurch(SearchOutcome out, Set<String> seen, _Matcher m) async {
    try {
      final saved = await ChurchStore.saved();
      if (saved.isEmpty) return;
      final cat = await ChCatalog.load();
      for (final e in cat.items) {
        if (!saved.contains(e.id)) continue;
        try {
          for (final part in await ChurchStore.read(e)) {
            for (final para in part.paras) {
              if (para.type == 'footnote') continue;
              _add(out, seen, m, 'التقليد الكنسي', para.text, '${e.title} · ${part.title}', null);
            }
          }
        } catch (e) { quietCatch(e); }
      }
    } catch (e) { quietCatch(e); }
  }

  /// التقليد اليهودي: الأعمال المنزَّلة من سفاريا.
  static Future<void> _searchJewish(SearchOutcome out, Set<String> seen, _Matcher m) async {
    try {
      final dir = await getApplicationSupportDirectory();
      for (final s in await JewishRepo.saved()) {
        try {
          final raw = await File('${dir.path}/downloads/${s.file}').readAsString();
          final j = await compute(jsonDecode, raw);
          for (final seg in flattenSection(j)) {
            _add(out, seen, m, 'التقليد اليهودي', seg.text, '${s.title} ${seg.n}'.trim(), null);
          }
        } catch (e) { quietCatch(e); }
      }
    } catch (e) { quietCatch(e); }
  }

  /// تفاسير الكتاب المقدس المنزَّلة (ملفات الأسفار ذات الفصول).
  static Future<void> _searchBibleTafsir(SearchOutcome out, Set<String> seen, _Matcher m) async {
    try {
      final base = Directory('${(await getApplicationSupportDirectory()).path}/downloads');
      if (!await base.exists()) return;
      await for (final d in base.list()) {
        final name = d.uri.pathSegments.where((x) => x.isNotEmpty).last;
        if (d is! Directory || !name.startsWith('btafsir_')) continue;
        final id = name.substring('btafsir_'.length);
        await for (final f in d.list()) {
          if (!f.path.endsWith('.json')) continue;
          try {
            final j = jsonDecode(await File(f.path).readAsString());
            if (j is! Map) continue;
            final book = f.uri.pathSegments.last.replaceAll('.json', '');
            for (final ch in j.entries) {
              final c = BChapter.fromJson(Map<String, dynamic>.from(ch.value as Map));
              if (c.intro.isNotEmpty) _add(out, seen, m, 'تفاسير الكتاب المقدس', c.intro, '$id · $book ${ch.key}', null);
              for (final v in c.verses.entries) {
                _add(out, seen, m, 'تفاسير الكتاب المقدس', v.value, '$id · $book ${ch.key}:${v.key}', null);
              }
            }
          } catch (e) { quietCatch(e); }
        }
      }
    } catch (e) { quietCatch(e); }
  }

  static Future<void> _searchNotes(SearchOutcome out, Set<String> seen, _Matcher m) async {
    final p = await SharedPreferences.getInstance();
    try {
      final raw = p.getString('asfar_verse_notes_v1');
      if (raw != null) {
        final j = jsonDecode(raw);
        if (j is Map) {
          j.forEach((k, v) {
            if (v is String && v.isNotEmpty) _add(out, seen, m, 'الملاحظات', v, '$k', SearchTarget.note('$k'));
          });
        }
      }
    } catch (e) { quietCatch(e); }
    try {
      final raw = p.getString('asfar_lexical_notes_v1');
      if (raw != null) {
        final j = jsonDecode(raw);
        if (j is List) {
          for (final n in j) {
            if (n is! Map) continue;
            final text = '${n['text'] ?? ''}';
            if (text.isEmpty) continue;
            _add(out, seen, m, 'الملاحظات', text, '${n['label'] ?? ''}', SearchTarget.note('${n['id'] ?? n['label'] ?? ''}'));
          }
        }
      }
    } catch (e) { quietCatch(e); }
  }

  /// نصوص الاقتباسات: النص المستخرج لكل صورة في «اقتباساتي»، من سجل الصورة نفسه.
  static Future<void> _searchQuotes(SearchOutcome out, Set<String> seen, _Matcher m) async {
    try {
      final q = await LibraryStore.readQuotes();
      final folders = <String, String>{
        for (final f in (q['folders'] as List)) if (f is Map) '${f['id'] ?? ''}': '${f['name'] ?? ''}',
      };
      // النص في ملف جانبي لا في السجل (٢٫٢٦ مليون حرف) — يُقرأ عند أول بحث فقط.
      final texts = await LibraryTexts.quoteTexts();
      for (final img in (q['images'] as List)) {
        if (img is! Map) continue;
        final text = (texts['${img['id'] ?? ''}']?.text ?? '').trim();
        if (text.isEmpty) continue;
        // البحث لصفحات الاقتباس فقط: الغلاف والمخطوط والفارغ والصورة الفوتوغرافية
        // تبقى ظاهرة في شاشة اقتباساتي، لكن نصّها لا يدخل البحث.
        if (LibraryTexts.quoteKindOf(img['kind']) != 'page') continue;
        final name = '${img['name'] ?? ''}'.trim();
        final folder = folders['${img['folder'] ?? ''}'] ?? '';
        final where = [if (name.isNotEmpty) name, if (folder.isNotEmpty) folder].join(' · ');
        _add(out, seen, m, 'اقتباساتي', text, where.isEmpty ? 'اقتباس' : where, SearchTarget.quote('${img['id'] ?? ''}'));
      }
    } catch (e) {
      quietCatch(e);
    }
  }

  /// تفريغات الفيديوهات: نص كل فيديو من المفتاح المحلي، مع زمن أول مقطع فيه الكلمة.
  static Future<void> _searchVideos(SearchOutcome out, Set<String> seen, _Matcher m) async {
    try {
      final texts = await LibraryTexts.videoTexts();
      for (final vt in texts.values) {
        final body = vt.plain;
        if (body.isEmpty) continue;
        final title = vt.title.trim().isNotEmpty ? vt.title.trim() : 'فيديو ${vt.videoId}';
        // الزمن يُحسب على النص المطبَّع، فلا يفوته اختلاف الهمزة أو التشكيل.
        final nq = searchNormalize(m.q);
        double? at;
        for (final seg in vt.segments) {
          if (nq.length >= 2 && searchNormalize(seg.text).contains(nq)) {
            at = seg.t0;
            break;
          }
        }
        final stamp = at == null ? '' : ' · عند ${_clock(at)}';
        _add(out, seen, m, 'فيديوهاتي', body, '$title$stamp', SearchTarget.video(vt.videoId, (at ?? 0).round()));
      }
    } catch (e) {
      quietCatch(e);
    }
  }

  /// زمن بصيغة د:ثا أو س:د:ثا.
  static String _clock(double seconds) {
    final s = seconds.round();
    final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '$m:${two(sec)}';
  }

  /// الوضع الموضوعي: شواهد المفاهيم المطابقة من فهرس refs/parallels.
  static void _searchConcepts(SearchOutcome out, Set<String> seen, _Matcher m) {
    final tt = m.tt;
    if (tt == null) return;
    final d = ParallelsData.instance;
    final always = _Always();
    for (final e in d.concepts.entries) {
      if (!tt.topics.contains(e.key)) {
        final termToks = <String>[];
        if (!_topicNameHit(e.key, termToks, tt.tokens)) continue;
      }
      for (final r in e.value) {
        _add(out, seen, always, 'المفاهيم', refLabel(r), e.key, SearchTarget.concept(r));
      }
    }
  }

  /// البحث بالمعنى (بند «البحث بالمعنى»): الكلمة العربية تُبحث في فاندايك الموسومة Strong (أونلاين، شظايا SVD)،
  /// فتجمع أرقام Strong المقابلة لها والمواضع، ثم تُعرض نفس المواضع بالعبرية (WLC) أو اليونانية (TCG).
  /// الحد الأقصى 40 موضعًا مرتبة بترتيب الأسفار. النتائج تُخزن للجلسة.
  static final _meaningCache = <String, SearchOutcome>{};

  static String meaningNorm(String v) {
    var t = v.replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '');
    t = t.replaceAll(RegExp(r'[\u0623\u0625\u0622\u0627]'), '\u0627').replaceAll('\u0649', '\u064A');
    return t.trim();
  }

  static Future<SearchOutcome> searchMeaning(String query) async {
    final q = meaningNorm(query);
    final cached = _meaningCache[q];
    if (cached != null) return cached;
    final out = SearchOutcome();
    if (q.length < 2) return out;
    // 1) مسح شظايا SVD: الكلمة -> مواضع + أرقام Strong.
    final found = <String, Set<String>>{}; // ref (Gen.1.1) -> strong ids
    final arabic = <String, String>{}; // ref -> نص العدد العربي
    var next = 0;
    Future<void> worker() async {
      while (next < bookCodes.length) {
        final code = bookCodes[next++];
        final body = await LingOnline.fetchShardRaw('svd', code);
        if (body == null) continue;
        final part = await Isolate.run(() => scanSvdMeaning(body, q));
        for (final e in part.entries) {
          found.putIfAbsent(e.key, () => {}).addAll(e.value.$2);
          arabic[e.key] = e.value.$1;
        }
      }
    }
    await Future.wait([for (var i = 0; i < 4; i++) worker()]);
    if (found.isEmpty) return _meaningCache[q] = out;
    final refs = found.keys.toList()
      ..sort((a, b) {
        final pa = a.split('.'), pb = b.split('.');
        final ca = bookCodes.indexOf(pa[0]), cb = bookCodes.indexOf(pb[0]);
        if (ca != cb) return ca.compareTo(cb);
        final x = (int.tryParse(pa[1]) ?? 0).compareTo((int.tryParse(pb[1]) ?? 0));
        return x != 0 ? x : (int.tryParse(pa[2]) ?? 0).compareTo((int.tryParse(pb[2]) ?? 0));
      });
    refs.removeRange(refs.length > 40 ? 40 : refs.length, refs.length);
    // 2) النص الأصلي لكل موضع: WLC للعهد القديم، TCG للجديد.
    final wlc = bibleVersions.firstWhere((v) => v.api == 'hbo_wlc', orElse: () => bibleVersions.first);
    final tcg = bibleVersions.firstWhere((v) => v.api == 'grc_tcg', orElse: () => bibleVersions.first);
    final repo = BibleRepo();
    final seen = <String>{};
    final always = _Always();
    for (final ref in refs) {
      final m = RegExp(r'^([0-9A-Za-z]{3})\.(\d+)\.(\d+)$').firstMatch(ref);
      if (m == null) continue;
      final code = m[1]!, ch = (int.tryParse(m[2]!) ?? 0), vn = (int.tryParse(m[3]!) ?? 0);
      final bi = bookCodes.indexOf(code);
      if (bi < 0) continue;
      final strongs = found[ref]!.toList()..sort();
      final tag = strongs.take(4).join(' ');
      _add(out, seen, always, 'فاندايك الموسومة (عربي)', arabic[ref] ?? '', '${arBook(bi + 1)} ${arNum(ch)}:${arNum(vn)} · $tag',
          SearchTarget.bible('SVD', bi + 1, ch, vn));
      final hebrew = bi < 39;
      final v = hebrew ? wlc : tcg;
      try {
        final verses = await repo.verses(v, bi, code.toUpperCase(), ch);
        final text = verses[vn];
        if (text != null && text.isNotEmpty) {
          _add(out, seen, always, hebrew ? 'العبرية (WLC)' : 'اليونانية (TCG)', text, '${arBook(bi + 1)} ${arNum(ch)}:${arNum(vn)} · $tag',
              SearchTarget.bible(v.api, bi + 1, ch, vn));
        }
      } catch (_) {
        // موضع تعذّر جلبه أونلاين لا يُسقط باقي النتائج.
      }
    }
    if (_meaningCache.length > 12) _meaningCache.remove(_meaningCache.keys.first);
    return _meaningCache[q] = out;
  }

  /// البحث الشامل — searchAll في الموقع: نتائج مجمعة لكل قسم بعدّاد وأفضل 100.
  static Future<SearchOutcome> searchAll(String query, {bool topical = false}) async {
    final out = SearchOutcome();
    final m = _Matcher(query, topical);
    if (m.q.length < 2) return out;
    final seen = <String>{};
    await _searchQuranFull(out, seen, m);
    await _searchDownloadedBibles(out, seen, m);
    await _searchCachedBibles(out, seen, m);
    await _searchOnlineBibles(out, seen, m);
    await _searchCatalogOnline(out, seen, m);
    await _searchHadith(out, seen, m);
    await _searchQuranTafsir(out, seen, m);
    await _searchBibleTafsir(out, seen, m);
    await _searchChurch(out, seen, m);
    await _searchJewish(out, seen, m);
    await _searchNotes(out, seen, m);
    await _searchQuotes(out, seen, m);
    await _searchVideos(out, seen, m);
    _searchConcepts(out, seen, m);
    final t = m.tt;
    if (t != null) {
      out.topicNames = t.topics;
      out.topicRawTerms = t.rawTerms;
      out.topicTokens = t.tokens;
    }
    _rankGroups(out);
    return out;
  }

  /// بحث نطاق «الكتاب المقدس» — فرع executeUnifiedSearch: الترجمات المتاحة محليًا
  /// (منزَّلة أو فصول مقروءة)، بترتيب التغطية الموضوعية عند البحث الموضوعي.
  static Future<SearchOutcome> searchBible(String query, {bool topical = false}) async {
    final out = SearchOutcome();
    final m = _Matcher(query, topical);
    if (m.q.length < 2) return out;
    final scored = <SearchHit>[];
    final seen = <String>{};
    var hadSources = false;
    Future<void> visit(String id, Map<int, Map<int, Map<int, String>>> data, String Function(String, int, int, int, String) label) async {
      data.forEach((b, chs) {
        chs.forEach((ch, verses) {
          verses.forEach((v, text) {
            final s = m.score(text);
            if (s <= 0) return;
            final key = '$b-$ch-$v-$id';
            if (!seen.add(key)) return;
            final root = m.isRootOnly(text);
            final lab = label(text, b, ch, v, id);
            scored.add(SearchHit('الكتاب المقدس', root ? '$lab · مطابقة جذر' : lab, text,
                score: s, target: SearchTarget.bible(id, b, ch, v), byRoot: root));
          });
        });
      });
    }

    final bookNames = ParallelsData.instance.bookNames;
    String label(String text, int b, int ch, int v, String id) {
      final name = b >= 1 && b <= bookNames.length ? bookNames[b - 1] : '$b';
      return '$name ${arNum(ch)} : ${arNum(v)} · ${arVersionName(id, versionLabel(id))}';
    }

    for (final id in await _effectiveIds()) {
      final rec = await TranslationStore.record(id);
      final chapters = rec?['chapters'];
      if (chapters is! Map) continue;
      hadSources = true;
      final data = <int, Map<int, Map<int, String>>>{};
      chapters.forEach((b, chs) {
        if (chs is! Map) return;
        final bm = data.putIfAbsent(int.tryParse('$b') ?? 0, () => {});
        chs.forEach((c, vs) {
          if (vs is! Map) return;
          final cm = bm.putIfAbsent(int.tryParse('$c') ?? 0, () => {});
          vs.forEach((v, t) => cm[int.tryParse('$v') ?? 0] = '$t');
        });
      });
      await visit(id, data, label);
    }
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys()) {
      if (!k.startsWith('asfar_bible_') || k.startsWith('asfar_bible_books_')) continue;
      final rest = k.substring('asfar_bible_'.length);
      final parts = rest.split('_');
      if (parts.length < 3) continue;
      final ch = int.tryParse(parts.removeLast()) ?? 0;
      final book = osisIndex(parts.removeLast());
      final id = parts.join('_');
      if (book <= 0 || ch <= 0) continue;
      Map<int, String> verses;
      try {
        verses = _parseChapterPayload(p.getString(k) ?? '');
      } catch (_) {
        continue;
      }
      hadSources = true;
      await visit(id, {book: {ch: verses}}, label);
    }
    // الترجمات الأونلاين المحددة في إعدادات البحث (غير المنزّلة) تدخل نطاق «الكتاب المقدس» أيضًا.
    try {
      final online = SearchOutcome();
      await _searchCatalogOnline(online, <String>{}, m);
      final extra = online.groups['الكتاب المقدس'] ?? const <SearchHit>[];
      if (extra.isNotEmpty) {
        hadSources = true;
        scored.addAll(extra);
      }
    } catch (e) { quietCatch(e); }
    out.sourcesEmpty = !hadSources;
    // الشاهد المباشر قبل الجذري دائمًا، ثم الأعلى صلة.
    scored.sort((a, b) {
      if (a.byRoot != b.byRoot) return a.byRoot ? 1 : -1;
      return b.score.compareTo(a.score);
    });
    if (m.tt != null) {
      out.topicNames = m.tt!.topics;
      out.topicRawTerms = m.tt!.rawTerms;
      out.topicTokens = m.tt!.tokens;
    }
    out.order.add('الكتاب المقدس');
    out.groups['الكتاب المقدس'] = scored;
    out.counts['الكتاب المقدس'] = scored.length;
    return out;
  }

  /// بحث نطاق «القرآن الكريم» — خدمة alquran.cloud مثل الموقع؛ عند فشلها يُبحث في
  /// المتن المحلي إن وُجد وتُذكر الملاحظة.
  static Future<SearchOutcome> searchQuran(String query, {bool topical = false}) async {
    final out = SearchOutcome();
    final m = _Matcher(query, topical);
    if (m.q.length < 2) return out;
    final t = m.tt;
    final terms = t != null
        ? <String>{query, ...t.rawTerms}.where((x) => x.trim().isNotEmpty).take(8).toList()
        : [query];
    final unique = <String, SearchHit>{};
    try {
      for (final term in terms) {
        final r = await http
            .get(Uri.parse('https://api.alquran.cloud/v1/search/${Uri.encodeComponent(term)}/all/quran-uthmani'))
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) throw Exception('تعذر الاتصال بخدمة البحث القرآني');
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final jd2 = j is Map ? j['data'] : null;
        final matches = jd2 is Map ? jd2['matches'] : null;
        if (matches is! List) continue;
        for (final x in matches) {
          if (x is! Map) continue;
          final s = asInt(x['surah']?['number'], fallback: 1);
          final n = asNumOrNull(x['numberInSurah'])?.toInt() ?? 1;
          unique['$s|$n'] = SearchHit('القرآن الكريم', '${x['surah']?['name'] ?? ''} — الآية ${arNum(n)}', '${x['text'] ?? ''}',
              target: SearchTarget.quran(s, n));
        }
      }
    } catch (e) {
      // المتن المحلي إن كان قد جُلب من قبل.
      try {
        final seen = <String>{};
        await _searchQuranFull(out, seen, _Matcher(query, false));
        if (out.total > 0) {
          out.quranWarning = 'تعذر الاتصال بخدمة البحث القرآني؛ النتائج من المتن المحفوظ محليًا.';
          return out;
        }
      } catch (e) { quietCatch(e); }
      out.error = e is Exception ? e.toString().replaceFirst('Exception: ', '') : '$e';
      return out;
    }
    out.order.add('القرآن الكريم');
    out.groups['القرآن الكريم'] = unique.values.toList();
    out.counts['القرآن الكريم'] = unique.length;
    if (t != null) {
      out.topicNames = t.topics;
      out.topicRawTerms = t.rawTerms;
      out.topicTokens = t.tokens;
    }
    return out;
  }
}

class _Always extends _Matcher {
  _Always() : super('__', false);
  @override
  bool hit(String text) => true;
  @override
  int rank(String text, String where) => 1;
}

/// Scans one SVD verse shard for spans whose normalized Arabic word contains [q].
/// Returns ref -> (Arabic verse text, strong ids). Top-level for Isolate.run.
Map<String, (String, List<String>)> scanSvdMeaning(String body, String q) {
  String nz(String v) {
    var t = v.replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '');
    t = t.replaceAll(RegExp(r'[\u0623\u0625\u0622\u0627]'), '\u0627').replaceAll('\u0649', '\u064A');
    return t.trim();
  }

  final j = jsonDecode(body);
  final verses = (j is Map ? j['verses'] : null) as Map?;
  if (verses == null) return {};
  final strongRe = RegExp(r'[HG]\d{4}[A-Z]?');
  final out = <String, (String, List<String>)>{};
  verses.forEach((k, v) {
    if (k is! String || v is! List || v.length < 2 || v[1] is! List) return;
    final strongs = <String>{};
    for (final span in (v[1] as List)) {
      if (span is! List || span.length < 4) continue;
      final w = nz('${span[2]}');
      if (w.isEmpty || !w.contains(q)) continue;
      strongs.addAll(strongRe.allMatches('${span[3]}').map((m) => m[0]!));
    }
    if (strongs.isNotEmpty) out[k] = ('${v[0]}', strongs.toList());
  });
  return out;
}
