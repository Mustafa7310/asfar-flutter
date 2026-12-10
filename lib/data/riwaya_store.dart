import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'riwayat.g.dart';

class RiwayaSurah {
  final String name;
  final List<(int, String)> ayahs; // number 0 = basmalah
  RiwayaSurah(this.name, this.ayahs);
}

/// Reads a riwaya downloaded in Downloads (same file layout as the page: nested.json.gz + font).
class RiwayaStore {
  static Future<List<Riwaya>> downloaded() async {
    final dir = await getApplicationSupportDirectory();
    final out = <Riwaya>[];
    for (final r in riwayat) {
      if (await File('${dir.path}/downloads/riwaya_${r.key}.nested.json.gz').exists() &&
          (r.font.isEmpty || await File('${dir.path}/downloads/${r.font}').exists())) {
        out.add(r);
      }
    }
    return out;
  }

  static final _fonts = <String>{};

  /// Registers the riwaya font once and returns its family name.
  static Future<String> loadFont(Riwaya r) async {
    final fam = 'riwaya_${r.key}';
    if (_fonts.contains(fam)) return fam;
    final dir = await getApplicationSupportDirectory();
    // Qunbul has no font file on quran-ws; the page embeds it, the app bundles it and the download step copies it here.
    final fname = r.font.isEmpty ? 'qunbul_font.ttf' : r.font;
    final bytes = await File('${dir.path}/downloads/$fname').readAsBytes();
    return _register(fam, bytes);
  }

  static Future<String> _register(String fam, Uint8List bytes) async {
    final l = FontLoader(fam)..addFont(Future.value(ByteData.sublistView(bytes)));
    await l.load();
    _fonts.add(fam);
    return fam;
  }

  static final _mem = <String, List<RiwayaSurah>>{};

  /// Online reading (0.11.0): quran-ws file and font (or the quranpedia dump for Qunbul) are fetched into memory only,
  /// checked against the pinned SHA-256 (Qunbul: ayah count plus the bundled font's SHA), nothing is saved.
  static Future<(String, List<RiwayaSurah>)> online(Riwaya r) async {
    final fam = 'riwaya_${r.key}';
    final c = _mem[r.key];
    if (c != null && _fonts.contains(fam)) return (fam, c);
    Map j;
    Uint8List fontBytes;
    if (r.sha.isEmpty) {
      final resp = await http.get(Uri.parse('https://quranpedia.net/dumps/mushafs-8.json.gz')).timeout(const Duration(seconds: 90));
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      final d = jsonDecode(utf8.decode(gzip.decode(resp.bodyBytes)));
      final su = d['data']?['surahs'];
      if (su is! List || su.length != 114) throw Exception('بنية الملف غير متوقعة');
      var total = 0;
      final surahs = <String, dynamic>{};
      for (var i = 0; i < 114; i++) {
        final x = su[i] as Map;
        final ayahs = <String, dynamic>{};
        for (final y in (x['ayahs'] as List)) {
          ayahs['${y['number']}'] = {'words': [{'text': '${y['text']}'}]};
          total++;
        }
        surahs['${i + 1}'] = {'name_ar': '${x['name']}'.replaceFirst('سورة ', ''), 'ayahs': ayahs};
      }
      if (total != r.ayat) throw Exception('عدد الآيات لا يطابق المتوقع');
      j = {'surahs': surahs};
      final fb = await rootBundle.load('assets/fonts/qunbul.ttf');
      fontBytes = fb.buffer.asUint8List();
      if (sha256.convert(fontBytes).toString() != r.fontSha) throw Exception('فشل التحقق من بصمة الخط');
    } else {
      final base = 'https://raw.githubusercontent.com/quran-ws/quran-text/$riwayaCommit/data/';
      final g = await http.get(Uri.parse('${base}mushaf/${r.key}.nested.json.gz')).timeout(const Duration(seconds: 60));
      if (g.statusCode != 200) throw Exception('HTTP ${g.statusCode}');
      if (sha256.convert(g.bodyBytes).toString() != r.sha) throw Exception('فشل فحص السلامة (sha256)');
      j = jsonDecode(utf8.decode(gzip.decode(g.bodyBytes)));
      final f = await http.get(Uri.parse('${base}fonts/${r.font}')).timeout(const Duration(seconds: 60));
      if (f.statusCode != 200) throw Exception('HTTP ${f.statusCode}');
      if (sha256.convert(f.bodyBytes).toString() != r.fontSha) throw Exception('فشل التحقق من بصمة الخط');
      fontBytes = f.bodyBytes;
    }
    final out = _parse(j);
    await _register(fam, fontBytes);
    _mem[r.key] = out;
    return (fam, out);
  }

  /// Saved copy when the riwaya is downloaded, otherwise read online.
  static Future<(String, List<RiwayaSurah>)> open(Riwaya r) async {
    if ((await downloaded()).any((x) => x.key == r.key)) return (await loadFont(r), await surahs(r));
    return online(r);
  }

  static Future<List<RiwayaSurah>> surahs(Riwaya r) async {
    final dir = await getApplicationSupportDirectory();
    final gz = await File('${dir.path}/downloads/riwaya_${r.key}.nested.json.gz').readAsBytes();
    return _parse(jsonDecode(utf8.decode(gzip.decode(gz))));
  }

  static List<RiwayaSurah> _parse(Map j) {
    final out = <RiwayaSurah>[];
    for (var i = 1; i <= 114; i++) {
      final su = j['surahs']['$i'];
      final ay = <(int, String)>[];
      (su['ayahs'] as Map).forEach((k, v) {
        ay.add((k == 'basmalah' ? 0 : (int.tryParse(k) ?? 0), (v['words'] as List).map((w) => w['text']).join(' ')));
      });
      out.add(RiwayaSurah(su['name_ar'], ay));
    }
    return out;
  }
}
