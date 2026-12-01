import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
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
    final l = FontLoader(fam)..addFont(Future.value(ByteData.sublistView(bytes)));
    await l.load();
    _fonts.add(fam);
    return fam;
  }

  static Future<List<RiwayaSurah>> surahs(Riwaya r) async {
    final dir = await getApplicationSupportDirectory();
    final gz = await File('${dir.path}/downloads/riwaya_${r.key}.nested.json.gz').readAsBytes();
    final j = jsonDecode(utf8.decode(gzip.decode(gz)));
    final out = <RiwayaSurah>[];
    for (var i = 1; i <= 114; i++) {
      final su = j['surahs']['$i'];
      final ay = <(int, String)>[];
      (su['ayahs'] as Map).forEach((k, v) {
        ay.add((k == 'basmalah' ? 0 : int.parse(k), (v['words'] as List).map((w) => w['text']).join(' ')));
      });
      out.add(RiwayaSurah(su['name_ar'], ay));
    }
    return out;
  }
}
