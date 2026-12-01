import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ling_online.dart';
import 'original_lang.dart';

/// البطاقة اللغوية (the web's asfar20 inspector): word + language + position + root/morph/meaning
/// from local alignment (فاندايك الموسومة) or online dictionaries. No guessing: every field names its source
/// or says it is unavailable, exactly like the page.
class LexicalEntry {
  String word, language, label, context;
  String root, morphology, meaning, cognates, source, localStatus;
  LexicalEntry({required this.word, required this.language, required this.label, required this.context})
      : root = '',
        morphology = '',
        meaning = '',
        cognates = '',
        source = '',
        localStatus = '';

  String text() => [
        'الكلمة: $word',
        'اللغة: $language',
        'الموضع: $label',
        'الجذر والأصل: ${root.isEmpty ? 'غير متاح في المصدر' : root}',
        'التحليل الصرفي والنحوي: ${morphology.isEmpty ? 'غير متاح في المصدر' : morphology}',
        'المعاني: ${meaning.isEmpty ? 'لم تُحمّل بيانات معجمية' : meaning}',
        'المقابلات والإحالات: ${cognates.isEmpty ? 'غير متاحة' : cognates}',
        'المصدر: ${source.isEmpty ? 'لا يوجد مصدر معجمي محمّل' : source}',
        if (localStatus.isNotEmpty) 'حالة المحاذاة: $localStatus',
      ].join('\n');
}

class LexicalService {
  static final _svdCache = <String, Map<String, dynamic>?>{};

  /// SVD Strong's span for a word at a verse, from the tagged Van Dyke shards (same as the web's data("svd", book)).
  static Future<String?> _svdStrong(String bookCode, int chapter, int verse, String word) async {
    final key = bookCode;
    if (!_svdCache.containsKey(key)) {
      if (_svdCache.length > 3) _svdCache.remove(_svdCache.keys.first);
      final j = await LingOnline.read('svd', verse: bookCode);
      _svdCache[key] = (j as Map?)?.cast<String, dynamic>();
    }
    final book = _svdCache[key];
    final v = (book?['verses'] as Map?)?['$bookCode.$chapter.$verse'];
    if (v is! List || v.length < 2 || v[1] is! List) return null;
    final plain = word.replaceAll(RegExp(r'[ً-ٰٟ]'), '');
    for (final s in (v[1] as List)) {
      if (s is! List || s.length < 4) continue;
      final w = '${s[2]}'.replaceAll(RegExp(r'[ً-ٰٟ]'), '');
      if (w == plain) {
        final m = RegExp(r'strong:([HG]\d+)').firstMatch('${s[3]}');
        if (m != null) return m.group(1);
      }
    }
    return null;
  }

  static Future<void> _fillFromStrong(LexicalEntry e, String strong) async {
    final lex = await OriginalLang.lookup(strong);
    if (lex != null) {
      e.root = lex.lemma.isNotEmpty ? lex.lemma : 'غير متاح في المصدر';
      e.morphology = lex.morph.isNotEmpty ? lex.morph : 'غير متاح في المصدر';
      e.meaning = lex.def.isNotEmpty ? lex.def : 'غير متاح في المصدر';
      e.source = 'فاندايك العربية الموسومة Strong (محاذاة $strong) + المعجم المحمّل أو عبر الإنترنت';
      e.localStatus = 'محاذاة موضعية متحققة من طبقة فاندايك الموسومة.';
    } else {
      e.root = 'غير متاح في المصدر';
      e.meaning = 'لم تُحمّل بيانات معجمية';
      e.source = 'فاندايك العربية الموسومة Strong (محاذاة $strong)';
      e.localStatus = 'وُجدت المحاذاة ($strong) لكن المعجم غير متاح محليًا أو عبر الإنترنت.';
    }
  }

  static Future<LexicalEntry> inspect({
    required String word,
    required String language,
    required String label,
    required String context,
    String? bookCode,
    int? chapter,
    int? verse,
    String? versionApi,
  }) async {
    var lang = language;
    if (lang.isEmpty) {
      if (RegExp(r'[֐-׿]').hasMatch(word)) {
        lang = 'he';
      } else if (RegExp(r'[Ͱ-῿]').hasMatch(word)) {
        lang = 'grc';
      } else if (RegExp(r'[؀-ۿ]').hasMatch(word)) {
        lang = 'ar';
      } else {
        lang = 'en';
      }
    }
    final e = LexicalEntry(word: word, language: lang, label: label, context: context);

    // Local alignment first (SVD Arabic words -> Strong's), like the page's asfar22Lex.lookup.
    if (versionApi == 'SVD' && bookCode != null && chapter != null && verse != null) {
      final strong = await _svdStrong(bookCode, chapter, verse, word);
      if (strong != null) {
        await _fillFromStrong(e, strong);
        return e;
      }
      e.localStatus = 'لا توجد محاذاة موضعية متحققة في طبقة فاندايك لهذه الكلمة في هذا الموضع.';
    }

    // English: dictionaryapi.dev (the page's English fallback).
    if (lang == 'en') {
      final url = 'https://api.dictionaryapi.dev/api/v2/entries/en/${Uri.encodeComponent(word.toLowerCase())}';
      try {
        final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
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
        return e;
      } catch (err) {
        e.meaning = err.toString().replaceFirst('Exception: ', '');
        e.source = 'غير متاح الآن';
        return e;
      }
    }

    // No verified online dictionary for this language in this version (the page's final error).
    if (e.meaning.isEmpty) {
      e.meaning = 'لا يوجد معجم آلي موثّق متصل لهذه اللغة في هذه النسخة. استخدم الإحالة المعجمية أو جهّز طلب تحليل للمساعد.';
      e.source = 'غير متاح الآن';
    }
    return e;
  }
}
