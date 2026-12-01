import 'dart:convert';
import 'dart:io';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'qtafsir.g.dart';

/// Quran tafsir, fetched per surah like the page does (spa5k/tafsir_api at a pinned commit, QuranEnc for two books,
/// OpenITI raw texts verified by SHA-256 for the oi: books).
class QTafsirRepo {
  static final _oiMem = <String, String>{};

  /// Raw OpenITI text for a slug: disk cache, SHA-256 verified before use (the page's oiLoad).
  Future<String> _oiLoad(String slug) async {
    final hit = _oiMem[slug];
    if (hit != null) return hit;
    final o = qTafsirOi[slug];
    if (o == null) throw Exception('unknown OpenITI book $slug');
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/asfar_oi_${slug.replaceAll(':', '_')}.txt');
    String raw;
    if (await f.exists()) {
      raw = await f.readAsString();
    } else {
      final r = await http.get(Uri.parse(o.url)).timeout(const Duration(seconds: 90));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final h = await Sha256().hash(r.bodyBytes);
      final hx = h.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      if (hx != o.sha) throw Exception('فشل التحقق من بصمة الملف، لم يُعرض النص');
      raw = utf8.decode(r.bodyBytes);
      try { await f.writeAsString(raw); } catch (_) {}
    }
    return _oiMem[slug] = raw;
  }

  static final _oiPage = RegExp(r'PageV\S+');
  static final _oiMs = RegExp(r'\bms\d+\b');
  static final _oiH3 = RegExp(r'^### \|\s*', multiLine: true);
  static final _oiH1 = RegExp(r'^# ', multiLine: true);
  static final _oiSp = RegExp(r'[ \t]+');
  static final _oiNl = RegExp(r'\n\s*\n+');

  /// The page's oiClean.
  static String oiClean(String t) => t
      .replaceAll(_oiPage, '')
      .replaceAll(_oiMs, '')
      .replaceAll('~~', '')
      .replaceAll(_oiH3, '')
      .replaceAll(_oiH1, '')
      .replaceAll(_oiSp, ' ')
      .replaceAll(_oiNl, '\n')
      .trim();

  Future<Map<int, String>> _oiSurah(String slug, int n) async {
    final raw = await _oiLoad(slug);
    final by = <int, List<String>>{};
    for (final a in qTafsirOi[slug]!.index) {
      if (a[0] == n) (by[a[1]] ??= []).add(oiClean(raw.substring(a[2], a[3])));
    }
    return {for (final e in by.entries) e.key: e.value.join('\n\n')};
  }
  Future<Map<int, String>> surah(String slug, int n) async {
    final p = await SharedPreferences.getInstance();
    final key = 'asfar_qtafsir_${slug}_$n';
    var raw = p.getString(key);
    if (raw == null) {
      if (slug.startsWith('oi:')) return _oiSurah(slug, n);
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
  /// oi: books never fall back (empty when the ayah has no comment).
  Future<(String, int, bool)> ayah(String slug, int s, int a) async {
    final m = await surah(slug, s);
    final t = m[a];
    if (t != null && t.trim().isNotEmpty) return (t, a, false);
    if (slug.startsWith('oi:')) return ('', a, false);
    var best = 0;
    for (final k in m.keys) { if (k < a && k > best && m[k]!.trim().isNotEmpty) best = k; }
    return best > 0 ? (m[best]!, best, true) : ('', a, false);
  }

  /// How many of the 114 surahs of [slug] are cached on the device.
  Future<int> cachedSurahCount(String slug) async {
    if (slug.startsWith('oi:')) {
      final dir = await getApplicationDocumentsDirectory();
      return await File('${dir.path}/asfar_oi_${slug.replaceAll(':', '_')}.txt').exists() ? 114 : 0;
    }
    final p = await SharedPreferences.getInstance();
    var n = 0;
    for (var s = 1; s <= 114; s++) {
      if (p.containsKey('asfar_qtafsir_${slug}_$s')) n++;
    }
    return n;
  }

  /// Downloads all 114 surahs (the page's full-book download from the downloads tab).
  Future<void> downloadAll(String slug, {void Function(int done)? onProgress, bool Function()? cancelled}) async {
    if (slug.startsWith('oi:')) {
      await _oiLoad(slug);
      onProgress?.call(114);
      return;
    }
    for (var s = 1; s <= 114; s++) {
      if (cancelled?.call() ?? false) return;
      await surah(slug, s);
      onProgress?.call(s);
    }
  }

  /// Removes every cached surah of [slug].
  Future<void> deleteAll(String slug) async {
    if (slug.startsWith('oi:')) {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/asfar_oi_${slug.replaceAll(':', '_')}.txt');
      if (await f.exists()) await f.delete();
      _oiMem.remove(slug);
      return;
    }
    final p = await SharedPreferences.getInstance();
    for (var s = 1; s <= 114; s++) {
      await p.remove('asfar_qtafsir_${slug}_$s');
    }
  }
}
