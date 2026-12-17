import 'dart:convert';

import 'package:http/http.dart' as http;

import 'beblia_repo.dart';
import 'bible_repo.dart';
import 'bolls_repo.dart';
import 'dl_catalog.dart';
import 'translation_store.dart' show osisCode;
import '../core/num_safe.dart';

/// جلب إصحاح من المصادر غير HelloAO — مطابق لـ SOURCE_ADAPTERS في الموقع 0.11.0:
/// getbible / sefaria / ntvmr، وباقي المصادر عبر bolls.life، وbeblia عبر ملفات XML.
class SourceAdapters {
  /// كتب العهد الجديد بترميز NTVMR؛ الفهرس = رقم السفر (1-based) − 40.
  static const _ntvmrBooks = [
    'Matt', 'Mark', 'Luke', 'John', 'Acts', 'Rom', '1Cor', '2Cor', 'Gal', 'Eph', 'Phil', 'Col',
    '1Thess', '2Thess', '1Tim', '2Tim', 'Titus', 'Phlm', 'Heb', 'Jas', '1Pet', '2Pet', '1John', '2John', '3John', 'Jude', 'Rev',
  ];

  /// docID وأسفار كل مخطوطة كما في صفحة الموقع.
  static final _ntvmrDocs = <String, (int, Set<int>)>{
    'MS_SIN01': (20001, {for (var i = 40; i <= 63; i++) i, 65, 66}),
    'MS_ALEX02': (20002, {for (var i = 40; i <= 63; i++) i, 65, 66}),
    'MS_VAT03': (20003, {for (var i = 40; i <= 53; i++) i, 58}),
    'MS_BEZAE05': (20005, {40, 41, 42, 43, 44}),
    'MS_P66': (10066, {43}),
    'MS_P75': (10075, {42, 43}),
    'MS_EPH04': (20004, {for (var i = 40; i <= 52; i++) i, for (var i = 54; i <= 62; i++) i, for (var i = 64; i <= 66; i++) i}),
    'MS_WASH032': (20032, {40, 41, 42}),
    'MS_P45': (10045, {40, 41, 42, 43, 44}),
    'MS_P46': (10046, {for (var i = 45; i <= 52; i++) i, 58}),
  };

  /// كاش السفر الكامل لكل مخطوطة (مثل ntvmrPromises في الموقع).
  static final _ntvCache = <String, Future<Map<int, Map<int, String>>>>{};

  static const _sefariaBooks = {1: 'Genesis', 2: 'Exodus', 3: 'Leviticus', 4: 'Numbers', 5: 'Deuteronomy'};

  /// الفصل [ch] من السفر [book] (1-based) لترجمة من فهرس التنزيلات.
  static Future<Map<int, String>> fetch(DlVersion v, int book, int ch) async {
    switch (v.source) {
      case 'beblia':
        return BebliaRepo().chapter(v.file!, book, ch);
      case 'helloao':
        // إصدارات HelloAO الثابتة (مثل NAV عبر ARBNAV): جلب مباشر من واجهة HelloAO.
        final code = osisCode(book);
        if (code.isEmpty) return {};
        return BibleRepo().chapter(v.apiId ?? v.id, code, ch);
      case 'getbible':
        return _getbible(v.apiId!, book, ch);
      case 'sefaria':
        return _sefaria(book, ch);
      case 'ntvmr':
        return _ntvmr(v.id, book, ch);
      case 'usfm':
        throw Exception('هذه الترجمة تُقرأ من حزمتها المنزّلة في قسم التنزيلات');
      default:
        // bolls / ebible والباقي: الموقع يسقط على bolls.life/get-text بالمعرف أو apiId.
        return BollsRepo().chapter(v.apiId ?? v.id, book, ch);
    }
  }

  static Future<Map<int, String>> _getbible(String apiId, int book, int ch) async {
    final r = await http
        .get(Uri.parse('https://api.getbible.net/v2/${Uri.encodeComponent(apiId)}/$book/$ch.json'))
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final out = <int, String>{};
    for (final row in (j['verses'] as List? ?? const [])) {
      if (row is! Map) continue;
      final n = asInt(row['verse']);
      final t = _strip('${row['text'] ?? ''}');
      if (n > 0 && t.isNotEmpty) out[n] = t;
    }
    return out;
  }

