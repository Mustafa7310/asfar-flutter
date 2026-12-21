import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'analysis_catalog.g.dart';
import 'ling_online.dart';
import 'original_lang.dart';
import '../core/log.dart';
import '../core/num_safe.dart';

/// البطاقة اللغوية (the web's asfar20 inspector): word + language + position + root/morph/meaning
/// from the positional layers (MAQAM / فاندايك الموسومة / TAHOT / TAGNT), the lexicons, or online dictionaries
/// (Sefaria, Perseids Morpheus, dictionaryapi.dev, Wiktionary). No guessing: every field names its source
/// or says it is unavailable, exactly like the page.
class LexicalEntry {
  String word, language, label, context;
  String root, morphology, meaning, cognates, source, localStatus, dictionary;
  String section;
  /// الترجمة المفتوحة عربية غير موسومة بأرقام سترونج: لا بيانات موضعية أصلًا.
  bool untaggedTranslation = false;
  /// مقابل عربي من جسر الجذور العبري/العربي (original_bridge)، حين يوجد.
  String arabicCounterpart = '';
  /// مدخل «المفردات في غريب القرآن» للراغب، مفهرس على الجذر (نص عربي).
  String arabicLexicon = '';
  String arabicLexiconHead = '';
  bool arabicLexiconExact = true;
  /// مفاتيح سترونج التي أثبتها المصدر لهذا الموضع (تُستعمل في «الورود» وفي المعاجم).
  List<String> strongIds = const [];
  LexicalEntry({required this.word, required this.language, required this.label, required this.context, this.section = ''})
      : root = '',
        morphology = '',
        meaning = '',
        cognates = '',
        source = '',
        localStatus = '',
        dictionary = '';

  String _arabicLine() => arabicLexicon.isEmpty
      ? ''
      : 'المعنى العربي (المفردات في غريب القرآن، مادة $arabicLexiconHead${arabicLexiconExact ? '' : ' — مادة مرشّحة تحتاج تحققًا'}):\n$arabicLexicon';

  /// Same text as the web's lexicalText(): used for copy, notes and the assistant draft.
  String text() => [
        'الكلمة: $word',
        'اللغة: $language',
        'الموضع: $label',
        'الجذر والأصل: ${root.isEmpty ? 'غير متاح في المصدر' : root}',
        if (arabicCounterpart.isNotEmpty) 'المقابل العربي: $arabicCounterpart',
        if (_arabicLine().isNotEmpty) _arabicLine(),
        'التحليل الصرفي والنحوي: ${morphology.isEmpty ? 'غير متاح في المصدر' : morphology}',
        'المعاني: ${meaning.isEmpty ? 'لم تُحمّل بيانات معجمية' : meaning}',
        'المقابلات والإحالات: ${cognates.isEmpty ? 'غير متاحة' : cognates}',
        'المصدر: ${source.isEmpty ? 'لا يوجد مصدر معجمي محمّل' : source}',
        if (localStatus.isNotEmpty) 'حالة المحاذاة: $localStatus',
        if (dictionary.isNotEmpty) ...[
          'مدخل معجمي إضافي: الأصل والاشتقاق والمعاني بحسب المدخل، لا ترجيح سياقي آلي:',
          dictionary,
        ],
      ].join('\n');

  /// Fields shown on the card: العربي أولًا، ثم مواد المصادر الأجنبية تحته.
  List<MapEntry<String, String>> fields() => [
        MapEntry('الكلمة', word),
        MapEntry('اللغة', language),
        MapEntry('الموضع', label),
        MapEntry('الجذر والأصل', root.isEmpty ? 'غير متاح' : root),
        MapEntry('المقابل العربي', arabicCounterpart),
        MapEntry('المعنى العربي', _arabicLine()),
        MapEntry('التحليل الصرفي والنحوي', morphology.isEmpty ? 'غير متاح' : morphology),
        MapEntry('المعاني من المصدر', meaning.isEmpty ? 'غير متاحة' : meaning),
        MapEntry('المقابلات والإحالات', cognates.isEmpty ? 'غير متاحة' : cognates),
        MapEntry('المصدر', source.isEmpty ? 'لا يوجد مصدر معجمي محمّل' : source),
        MapEntry('حالة المحاذاة', localStatus),
        MapEntry('مدخل معجمي إضافي (بلغات المصادر)', dictionary),
      ].where((e) => e.value.isNotEmpty).toList();
}

/// A saved card (web key asfar_lexical_notes_v1: [{id,text,context,section,label,createdAt}]).
class LexicalNote {
  final String id, text, context, section, label;
  final int createdAt;
  const LexicalNote(this.id, this.text, this.context, this.section, this.label, this.createdAt);
  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'context': context, 'section': section, 'label': label, 'createdAt': createdAt};
  static LexicalNote fromJson(Map m) => LexicalNote('${m['id'] ?? ''}', '${m['text'] ?? ''}', '${m['context'] ?? ''}', '${m['section'] ?? ''}', '${m['label'] ?? ''}', asInt(m['createdAt']));
}

const _osis = [
  'Gen','Exod','Lev','Num','Deut','Josh','Judg','Ruth','1Sam','2Sam','1Kgs','2Kgs','1Chr','2Chr','Ezra','Neh','Esth','Job','Ps','Prov','Eccl','Song','Isa','Jer','Lam','Ezek','Dan','Hos',
  'Joel','Amos','Obad','Jonah','Mic','Nah','Hab','Zeph','Hag','Zech','Mal','Matt','Mark','Luke','John','Acts','Rom','1Cor','2Cor','Gal','Eph','Phil','Col','1Thess','2Thess','1Tim','2Tim','Titus','Phlm','Heb','Jas','1Pet','2Pet','1John','2John','3John','Jude','Rev',
];

const lexicalNotesKey = 'asfar_lexical_notes_v1';

/// Texts of the "طلب تحليل لغوي" decision (web renderLexical, button "تحليل سياقي بالنموذج النشط · تجريبي").
const contextAnalysisButtonLabel = 'تحليل سياقي بالنموذج النشط · تجريبي';
const contextAnalysisDecisionTitle = 'طلب تحليل لغوي';
const contextAnalysisDecisionBody =
    'سيُرسل اللفظ وسياقه إلى مزود النموذج النشط. قد تُحتسب تكلفة وفق حسابك. الناتج تحليل آلي غير متحقق، لا مرجع معجمي موثّق.';
const lexicalHint =
    'لا يُستنتج الجذر أو الصرف من شكل الكلمة وحده. البيانات غير المتاحة تبقى صريحة. الإرسال يجهّز مسودة ولا يبدأ طلبًا مدفوعًا تلقائيًا.';


