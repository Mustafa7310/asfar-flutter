/// تطبيع وتجذيع عربي — نقل حرفي لـ`asfar_search/normalize.py` و`root.py`
/// من مستودع asfar-ocr، حتى يتطابق مفتاح الكلمة في التطبيق مع مفتاحها في الفهرس
/// المنشور. أي فرق هنا يعني كلمات لا تُوجد في القاموس أبدًا.
library;

import 'dart:convert';

const _diacritics = '\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06ed\u0640\u08d3-\u08ff\u0653-\u0655';

final _diacriticRe = RegExp('[$_diacritics]');
final _keepRe = RegExp(r'[^\w\u0600-\u06ff]+');
final _tokenRe = RegExp(r'[0-9a-z\u0621-\u064a]+');

const _arabicIndic = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';
const _latinDigits = '01234567890123456789';

/// يرجع النص مطبَّعًا بمسافات مفردة بين الكلمات.
String arNormalize(String text, {bool taMarbutaToHa = true, bool dropHamza = true}) {
  if (text.isEmpty) return '';
  var s = text.replaceAll(_diacriticRe, '');
  final sb = StringBuffer();
  for (final ch in s.runes) {
    final c = String.fromCharCode(ch);
    final i = _arabicIndic.indexOf(c);
    sb.write(i >= 0 ? _latinDigits[i] : c);
  }
  s = sb.toString();
  s = s.replaceAll('\u0623', '\u0627').replaceAll('\u0625', '\u0627');
  s = s.replaceAll('\u0622', '\u0627').replaceAll('\u0671', '\u0627');
  if (dropHamza) {
    s = s.replaceAll('\u0624', '\u0648').replaceAll('\u0626', '\u064a');
    s = s.replaceAll('\u0621', '');
  }
  s = s.replaceAll('\u0649', '\u064a');
  if (taMarbutaToHa) s = s.replaceAll('\u0629', '\u0647');
  s = s.toLowerCase();
  s = s.replaceAll(_keepRe, ' ');
  return s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
}

/// كلمات النص بعد التطبيع، بالترتيب ومع التكرار.
List<String> arTokens(String text) => _tokenRe.allMatches(arNormalize(text)).map((m) => m.group(0)!).toList();

const _prefixes = <String>[
  'وبال', 'وكال', 'فبال', 'ولل', 'وال', 'بال', 'كال', 'فال', 'لل', 'ال',
  'است', 'فاست', 'وست', 'ست', 'ان', 'اف',
  'و', 'ف', 'ب', 'ك', 'ل', 'سي', 'سن', 'سوف',
  'ي', 'ت', 'ن', 'ا', 'م',
];

const _formLetters = <String>{'ي', 'ت', 'ن', 'ا', 'م'};

const _suffixes = <String>[
  'هما', 'كما', 'تما', 'وها', 'وهم', 'وهن',
  'ها', 'هم', 'هن', 'كم', 'كن', 'نا', 'ني', 'يه',
  'ات', 'ون', 'ين', 'ان', 'وا', 'تم', 'تن', 'تي', 'ية',
  'ه', 'ة', 'ي', 'ك', 'ت', 'ا', 'و', 'ن',
];

const _weak = <String>{'\u0627', '\u0648', '\u064a', '\u0621'};

const _min = 3;

String _stripPrefix(String tok) {
  for (final p in _prefixes) {
    if (!tok.startsWith(p)) continue;
    if (tok.length - p.length < _min) continue;
    final rest = tok.substring(p.length);
    if (_prefixes.contains(rest) || _suffixes.contains(rest)) continue;
    if (p.length == 1 && _formLetters.contains(p) && _weak.contains(rest[0]) && rest.length <= 3) continue;
    return rest;
  }
  return tok;
}

String _stripSuffix(String tok, {bool longOnly = false}) {
  for (final s in _suffixes) {
    if (longOnly && s.length < 2) continue;
    if (!tok.endsWith(s)) continue;
    if (tok.length - s.length < _min) continue;
    final rest = tok.substring(0, tok.length - s.length);
    if (_prefixes.contains(rest) || _suffixes.contains(rest)) continue;
    return rest;
  }
  return tok;
}

/// تجريد السوابق واللواحق مع إبقاء حروف العلة.
String arStem(String word) {
  var tok = arNormalize(word);
  if (tok.isEmpty) return '';
  tok = tok.split(' ').first;
  if (tok.length <= 3) return tok;
  var cur = _stripPrefix(tok);
  cur = _stripPrefix(cur);
  cur = _stripSuffix(cur);
  final nxt = _stripSuffix(cur, longOnly: true);
  if (nxt.length >= _min) cur = nxt;
  return cur.length >= _min ? cur : tok;
}

String _skeleton(String word) {
  final out = <String>[];
  for (final ch in word.split('')) {
    if (_weak.contains(ch)) continue;
    if (out.isNotEmpty && out.last == ch) continue;
    out.add(ch);
  }
  while (out.isNotEmpty && out.last == '\u0647') {
    out.removeLast();
  }
  return out.join();
}

/// الجذر التقريبي (هيكل الحروف الصحيحة).
String arRootKey(String word) {
  var tok = arNormalize(word);
  if (tok.isEmpty) return '';
  tok = tok.split(' ').first;
  final st = arStem(tok);
  final sk = _skeleton(st);
  return sk.length >= 2 ? sk : st;
}

/// مفتاح كلمة واحدة للقاموس.
String arTokenKey(String tok) => arNormalize(tok);

/// تفصيل للتشخيص: الكلمة، المطبَّع، الجذع، الجذر.
Map<String, String> arAnalyze(String word) {
  final n = arNormalize(word);
  return {'word': word, 'norm': n, 'stem': arStem(n), 'root': arRootKey(n)};
}

/// للاختبار: هل النص يحمل حروفًا عربية؟
bool hasArabic(String s) => RegExp(r'[\u0600-\u06ff]').hasMatch(s);

/// تحويل آمن لـUTF-8 (يُستخدم في قراءة القواميس).
String decodeUtf8(List<int> bytes) => utf8.decode(bytes, allowMalformed: true);
