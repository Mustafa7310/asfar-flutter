import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'qtafsir.g.dart';

/// Quran tafsir, fetched per surah like the page does (spa5k/tafsir_api at a pinned commit, QuranEnc for two books).
class QTafsirRepo {
  Future<Map<int, String>> surah(String slug, int n) async {
    final p = await SharedPreferences.getInstance();
    final key = 'asfar_qtafsir_${slug}_$n';
    var raw = p.getString(key);
    if (raw == null) {
      final url = slug.startsWith('qe:')
          ? 'https://quranenc.com/api/v1/translation/sura/${slug.substring(3)}/$n'
          : 'https://cdn.jsdelivr.net/gh/spa5k/tafsir_api@$qTafsirCommit/tafsir/$slug/$n.json';
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final rows = slug.startsWith('qe:')
          ? [for (final x in j['result'] as List) [x['aya'], x['translation']]]
          : [for (final x in (j is Map ? j['ayahs'] ?? j : j) as List) [x['ayah'], x['text']]];
      raw = jsonEncode(rows);
      await p.setString(key, raw);
    }
    return {for (final r in jsonDecode(raw) as List) int.parse('${r[0]}'): '${r[1] ?? ''}'};
  }

  /// Text for an ayah; when the source groups ayat, falls back to the nearest earlier comment (same as the page).
  Future<(String, int, bool)> ayah(String slug, int s, int a) async {
    final m = await surah(slug, s);
    final t = m[a];
    if (t != null && t.trim().isNotEmpty) return (t, a, false);
    var best = 0;
    for (final k in m.keys) { if (k < a && k > best && m[k]!.trim().isNotEmpty) best = k; }
    return best > 0 ? (m[best]!, best, true) : ('', a, false);
  }
}