// ---------- تسميات عربية لرموز MAQAM (القيم كلها مأخوذة من الحزمة نفسها، لا مُقدّرة) ----------
const _posAr = {
  'noun': 'اسم', 'verb': 'فعل', 'adj': 'صفة', 'ADJ': 'صفة', 'adj_comp': 'صفة تفضيل', 'adj_num': 'صفة عددية',
  'adv': 'ظرف', 'adv_interrog': 'ظرف استفهام', 'adv_rel': 'ظرف موصول',
  'conj': 'حرف عطف', 'conj_sub': 'حرف عطف وربط', 'interj': 'حرف نداء',
  'noun_num': 'اسم عدد', 'noun_prop': 'اسم علم', 'noun_quant': 'اسم كمّية',
  'part': 'أداة', 'part_focus': 'أداة توكيد', 'part_fut': 'أداة استقبال', 'part_interrog': 'أداة استفهام',
  'part_neg': 'أداة نفي', 'part_restrict': 'أداة حصر', 'part_verb': 'أداة فعل', 'part_voc': 'أداة نداء',
  'prep': 'حرف جر', 'pron': 'ضمير', 'pron_dem': 'اسم إشارة', 'pron_exclam': 'أداة تعجب',
  'pron_interrog': 'اسم استفهام', 'pron_rel': 'اسم موصول', 'verb_pseudo': 'فعل ناقص', 'abbrev': 'مختصر',
};
const _aspAr = {'p': 'ماضٍ', 'i': 'مضارع', 'c': 'أمر'};
const _voxAr = {'a': 'معلوم', 'p': 'مجهول'};
const _modAr = {'i': 'خبري', 's': 'منصوب', 'j': 'مجزوم', 'e': 'توكيد', 'u': 'غير محدد', 'x': 'غير محدد'};
const _perAr = {'1': 'متكلم', '2': 'مخاطب', '3': 'غائب'};
const _genAr = {'m': 'مذكر', 'f': 'مؤنث', 'u': 'غير محدد'};
const _numAr = {'s': 'مفرد', 'd': 'مثنى', 'p': 'جمع', 'u': 'غير محدد'};
const _sttAr = {'d': 'معرفة', 'i': 'نكرة', 'c': 'مضاف'};
const _casAr = {'n': 'مرفوع', 'a': 'منصوب', 'g': 'مجرور', 'u': 'غير محدد'};
const _prcAr = {
  'Al_det': 'أداة التعريف (ال)', 'bi_prep': 'باء الجر', 'li_prep': 'لام الجر', 'la_emph': 'لام التوكيد',
  'ka_prep': 'كاف التشبيه', 'la_rc': 'لام الربط', 'sa_fut': 'سين الاستقبال', 'li_sub': 'لام الجر (لِـ)',
  'li_jus': 'لام الجزم', 'ta_prep': 'تاء القسم', 'wa_prep': 'واو القسم', 'wa_conj': 'واو العطف',
  'fa_conj': 'فاء العطف', '>a_ques': 'همزة الاستفهام',
};
const _encSpecial = {'mA_rel': 'ما الموصولة', 'ma_interrog': 'ما الاستفهامية', 'man_rel': 'من الموصولة', 'lA_neg': 'لا النافية'};

class LexicalService {
  // ---------- text helpers (ported from asfar22Lex) ----------
  static final _marks = RegExp(r'[\u0300-\u036f\u0483-\u0489\u0591-\u05bd\u05bf\u05c1\u05c2\u05c4\u05c5\u05c7\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06dc\u06df-\u06e8\u06ea-\u06ed\u0640]');
  static const _decomp = {
    'آ': 'ا', 'أ': 'ا', 'إ': 'ا', 'ٱ': 'ا', 'ؤ': 'و', 'ئ': 'ي',
    'ά': 'α', 'έ': 'ε', 'ή': 'η', 'ί': 'ι', 'ϊ': 'ι', 'ΐ': 'ι', 'ό': 'ο', 'ύ': 'υ', 'ϋ': 'υ', 'ΰ': 'υ', 'ώ': 'ω',
    'Ά': 'Α', 'Έ': 'Ε', 'Ή': 'Η', 'Ί': 'Ι', 'Ό': 'Ο', 'Ύ': 'Υ', 'Ώ': 'Ω',
  };

  /// Web norm(): strip combining marks and tatweel, fold alef forms, keep letters and digits only.
  static String norm(String v) {
    final b = StringBuffer();
    for (final r in v.runes) {
      var c = String.fromCharCode(r);
      c = _decomp[c] ?? c;
      if (_marks.hasMatch(c)) continue;
      b.write(c);
    }
    return b.toString().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
  }

  static final _tokRe = RegExp("[\\p{L}\\p{M}ـ]+(?:['’־-][\\p{L}\\p{M}ـ]+)*", unicode: true);

  /// Words of a verse text as the page tokenizes them (those that still hold a letter after norm()).
  static List<RegExpMatch> tokens(String v) => _tokRe.allMatches(v).where((m) => norm(m[0]!).isNotEmpty).toList();

