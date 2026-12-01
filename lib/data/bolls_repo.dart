import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// bolls.life text source the page uses for SVD (Van Dyck) and other translations (VERSIONS source "bolls").
/// Book ids are the page's 1..66, same as ctx.BOOKS. Chapters are cached per chapter.
class BollsRepo {
  static const base = 'https://bolls.life/get-text';

  /// Version id as the page names it, e.g. SVD, KJV.
  Future<Map<int, String>> chapter(String version, int book, int chapter) async {
    final p = await SharedPreferences.getInstance();
    final key = 'asfar_bolls_${version}_${book}_$chapter';
    var raw = p.getString(key);
    if (raw == null) {
      final r = await http.get(Uri.parse('$base/$version/$book/$chapter/')).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      raw = utf8.decode(r.bodyBytes);
      final map = parse(raw);
      if (map.isEmpty) throw Exception('empty');
      await p.setString(key, raw);
      return map;
    }
    return parse(raw);
  }

  static final _drop = RegExp(r'<(S|sup|h[1-6]|style|script)\b[^>]*>.*?</\1>', caseSensitive: false, dotAll: true);
  static final _tag = RegExp(r'<[^>]+>');
  static final _boiler = RegExp(r'(biblica\s*,?\s*inc|international\s+version|new\s+international\s+version|all\s+rights\s+reserved|used\s+by\s+permission|copyright|ترخيص|حقوق\s+النشر|جميع\s+الحقوق\s+محفوظة)', caseSensitive: false);

  /// Port of the page's cleanBollsHtml: drop Strong's tags and headings, strip markup, collapse spaces, skip licence blurbs.
  static String clean(String html) {
    var t = html.replaceAll(_drop, ' ').replaceAll(_tag, '');
    t = t.replaceAll('&nbsp;', ' ').replaceAll('&amp;', '&').replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&#39;', "'");
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length > 100 && _boiler.hasMatch(t)) return '';
    return t;
  }

  static Map<int, String> parse(String raw) {
    final out = <int, String>{};
    final a = jsonDecode(raw);
    if (a is List) {
      for (final row in a) {
        if (row is Map && ((row['verse'] as num?) ?? 0) > 0) {
          final t = clean((row['text'] ?? '').toString());
          if (t.isNotEmpty) out[(row['verse'] as num).toInt()] = t;
        }
      }
    }
    return out;
  }
}