  /// تفسير سعديا (Tafsir Rasag) — أسفار التوراة الخمسة فقط، كما في الموقع.
  static Future<Map<int, String>> _sefaria(int book, int ch) async {
    final b = _sefariaBooks[book];
    if (b == null) return {};
    final r = await http
        .get(Uri.parse('https://www.sefaria.org/api/v3/texts/Tafsir_Rasag%2C_$b.$ch?version=source'))
        .timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final versions = j['versions'] as List? ?? const [];
    final arr = versions.isNotEmpty && versions[0] is Map ? (versions[0]['text'] as List? ?? const []) : const [];
    final out = <int, String>{};
    for (var i = 0; i < arr.length; i++) {
      var t = _strip('${arr[i]}');
      t = t.replaceAllMapped(RegExp('([\\u05d0-\\u05ea])\\u0307'), (m) => '${m[1]}\u05c4');
      if (t.isNotEmpty) out[i + 1] = t;
    }
    return out;
  }

  static Future<Map<int, String>> _ntvmr(String id, int book, int ch) async {
    final meta = _ntvmrDocs[id];
    if (meta == null || book < 40 || book > 66 || !meta.$2.contains(book)) return {};
    final code = _ntvmrBooks[book - 40];
    final key = '${meta.$1}:$code';
    final fut = _ntvCache.putIfAbsent(key, () async {
      final r = await http
          .get(Uri.parse('https://ntvmr.uni-muenster.de/community/api/transcript/export/?docID=${meta.$1}&indexContent=$code'))
          .timeout(const Duration(seconds: 60));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final chapters = <int, Map<int, String>>{};
      for (final block in r.body.split('\$\$\$')) {
        final lines = block.trim().split(RegExp(r'\r?\n'));
        if (lines.isEmpty) continue;
        final m = RegExp(r'(\d+):(\d+)\s*$').firstMatch(lines.first);
        if (m == null) continue;
        final t = _ntvmrText(lines.sublist(1).join('\n'));
        if (t.isNotEmpty) (chapters[(int.tryParse(m[1]!) ?? 0)] ??= {})[(int.tryParse(m[2]!) ?? 0)] = t;
      }
      return chapters;
    });
    try {
      return (await fut)[ch] ?? {};
    } catch (_) {
      _ntvCache.remove(key);
      rethrow;
    }
  }

  /// نص آية من TEI كما في ntvmrText بالموقع: حذف note/gap، اختيار قراءة firsthand/orig من app،
  /// lb/cb/pb مسافات، ثم إزالة باقي الوسوم. تقريب Regexي للمشي الشجري (لا حزمة XML).
  static String _ntvmrText(String xml) {
    var t = xml;
    t = t.replaceAll(RegExp(r'<note\b[^>]*>.*?</note>', dotAll: true), ' ');
    t = t.replaceAll(RegExp(r'<note\b[^>]*/>'), ' ');
    t = t.replaceAll(RegExp(r'<gap\b[^>]*/?>'), ' ');
    t = t.replaceAll(RegExp(r'</gap>'), ' ');
    t = _resolveApp(t);
    t = t.replaceAll(RegExp(r'<lb\b(?![^>]*break="no")[^>]*/?>'), ' ');
    t = t.replaceAll(RegExp(r'<lb\b[^>]*/?>'), '');
    t = t.replaceAll(RegExp(r'<[cp]b\b[^>]*/?>'), ' ');
    t = t.replaceAll(RegExp(r'<[^>]*>'), '');
    t = t
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _resolveApp(String t) {
    final appRe = RegExp(r'<app\b[^>]*>(.*?)</app>', dotAll: true);
    final rdgRe = RegExp(r'<rdg\b([^>]*)>(.*?)</rdg>', dotAll: true);
    while (true) {
      final m = appRe.firstMatch(t);
      if (m == null) return t;
      String chosen = '';
      String? firstNonCorr;
      for (final r in rdgRe.allMatches(m.group(1)!)) {
        final attrs = r.group(1)!;
        if (attrs.contains('hand="firsthand"') || attrs.contains('type="orig"')) {
          chosen = r.group(2)!;
          break;
        }
        if (!attrs.contains('type="corr"') && firstNonCorr == null) firstNonCorr = r.group(2)!;
      }
      if (chosen.isEmpty) chosen = firstNonCorr ?? '';
      t = t.replaceRange(m.start, m.end, chosen);
    }
  }

  /// stripSourceMarkup في الموقع: إزالة الوسوم وفك الكيانات الأساسية وضغط الفراغات.
  static String _strip(String s) {
    var t = s.replaceAll(RegExp(r'<[^>]*>'), '');
    t = t
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&amp;', '&');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