  static bool _sameWords(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (norm(a[i]) != norm(b[i])) return false;
    }
    return true;
  }

  static String _strip(String s) => LingOnline.strip(s);

  static List<dynamic> _flat(dynamic v) => v == null ? const [] : (v is List ? v : [v]);

  static String _plain(String html) {
    var s = html.replaceAll(RegExp(r'<(script|style)[^>]*>.*?</\1>', dotAll: true, caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'<(br|/p|/li|/div|/h[1-6]|/tr|/dd|/dt|/ul|/ol|/table)[^>]*>', caseSensitive: false), '\n');
    s = s.replaceAll(RegExp(r'<[^>]+>'), '');
    return _entities(s);
  }

  static String _entities(String s) => s
      .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => String.fromCharCode((int.tryParse(m[1]!, radix: 16) ?? 0)))
      .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode((int.tryParse(m[1]!) ?? 0)))
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');

  static Future<dynamic> _getJson(String url, int seconds) async {
    final r = await http.get(Uri.parse(url)).timeout(Duration(seconds: seconds));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  static String _detectLang(String word, String given) {
    if (RegExp(r'[\u0590-\u05ff]').hasMatch(word)) return 'he';
    if (RegExp(r'[\u0370-\u03ff\u1f00-\u1fff]').hasMatch(word)) return 'grc';
    if (RegExp(r'[\u0600-\u06ff]').hasMatch(word)) return 'ar';
    if (given.isNotEmpty) return given;
    return 'en';
  }

  // ---------- الصرف بالعربية ----------

  /// صرف ضمير متصل: 3mp_poss -> «ضمير متصل غائب جمع (ملكية)».
  static String? _encAr(String v) {
    if (v.isEmpty) return null;
    final sp = _encSpecial[v];
    if (sp != null) return sp;
    final m = RegExp(r'^([123])([mfd])([spd])_(poss|pron|dobj)$').firstMatch(v);
    if (m == null) return null;
    final per = _perAr[m[1]] ?? '';
    final num = _numAr[m[3]] ?? '';
    final gen = m[2] == 'f' ? 'مؤنث' : (m[2] == 'm' ? 'مذكر' : '');
    final kind = const {'poss': 'ملكية', 'pron': 'ضمير', 'dobj': 'مفعول به'}[m[4]] ?? '';
    return 'ضمير متصل $per $gen $num ($kind)'.replaceAll('  ', ' ');
  }

  /// صفوف MAQAM إلى عربية: النوع والحالة والفعل والسوابق واللواحق، والأسطر الفارغة (0/na) تُحذف.
  static String arabicMorphQuran(Map<String, String> f) {
    String g(String k) {
      final v = f[k] ?? '';
      return (v == '0' || v == 'na') ? '' : v;
    }

    final pos = g('pos');
    final lines = <String>[];
    final head = <String>[];
    final type = _posAr[pos] ?? pos;
    if (type.isNotEmpty) head.add(type);
    final isVerb = pos == 'verb' || pos == 'verb_pseudo';
    if (isVerb) {
      final t = [_aspAr[g('asp')], _voxAr[g('vox')], _modAr[g('mod')]].whereType<String>();
      if (t.isNotEmpty) head.add(t.join(' · '));
      final p = [_perAr[g('per')], _genAr[g('gen')], _numAr[g('num')]].whereType<String>();
      if (p.isNotEmpty) head.add(p.join(' '));
    } else {
      final st = [_sttAr[g('stt')], _casAr[g('cas')]].whereType<String>();
      if (st.isNotEmpty) head.add(st.join(' · '));
      final p = [_numAr[g('num')], _genAr[g('gen')]].whereType<String>();
      if (p.isNotEmpty) head.add(p.join(' '));
    }
    if (head.isNotEmpty) lines.add(head.join(' · '));
    final pre = [
      for (final k in ['prc3', 'prc2', 'prc1', 'prc0'])
        if (g(k).isNotEmpty) _prcAr[g(k)] ?? g(k),
    ];
    if (pre.isNotEmpty) lines.add('السوابق: ${pre.join(' + ')}');
    final suf = [
      for (final k in ['enc0', 'enc1'])
        if (_encAr(g(k)) != null) _encAr(g(k))!,
    ];
    if (suf.isNotEmpty) lines.add('اللواحق: ${suf.join(' + ')}');
    final lex = g('lex'), stem = g('stem');
    if (lex.isNotEmpty || stem.isNotEmpty) {
      lines.add('اللمّة: ${lex.isNotEmpty ? lex : stem}${stem.isNotEmpty && stem != lex ? ' · الصيغة: $stem' : ''}');
    }
    final raw = [
      for (final k in ['pos', 'asp', 'vox', 'mod', 'per', 'stt', 'cas', 'gen', 'num'])
        if (g(k).isNotEmpty) '$k=${g(k)}',
    ].join(' · ');
    if (raw.isNotEmpty) lines.add('(الرمز الخام: $raw)');
    return lines.join('\n');
  }

  // ---------- المفردات في غريب القرآن (فهرس على الجذر) ----------

  /// حزمة المفردات: نص الراغب مفهرسًا على الجذر، تُقرأ مرة واحدة في الجلسة.
  static const mufradatUrl = 'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/api/ling/mufradat/all.json';
  static Future<Map<String, dynamic>?>? _mufFuture;

  static Future<Map<String, dynamic>?> _mufradatData() {
    final hit = _mufFuture;
    if (hit != null) return hit;
    final f = () async {
      try {
        final r = await http.get(Uri.parse(mufradatUrl)).timeout(const Duration(seconds: 30));
        if (r.statusCode != 200) return null;
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        return j is Map<String, dynamic> ? j : null;
      } catch (_) {
        return null;
      }
    }();
    _mufFuture = f;
    return f;
  }

  static String _foldAr(String v) {
    final b = StringBuffer();
    for (final r in v.runes) {
      var c = String.fromCharCode(r);
      c = _decomp[c] ?? c;
      if (c == 'ى') c = 'ي';
      if (c == 'ة') c = 'ه';
      if (_marks.hasMatch(c)) continue;
      b.write(c);
    }
    return b.toString().replaceAll(RegExp(r'[^\u0621-\u064A]'), '');
  }

  /// مفتاح الجذر: حروفه الأصلية بعد حذف حروف العلّة وردّ المضعّف (س.م.ي و«سما» و«سمم» مفتاح واحد).
  static String rootKey(String root) {
    final folded = _foldAr(root);
    final consonants = folded.split('').where((c) => !'اوي'.contains(c)).join();
    return consonants.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
  }

  /// مادة الراغب لجذر: مطابقة تامة، ثم مطابقة بعد توحيد حروف العلّة، ثم بعد ردّ المضعّف، وإلا أول مرشّح.
  static (String head, String text, bool exact)? mufradatPick(Map<String, dynamic> pack, String root) {
    final entries = pack['entries'];
    final keys = pack['keys'];
    if (entries is! List || keys is! Map) return null;
    final k = rootKey(root);
    if (k.isEmpty) return null;
    final idx = keys[k];
    if (idx is! List || idx.isEmpty) return null;
    String headOf(int i) => '${(entries[i] as Map)['h']}';
    String textOf(int i) => '${(entries[i] as Map)['t']}';
    final folded = _foldAr(root);
    String weak(String v) => _foldAr(v).replaceAll(RegExp(r'[اوي]'), '·');
    String dstrip(String v) => _foldAr(v).replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
    final list = [for (final x in idx) x as int];
    for (final i in list) {
      if (_foldAr(headOf(i)) == folded) return (headOf(i), textOf(i), true);
    }
    for (final i in list) {
      if (weak(headOf(i)) == weak(folded)) return (headOf(i), textOf(i), true);
    }
    for (final i in list) {
      if (dstrip(headOf(i)) == dstrip(folded)) return (headOf(i), textOf(i), true);
    }
    return (headOf(list.first), textOf(list.first), false);
  }

  /// يملأ المعنى العربي من المفردات، ويتركه فارغًا بهدوء إن لم تُقرأ الحزمة.
  static Future<void> _mufradat(LexicalEntry e, String root) async {
    final pack = await _mufradatData();
    if (pack == null) return;
    final hit = mufradatPick(pack, root);
    if (hit == null) return;
    e.arabicLexiconHead = hit.$1;
    e.arabicLexicon = hit.$2;
    e.arabicLexiconExact = hit.$3;
    final src = '${pack['source'] ?? 'المفردات في غريب القرآن'}';
    if (!e.source.contains('المفردات')) e.source = e.source.isEmpty ? src : '${e.source}\n$src';
  }

  // ---------- local / aligned layer (web lookup()) ----------

  /// CAMeL Lab MAQAM Quran layer (pack id "quran", one shard per surah), aligned on the whole verse.
  /// Returns true when a verified per-word row filled the entry.
  static Future<bool> _quran(LexicalEntry e, List<String> source, int surah, int verse, String full, int wordIndex) async {
    final d = await LingOnline.read('quran', verse: '$surah');
    if (d is! Map) return false;
    final fields = [for (final f in (d['fields'] as List? ?? const [])) '$f'];
    final rows = (d['verses'] as Map?)?['$surah:$verse'];
    int ix(String k) => fields.indexOf(k);
    var ts = tokens(full).map((m) => m[0]!).toList();
    var shift = 0;
    if (surah != 1 && surah != 9 && verse == 1 && ts.length >= 4 && _sameWords(ts.sublist(0, 4), ['بسم', 'الله', 'الرحمن', 'الرحيم'])) {
      ts = ts.sublist(4);
      shift = 4;
    }
    if (rows is List && _sameWords(ts, [for (final r in rows) '${(r as List)[ix('tanzil_diac_uthmani')]}']) && wordIndex >= shift) {
      final i = wordIndex - shift;
      if (i < rows.length) {
        final r = rows[i] as List;
        String at(String k) => ix(k) >= 0 && ix(k) < r.length ? '${r[ix(k)]}' : '';
        var root = at('root');
        if (const ['na', 'NTWS', ''].contains(root)) root = 'غير مسجل لهذا اللفظ؛ لا يُستنتج آليًا';
        e.root = root;
        e.meaning = at('stemgloss');
        e.morphology = arabicMorphQuran({for (final k in fields) k: at(k)});
        source.add('MAQAM، CC BY 4.0؛ محاذاة الآية كاملة بتطبيع العلامات فقط، دون تغيير النص.');
        return true;
      }
    } else {
      source.add('MAQAM مثبت، لكن محاذاة الآية لم تُثبت. لم تُسند بيانات موضعية.');
    }
    return false;
  }

  /// Word of Van Dyke -> Strong's ids, aligned on the whole verse (web: data("svd", book)).
  static Future<List<String>> _svd(List<String> source, String osisBook, int chapter, int verse, String full, int wordIndex, String word) async {
    final j = await LingOnline.read('svd', verse: osisBook);
    final v = ((j as Map?)?['verses'] as Map?)?['$osisBook.$chapter.$verse'];
    if (v is! List || v.length < 2 || v[1] is! List) return const [];
    final vt = '${v[0]}';
    if (!_sameWords(tokens(vt).map((m) => m[0]!).toList(), tokens(full).map((m) => m[0]!).toList())) {
      source.add('SVD الموسوم مثبت، لكن نص هذا العدد لم يجتز المحاذاة الكاملة؛ لا ربط تخميني.');
      return const [];
    }
    final ts = tokens(full);
    if (wordIndex < 0 || wordIndex >= ts.length) return const [];
    final start = norm(full.substring(0, ts[wordIndex].start)).length;
    final spans = [
      for (final x in (v[1] as List))
        if (x is List && x.length >= 4 && start >= norm(vt.substring(0, asInt(x[0]).clamp(0, vt.length))).length && start < norm(vt.substring(0, asInt(x[1]).clamp(0, vt.length))).length) x,
    ];
    if (spans.length != 1) return const [];
    return [for (final m in RegExp(r'[HG]\d{4}[A-Z]?').allMatches('${spans[0][3]}')) m[0]!];
  }

  static Future<List<String>> _svdIds(LexicalEntry e, List<String> source, String osisBook, int chapter, int verse, String full, int wordIndex) async {
    final j = await LingOnline.read('svd', verse: osisBook);
    final v = ((j as Map?)?['verses'] as Map?)?['$osisBook.$chapter.$verse'];
    final ids = await _svd(source, osisBook, chapter, verse, full, wordIndex, e.word);
    if (ids.isNotEmpty && v is List) {
      final ts = tokens(full);
      final start = norm(full.substring(0, ts[wordIndex].start)).length;
      final vt = '${v[0]}';
      for (final x in (v[1] as List)) {
        if (x is List && x.length >= 4 && start >= norm(vt.substring(0, asInt(x[0]).clamp(0, vt.length))).length && start < norm(vt.substring(0, asInt(x[1]).clamp(0, vt.length))).length) {
          e.meaning = 'ارتباط عبارة في ترجمة فاندايك: ${x[2]}. ليس جذرًا عربيًا ولا تحليلًا صرفيًا عربيًا.';
          break;
        }
      }
      source.add('AraSVD 7.0.1، Sami Abdel Malik / Arabic Bible Outreach Ministry / STEPBible.org، CC BY-SA 4.0. محاذاة الآية كاملة.');
    }
    return ids;
  }

  static String _title(String id) {
    for (final p in analysisPacks) {
      if (p.id == id) return p.title;
    }
    return id;
  }

  /// TAHOT / TAGNT row of the clicked word, matched on the whole verse (web: the "he/grc" branch of lookup()).
  /// Returns the Strong's ids; fills morphology/meaning on the entry.
  static Future<List<String>> _original(LexicalEntry e, List<String> source, String shortBook, int chapter, int verse, String full, int wordIndex) async {
    final hebrew = RegExp(r'^(he|heb)$').hasMatch(e.language);
    final id = hebrew ? 'hebrew-positions' : 'greek-positions';
    final ref = '$shortBook.$chapter.$verse';
    final d = await LingOnline.read(id, verse: shortBook);
    final rows = ((d as Map?)?['verses'] as Map?)?[ref];
    if (rows is! List) return const [];
    List<List> asRows(Iterable it) => [for (final r in it) (r as List)];
    final all = asRows(rows);
    final variants = <List<List>>[];
    if (hebrew) {
      variants.add([for (final r in all) if ('${r[0]}'.split('=').length > 1 && '${r[0]}'.split('=')[1] == 'L') r]);
    } else {
      for (final ed in ['NA28', 'NA27', 'Tyn', 'SBL', 'WH', 'Treg', 'TR', 'Byz']) {
        variants.add([for (final r in all) if ('${r.length > 3 ? r[3] : ''}'.split('+').contains(ed)) r]);
      }
    }
    final fullWords = tokens(full).map((m) => m[0]!).toList();
    final matches = [
      for (final a in variants)
        if (a.isNotEmpty && _sameWords(fullWords, [for (final r in a) '${r[1]}'.replaceAll(RegExp(r'[/\\]'), '')])) a,
    ];
    final cands = [for (final a in matches) if (wordIndex >= 0 && wordIndex < a.length) a[wordIndex]];
    final unique = <String>{
      for (final r in cands) jsonEncode([r[1], r[2], hebrew ? r[3] : '']),
    };
    if (unique.length == 1) {
      final r = cands.first;
      String at(int i) => i < r.length ? '${r[i]}' : '';
      final ids = [for (final m in RegExp(r'[HG]\d{4}[A-Z]?').allMatches(at(2))) m[0]!];
      final code = hebrew ? at(3) : at(2).split('=').skip(1).join('=');
      e.morphology = hebrew ? decodeHeb(code) : decodeGrk(code);
      e.meaning = hebrew ? at(4) : at(5);
      source.add('${_title(id)}، CC BY 4.0. محاذاة جميع كلمات العدد؛ القراءة البديلة لا تُفرض على النص.');
      return ids;
    }
    source.add('طبقة الأصل مثبتة، لكن المحاذاة أو القراءة ملتبسة؛ لا تحليل موضعي.');
    return const [];
  }

  /// مفتاح حزمة TIPNR: رقم بأربع خانات بعد الحرف (H0175)، وهو ما تفهرسه الحزمة فعلًا.
  static String tipnrKey(String id) {
    final m = RegExp(r'^([HG])(\d+)').firstMatch(id);
    if (m == null) return 'i:$id';
    return 'i:${m[1]}${m[2]!.padLeft(4, '0')}';
  }

  /// الحزم المعجمية بترتيب العرض. «bdb» لا يُطلب بمفتاح Strong (مفاتيحه x: عبر فهرس العبرية أدناه).
  static const _dictPacks = ['greek', 'hebrew-strong', 'greek-strong-pd', 'lsj', 'bdb-full', 'latin-ls', 'latin-elementary', 'TIPNR'];

  /// أقصى طول لمدخل واحد، حتى لا يغرق البطاقة نص إنجليزي طويل.
  static const _entryCap = 2500;

  static Future<String> _rowsDictionaries(List<String> ids, String word, String language, List<String> references) async {
    final nw = norm(word);
    final latin = RegExp(r'^(la|lat|latin)$').hasMatch(language);
    final jobs = <Future<(String, String)?>>[];
    for (final id in _dictPacks) {
      final proper = id == 'TIPNR';
      final greekId = id.startsWith('greek') || id == 'lsj';
      final isLatin = id.startsWith('latin');
      if (!proper && latin != isLatin) continue;
      if (!latin && !proper) {
        final skip = ids.isNotEmpty
            ? !ids.any((n) => greekId ? n[0] == 'G' : n[0] == 'H')
            : (greekId ? !RegExp(r'^(grc|el|greek)$').hasMatch(language) : !RegExp(r'^(he|heb|arc)$').hasMatch(language));
        if (skip) continue;
      }
      final List<String> keys;
      if (proper) {
        keys = [
          if (ids.isNotEmpty) for (final n in ids) tipnrKey(n),
          'w:${nw.toLowerCase()}',
        ];
      } else if (id == 'greek' || id == 'lsj') {
        keys = ids.isNotEmpty ? [for (final n in ids) 'i:$n'] : ['w:$nw'];
      } else if (isLatin) {
        keys = ['w:${nw.toLowerCase()}'];
      } else {
        keys = ids.isNotEmpty ? [for (final n in ids) 's:${_strip(n)}'] : ['w:$nw'];
      }
      jobs.add(_dictJob(id, keys, ids, word, proper, isLatin));
    }
    final results = await Future.wait(jobs);
    final out = <String>[];
    for (final r in results) {
      if (r == null) continue;
      out.add(r.$1);
      references.add(r.$2);
    }
    final hIds = ids.where((x) => x.startsWith('H')).toList();
    if (hIds.isNotEmpty) {
      final ix = await LingOnline.read('hebrew-index', keys: [for (final n in hIds) 'n:${int.tryParse(n.substring(1).replaceAll(RegExp(r'[^0-9]'), '')) ?? 0}']);
      final rows = [
        for (final r in ((ix as Map?)?['rows'] as List? ?? const []))
          if (r is List && r.length > 2 && r[2] is Map && hIds.any((n) => (int.tryParse(n.substring(1).replaceAll(RegExp(r'[^0-9]'), '')) ?? -1) == (int.tryParse('${(r[2] as Map)['strong']}') ?? -2))) r,
      ];
      if (rows.isNotEmpty) {
        final keys = [for (final r in rows) '${(r[2] as Map)['bdb']}'];
        final b = await LingOnline.read('bdb', keys: [for (final k in keys) 'x:$k']);
        final got = <String>[];
        for (final r in ((b as Map?)?['rows'] as List? ?? const [])) {
          if (r is List && r.length > 3 && keys.contains('${r[0]}')) got.add('BDB (حالة المدخل: ${r[3]}): ${_cap('${r[2]}')}');
        }
        if (got.isNotEmpty) {
          out.add('${_title('bdb')}:\n${got.join('\n')}');
          references.add(_title('bdb'));
        }
      }
    }
    return out.join('\n\n');
  }

  static String _cap(String v) => v.length > _entryCap ? '${v.substring(0, _entryCap)}…' : v;

  /// حزمة معجمية واحدة: طلب واحد متوازٍ مع غيرها، ثم تصفية الصفوف كما في الموقع.
  static Future<(String, String)?> _dictJob(String id, List<String> keys, List<String> ids, String word, bool proper, bool latin) async {
    try {
      final d = await LingOnline.read(id, keys: keys);
      final all = (d as Map?)?['rows'] as List?;
      if (all == null || all.isEmpty) return null;
      final nw = norm(word);
      final List rows;
      if (id == 'greek' || id == 'lsj') {
        rows = [
          for (final r in all)
            if (r is List && (ids.isNotEmpty ? ids.any((n) => r.take(3).any((x) => '$x'.contains(n))) : (r.length > 3 && '${r[3]}'.split(RegExp(r'[,;]')).any((x) => norm(x) == nw)))) r,
        ];
      } else {
        rows = [
          for (final r in all)
            if (r is List && r.isNotEmpty && _matchRow(id, r, ids, word, proper, latin)) r,
        ];
      }
      if (rows.isEmpty) return null;
      final body = rows.take(8).map((r) {
        final l = r as List;
        String at(int i) => i < l.length ? '${l[i]}' : '';
        return _cap((id == 'greek' || id == 'lsj') ? [at(3), at(4), at(6), at(7)].where((x) => x.isNotEmpty).join(' · ') : at(2));
      }).join('\n');
      if (body.trim().isEmpty) return null;
      return ('${_title(id)}:\n$body', _title(id));
    } catch (_) {
      return null;
    }
  }

  static bool _matchRow(String id, List r, List<String> ids, String word, bool proper, bool latin) {
    final nw = norm(word).toLowerCase();
    String at(int i) => i < r.length ? '${r[i]}' : '';
    if (proper) {
      return ids.isNotEmpty ? ids.any((n) => at(0).split(' ').any((v) => v == n)) : at(1).split(' | ').any((w) => norm(w).toLowerCase() == nw);
    }
    if (latin) return norm(at(1)).toLowerCase() == nw;
    if (ids.isNotEmpty) return ids.any((n) => _strip(n) == _strip(at(0)));
    return at(1).isNotEmpty && norm(at(1)) == norm(word);
  }

  /// Local/aligned lookup. Returns true when something verified or a matching dictionary entry was found.
  /// [presetIds] (من شاشة اللغة الأصلية) يتجاوز المحاذاة: الرقم نفسه مثبت في المصدر.
  static Future<bool> _lookup(
    LexicalEntry e, {
    String? bookCode,
    int? chapter,
    int? verse,
    int? surah,
    String? versionApi,
    String? full,
    int? wordIndex,
    List<String>? presetIds,
    String? morphCode,
    void Function(LexicalEntry)? onUpdate,
  }) async {
    final source = <String>[];
    var ids = <String>[for (final n in (presetIds ?? const <String>[])) if (n.trim().isNotEmpty) n.trim()];
    var matched = ids.isNotEmpty;
    String? rootFromLocal;
    if (full != null && wordIndex != null) {
      if (e.section == 'quran' && surah != null && verse != null) {
        matched = await _quran(e, source, surah, verse, full, wordIndex);
        if (matched) rootFromLocal = e.root;
      } else if (e.section != 'quran' && bookCode != null && chapter != null && verse != null) {
        final bi = _bookIndex(bookCode);
        if (bi >= 0) {
          if (versionApi == 'SVD') {
            final got = await _svdIds(e, source, _osis[bi], chapter, verse, full, wordIndex);
            if (got.isNotEmpty) {
              ids = got;
              matched = true;
            }
          }
          if (RegExp(r'^(he|heb|grc|el|greek)$').hasMatch(e.language)) {
            final got = await _original(e, source, bookCodes[bi], chapter, verse, full, wordIndex);
            if (got.isNotEmpty) {
              ids = got;
              matched = true;
            }
          }
        }
      }
    }
    if (morphCode != null && morphCode.trim().isNotEmpty && e.morphology.isEmpty) {
      final hebrew = RegExp(r'^(he|heb|arc)$').hasMatch(e.language);
      e.morphology = hebrew ? decodeHeb(morphCode.trim()) : decodeGrk(morphCode.trim());
    }
    final refs = <String>[];
    String dic = '';
    try {
      dic = await _rowsDictionaries(ids, e.word, e.language, refs);
    } catch (err) {
      quietCatch(err);
    }
    if (dic.isNotEmpty) source.addAll(refs);
    // Offline fallback: the downloaded original pack lexicon, like the page's asfar22Lex data().
    if (ids.isNotEmpty && dic.isEmpty) {
      final lex = await OriginalLang.lookup(ids.first);
      if (lex != null) {
        dic = [lex.lemma, lex.translit, lex.gloss, lex.def].where((x) => x.isNotEmpty).join(' · ');
        if (dic.isNotEmpty) source.add('معجم STEPBible (TBESG / TBESH)');
      }
    }
    // المفردات على الجذر: يُحمَّل في الخلفية ثم تُحدَّث البطاقة، فلا ينتظر القارئ تنزيله.
    if (rootFromLocal != null && rootFromLocal.isNotEmpty && RegExp(r'^[\u0621-\u064A.\u064B-\u0652]+$').hasMatch(rootFromLocal)) {
      _mufradat(e, rootFromLocal).then((_) => onUpdate?.call(e));
    }
    if (!matched && dic.isEmpty) {
      if (source.isNotEmpty) e.localStatus = source.join('\n');
      return false;
    }
    e.strongIds = ids;
    e.root = (rootFromLocal != null && rootFromLocal.isNotEmpty)
        ? rootFromLocal
        : (ids.isNotEmpty ? 'مفاتيح اللمم الأصلية: ${ids.join(' / ')}' : 'غير مثبت من السياق');
    if (e.morphology.isEmpty) e.morphology = 'لا توجد بيانات صرفية موضعية متحقة لهذا اللفظ';
    if (e.meaning.isEmpty) e.meaning = dic.isNotEmpty ? 'مداخل معجمية مطابقة، لا ترجيح سياقي آلي' : 'لم تُثبت محاذاة هذا الموضع';
    e.cognates = ids.isNotEmpty ? ids.join(' / ') : e.cognates;
    e.dictionary = dic;
    e.source = source.isEmpty ? 'الحزم المحلية المنزلة' : source.join('\n');
    return true;
  }

  static int _bookIndex(String code) {
    final i = bookCodes.indexOf(code);
    return i >= 0 ? i : _osis.indexOf(code);
  }

  // ---------- online dictionaries ----------

  static Future<void> _sefaria(LexicalEntry e) async {
    final url = 'https://www.sefaria.org/api/words/${Uri.encodeComponent(e.word)}';
    final data = await _getJson(url, 12).catchError((_) => throw Exception('تعذر معجم Sefaria.'));
    if (data is! List || data.isEmpty) throw Exception('لم يُعثر على مدخل معجمي.');
    String letters(dynamic w) => '$w'.replaceAll(RegExp(r'[\u0591-\u05c7\u0300-\u036f]'), '').replaceAll(RegExp(r'[^\u05d0-\u05ea]'), '');
    final queried = letters(e.word);
    final scored = [for (final (i, x) in data.indexed) (x as Map, i, letters(x['headword']) == queried ? 2 : 0)]
      ..sort((a, b) => b.$3 != a.$3 ? b.$3.compareTo(a.$3) : a.$2.compareTo(b.$2));
    final entries = scored.take(5).map((x) => x.$1).toList();
    e.root = '${entries.map((x) => x['headword']).join(' / ')} (مداخل معجمية مرشحة، وليست إثباتًا للجذر في السياق)';
    e.morphology = entries.map((x) => ((x['content'] as Map?)?['morphology'] ?? 'غير متاح').toString()).join(' / ');
    List<String> senses(dynamic x) {
      if (x is! Map) return const [];
      return [
        if (x['definition'] != null && '${x['definition']}'.isNotEmpty) _plain('${x['definition']}').trim(),
        for (final s in (x['senses'] as List? ?? const [])) ...senses(s),
      ].where((s) => s.isNotEmpty).toList();
    }
    e.meaning = entries.map((x) => '${x['parent_lexicon']}: ${senses(x['content']).take(10).join('; ')}').join('\n');
    String attr(Map x) {
      final d = x['parent_lexicon_details'];
      if (d is Map) {
        final a = d['attribution'] ?? d['source'];
        if (a != null && '$a'.isNotEmpty) return '$a';
      }
      return '${x['parent_lexicon']}';
    }
    e.source = '$url · ${entries.map(attr).join(' / ')}';
  }

  static Future<void> _morpheus(LexicalEntry e) async {
    final greek = !RegExp(r'^(la|lat)$').hasMatch(e.language);
    final url = 'https://services.perseids.org/bsp/morphologyservice/analysis/word?lang=${greek ? 'grc' : 'lat'}&engine=${greek ? 'morpheusgrc' : 'morpheuslat'}&word=${Uri.encodeComponent(e.word)}';
    final dynamic data = await _getJson(url, 12).catchError((_) => throw Exception('تعذر محلل Perseids.'));
    final rdf = data is Map ? data['RDF'] : null;
    final annotations = _flat(rdf is Map ? rdf['Annotation'] : null);
    final analyses = [
      for (final a in annotations)
        if (a is Map)
          for (final b in _flat(a['Body']))
            if (b is Map)
              for (final x in _flat(b['rest'] is Map ? (b['rest'] as Map)['entry'] : null))
                if (x is Map) x,
    ];
    if (analyses.isEmpty) throw Exception('لا تحليل صرفي متاح لهذه الصيغة.');
    final heads = <String>{
      for (final x in analyses)
        if (x['dict'] is Map && (x['dict'] as Map)['hdwd'] is Map && ((x['dict'] as Map)['hdwd'] as Map)[r'$'] != null) '${((x['dict'] as Map)['hdwd'] as Map)[r'$']}',
    };
    e.root = '${heads.join(' / ')} (لمّة معجمية، لا جذر سامي)';
    e.morphology = analyses.take(8).map((x) {
      return _flat(x['infl']).map((y) {
        if (y is! Map) return '';
        return y.entries.where((kv) => kv.key != 'term').map((kv) => '${kv.key}: ${kv.value is Map ? ((kv.value as Map)[r'$'] ?? '') : ''}').join(', ');
      }).join(' / ');
    }).join('\n');
    e.meaning = 'يعرض المصدر التحليل الصرفي المحتمل؛ التعريف المعجمي والسياق الدلالي غير متاحين من هذه الخدمة.';
    e.source = '$url · Perseids / Morpheus';
  }

  static Future<void> _english(LexicalEntry e) async {
    final url = 'https://api.dictionaryapi.dev/api/v2/entries/en/${Uri.encodeComponent(e.word)}';
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('لم يرجع المعجم مدخلًا متاحًا.');
    final data = jsonDecode(utf8.decode(r.bodyBytes));
    if (data is! List) throw Exception('استجابة معجمية غير معروفة.');
    e.root = data.map((x) => '${x['origin']}').where((x) => x.isNotEmpty && x != 'null').join(' / ');
    if (e.root.isEmpty) e.root = 'غير متاح في المصدر';
    e.meaning = [
      for (final x in data)
        for (final m in (x['meanings'] as List? ?? const []))
          for (final d in (m['definitions'] as List? ?? const []).take(4)) '${m['partOfSpeech']}: ${d['definition']}',
    ].join('\n');
    final poss = <String>{};
    for (final x in data) {
      for (final m in (x['meanings'] as List? ?? const [])) {
        poss.add('${m['partOfSpeech']}');
      }
    }
    e.morphology = poss.join('، ');
    e.source = url;
  }

  /// Wiktionary section for the word's language, as plain text (web: the parse API + heading walk).
  static Future<void> _wiktionary(LexicalEntry e) async {
    final url = 'https://en.wiktionary.org/w/api.php?action=parse&prop=text&format=json&origin=*&page=${Uri.encodeComponent(e.word)}';
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return;
    final data = jsonDecode(utf8.decode(r.bodyBytes));
    var html = (((data is Map ? data['parse'] : null) as Map?)?['text'] as Map?)?['*'];
    if (html is! String) return;
    html = html
        .replaceAll(RegExp(r'<(script|style)[^>]*>.*?</\1>', dotAll: true, caseSensitive: false), '')
        .replaceAll(RegExp(r'<span class="mw-editsection">.*?</span></span>', dotAll: true), '')
        .replaceAll(RegExp(r'<sup[^>]*class="[^"]*reference[^"]*"[^>]*>.*?</sup>', dotAll: true), '')
        .replaceAll(RegExp(r'<div[^>]*class="[^"]*NavFrame[^"]*"[^>]*>.*?</div>\s*</div>', dotAll: true), '');
    const names = {'ar': 'Arabic', 'he': 'Hebrew', 'grc': 'Ancient_Greek', 'el': 'Greek', 'la': 'Latin', 'en': 'English'};
    final name = names[e.language];
    if (name == null) return;
    final hi = html.indexOf('id="$name"');
    if (hi < 0) return;
    var from = html.indexOf('</h2>', hi);
    if (from < 0) return;
    from += 5;
    final wrap = html.indexOf('</div>', from);
    if (wrap >= 0 && html.substring(from, wrap).trim().isEmpty) from = wrap + 6;
    var end = html.length;
    final n1 = html.indexOf('<h2', from), n2 = html.indexOf('mw-heading2', from);
    for (final n in [n1, n2]) {
      if (n >= 0 && n < end) end = n;
    }
    if (end < html.length) {
      final lt = html.lastIndexOf('<div', end);
      if (lt >= from && html.substring(lt, end).contains('mw-heading')) end = lt;
    }
    final text = _plain(html.substring(from, end)).replaceAll(RegExp(r'\n[ \t]*\n(?:[ \t]*\n)+'), '\n\n').trim();
    if (text.isEmpty) return;
    e.dictionary = text.length > 16000 ? text.substring(0, 16000) : text;
    final rm = RegExp(r'(?:^|\n)Root\s*\n+([^\n]+)', caseSensitive: false).firstMatch(text);
    if (rm != null) {
      e.root = '${rm[1]!.trim()} (الجذر كما يورده ويكاموس، لا تحليل للصيغة في السياق)';
    } else if (e.root.isEmpty) {
      e.root = 'راجع الاشتقاق في المدخل أدناه؛ لم يُرجّح أصل واحد آليًا.';
    }
    if (e.morphology.isEmpty) e.morphology = 'راجع نوع الكلمة والتصريفات في المدخل أدناه. قد توجد أكثر من قراءة صرفية.';
    if (RegExp(r'Cognates|cognate with|Cognate to|Related terms').hasMatch(text)) e.cognates = 'راجع قسم المقابلات أو الألفاظ ذات الصلة في المدخل المرفق.';
    if (RegExp(r'Failed to fetch|لا يوجد معجم|غير متاح|لا تحليل').hasMatch(e.meaning)) {
      e.meaning = 'راجع التعريفات في المدخل المعجمي أدناه. الترجيح السياقي يتطلب مراجعة الباحث.';
    }
    final ds = 'https://en.wiktionary.org/wiki/${Uri.encodeComponent(e.word)}';
    if (e.source == 'غير متاح الآن') e.source = '';
    e.source = '${e.source}${e.source.isEmpty ? '' : '\n'}$ds · Wiktionary / CC BY-SA';
  }

  static String wiktionaryLink(String word) => 'https://en.wiktionary.org/wiki/${Uri.encodeComponent(word)}';

  /// Inspect a word. [fullText] and [wordIndex] (index among the verse's tokens, see [tokens]) allow the
  /// aligned layers (MAQAM / فاندايك / TAHOT / TAGNT) exactly like the page; [surah] is for the Quran
  /// (set [section] to 'quran'); [bookCode] may be the short code (Gen) or the OSIS code (Exod).
  /// [onUpdate] is called with the entry after the first stage and again after the Wiktionary supplement.
  static Future<LexicalEntry> inspect({
    required String word,
    required String language,
    required String label,
    required String context,
    String section = '',
    String? bookCode,
    int? chapter,
    int? verse,
    int? surah,
    String? versionApi,
    String? fullText,
    int? wordIndex,
    List<String>? presetIds,
    String? morphCode,
    String? gloss,
    String? arabicCounterpart,
    void Function(LexicalEntry)? onUpdate,
  }) async {
    final lang = _detectLang(word, language);
    final e = LexicalEntry(word: word, language: lang, label: label, context: context, section: section);
    if (arabicCounterpart != null && arabicCounterpart.trim().isNotEmpty) e.arabicCounterpart = arabicCounterpart.trim();
    e.meaning = 'جارٍ جلب المعجم…';
    onUpdate?.call(e);
    try {
      var local = false;
      try {
        e.meaning = '';
        local = await _lookup(e, bookCode: bookCode, chapter: chapter, verse: verse, surah: surah, versionApi: versionApi, full: fullText, wordIndex: wordIndex, presetIds: presetIds, morphCode: morphCode, onUpdate: onUpdate);
        if (gloss != null && gloss.trim().isNotEmpty) {
          e.cognates = e.cognates.isEmpty ? 'معنى المصدر: ${gloss.trim()}' : '${e.cognates}\nمعنى المصدر: ${gloss.trim()}';
        }
      } catch (_) {
        local = false;
      }
      if (local) {
        onUpdate?.call(e);
        return e;
      }
      final prior = e.localStatus;
      e.localStatus = 'لا توجد محاذاة موضعية متحققة أو مادة معجمية محلية مطابقة. جرى الانتقال للمصادر المتصلة، دون استنتاج جذر أو صرف من شكل الكلمة.${prior.isEmpty ? '' : '\n$prior'}';
      if (RegExp(r'^(he|heb|syr|arc)$').hasMatch(lang)) {
        await _sefaria(e);
      } else if (RegExp(r'^(grc|el|ell|la|lat)$').hasMatch(lang)) {
        await _morpheus(e);
      } else if (RegExp(r'^en(g)?$', caseSensitive: false).hasMatch(lang)) {
        await _english(e);
      } else if (lang == 'ar') {
        e.untaggedTranslation = true;
        throw Exception('هذه الترجمة لا تحمل بيانات موضعية على مستوى الكلمة.');
      } else {
        throw Exception('لا يوجد معجم آلي موثّق متصل لهذه اللغة في هذه النسخة. الفحص يجلب مواد المعجم عبر الإنترنت كما في الموقع؛ تأكد من اتصال الشبكة ثم أعد المحاولة، أو جهّز طلب تحليل للمساعد.');
      }
    } on TimeoutException {
      e.meaning = 'انتهت مهلة المعجم. تأكد من اتصال الإنترنت ثم أعد المحاولة.';
      e.source = 'غير متاح الآن';
    } catch (err) {
      e.meaning = err.toString().replaceFirst('Exception: ', '');
      e.source = 'غير متاح الآن';
    }
    onUpdate?.call(e);
    if (e.root.isEmpty || RegExp(r'غير متاح|غير متصلة|لا يوجد معجم').hasMatch(e.meaning) || RegExp(r'^(grc|el|ell|la|lat|ar)$').hasMatch(lang)) {
      try {
        await _wiktionary(e);
      } catch (_) {
        // A missing dictionary page is not a linguistic result.
      }
      onUpdate?.call(e);
    }
    return e;
  }

  // ---------- card actions ----------

  /// "إضافة إلى الملاحظات": appends to asfar_lexical_notes_v1 (shown as "بطاقات لغوية محفوظة" in the notes).
  static Future<LexicalNote> saveNote(LexicalEntry e) async {
    final p = await SharedPreferences.getInstance();
    final notes = await loadNotes();
    final rnd = Random();
    String hex(int n) => List.generate(n, (_) => rnd.nextInt(16).toRadixString(16)).join();
    final n = LexicalNote('${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}', e.text(), e.context, e.section, e.label, DateTime.now().millisecondsSinceEpoch);
    await p.setString(lexicalNotesKey, jsonEncode([...notes, n].map((x) => x.toJson()).toList()));
    return n;
  }

  static Future<List<LexicalNote>> loadNotes() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(lexicalNotesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final j = jsonDecode(raw);
      return j is List ? [for (final x in j) if (x is Map) LexicalNote.fromJson(x)] : [];
    } catch (_) {
      return [];
    }
  }

  static Future<void> deleteNote(String id) async {
    final p = await SharedPreferences.getInstance();
    final notes = (await loadNotes()).where((n) => n.id != id).toList();
    await p.setString(lexicalNotesKey, jsonEncode(notes.map((x) => x.toJson()).toList()));
  }

  /// Text put in the assistant input by "إرسال إلى المساعد · تجريبي" (a draft, nothing is sent).
  static String assistantDraft(LexicalEntry e) =>
      'حلّل هذه الكلمة في سياقها، وافصل الموثق عن الاحتمال واذكر المصادر دون اختلاق:\n${e.text()}\nالسياق: ${e.context}';

  /// User message of "تحليل سياقي بالنموذج النشط · تجريبي" (sent only after the user confirms the decision).
  static String contextAnalysisPrompt(LexicalEntry e) =>
      'حلّل اللفظ التالي في سياقه. اذكر الأصل أو اللمّة والجذر إن كان مناسبًا، الصرف والنحو والمعاني المحتملة والمقابلات والإحالات إن عرفت. قل غير معلوم عند الجهل ولا تختلق مراجع. هذا تحليل آلي غير موثق.\nالكلمة: ${e.word}\nاللغة: ${e.language}\nالسياق: ${e.context}';

  /// Stores the model's answer on the card the way the page does.
  static void applyContextAnalysis(LexicalEntry e, String answer, String model) {
    e.meaning = 'تحليل آلي غير متحقق، وليس نتيجة معجم موثّق:\n$answer';
    e.source = 'النموذج النشط: $model';
  }
}
