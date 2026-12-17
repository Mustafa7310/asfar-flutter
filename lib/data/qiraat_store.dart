import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/log.dart';
import '../core/num_safe.dart';

/// جدول فروق القراءات للروايات العشرين (quranpedia.net qiraat.json.gz) —
/// فروق الكلمات ومن يقرأ بها، وليس نص الرواية كاملاً. يطابق سكربت p96 في الويب.
class QiraatWordVar {
  final String text;
  final List<int> rawiIds;
  const QiraatWordVar(this.text, this.rawiIds);
}

class QiraatWord {
  final String word;
  final List<QiraatWordVar> variants;
  const QiraatWord(this.word, this.variants);
}

class QiraatData {
  final String version;
  final int ayat;
  final int words;
  final Map<String, String> rawis; // id -> "الراوي عن القارئ"
  final Map<String, List<QiraatWord>> rows; // "s:a" -> words

  const QiraatData({required this.version, required this.ayat, required this.words, required this.rawis, required this.rows});

  List<QiraatWord>? at(int s, int a) => rows['$s:$a'];

  Map<String, dynamic> toJson() => {
        'version': version,
        'ayat': ayat,
        'words': words,
        'rawis': rawis,
        'rows': rows.map((k, v) => MapEntry(
            k,
            v
                .map((w) => [
                      w.word,
                      w.variants.map((x) => [x.text, x.rawiIds]).toList(),
                    ])
                .toList())),
      };

  factory QiraatData.fromJson(Map<String, dynamic> j) {
    final rows = <String, List<QiraatWord>>{};
    (j['rows'] as Map).forEach((k, v) {
      rows[k as String] = (v as List)
          .map((w) => QiraatWord(
                w[0] as String,
                (w[1] as List).map((x) => QiraatWordVar(x[0] as String, (x[1] as List).map((i) => asInt(i)).toList())).toList(),
              ))
          .toList();
    });
    return QiraatData(
      version: j['version'] as String? ?? '',
      ayat: j['ayat'] as int? ?? 0,
      words: j['words'] as int? ?? 0,
      rawis: (j['rawis'] as Map).map((k, v) => MapEntry(k as String, v as String)),
      rows: rows,
    );
  }
}

/// معالجة ملف quranpedia الخام إلى بنية الجدول، مع فحوص الويب نفسها.
Map<String, dynamic> _processRaw(String body) {
  final j = jsonDecode(body);
  final rows = j?['data'];
  if (rows is! List || rows.length < 3000) throw Exception('بنية الملف غير متوقعة');
  final rawis = <String, String>{};
  final out = <String, dynamic>{};
  var words = 0;
  for (final x in rows) {
    final s = x['surah'], a = x['ayah'];
    if (s is! int || s < 1 || s > 114 || a is! int || a < 1 || x['qiraat'] is! List) throw Exception('سجل غير صالح');
    out['$s:$a'] = (x['qiraat'] as List).map((w) {
      words++;
      return [
        (w['ayah_word'] ?? '').toString(),
        (w['qiraat'] as List? ?? const []).map((v) {
          final ids = <int>[];
          for (final rw in (v['rewayat'] as List? ?? const [])) {
            final rawi = rw['rawi'];
            final id = rawi?['id'];
            if (id == null) continue;
            rawis['$id'] = '${rawi['name'] ?? ''} عن ${rawi['qiraa']?['short_name'] ?? ''}';
            ids.add(asInt(id));
          }
          return [(v['qiraa_text'] ?? '').toString(), ids];
        }).toList(),
      ];
    }).toList();
  }
  if (words < 5000) throw Exception('عدد الكلمات $words أقل من المتوقع');
  return {'version': (j['license']?['version'] ?? '').toString(), 'rawis': rawis, 'rows': out, 'words': words, 'ayat': rows.length};
}

class QiraatStore {
  static const url = 'https://quranpedia.net/dumps/qiraat.json.gz';

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/qiraat_variants.json');

  static Future<QiraatData?> load() async {
    try {
      final f = await _file();
      if (!f.existsSync()) return null;
      return QiraatData.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// ينزّل الجدول ويفك ضغطه ويتحقق منه ثم يحفظه. يرمي Exception برسالة عربية عند الفشل.
  static Future<QiraatData> download() async {
    final r = await http.get(Uri.parse(url)).timeout(const Duration(minutes: 3));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final body = utf8.decode(GZipCodec().decode(r.bodyBytes));
    final rec = await compute(_processRaw, body);
    final data = QiraatData.fromJson(rec);
    await (await _file()).writeAsString(jsonEncode(data.toJson()));
    return data;
  }

  static Future<void> delete() async {
    try {
      final f = await _file();
      if (f.existsSync()) await f.delete();
    } catch (e) { quietCatch(e); }
  }
}
