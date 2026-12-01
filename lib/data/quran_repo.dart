import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class Surah {
  final int number;
  final String name;
  final int ayahCount;
  Surah(this.number, this.name, this.ayahCount);
}

/// Quran text source used by the page (0.10.8): api.alquran.cloud, edition quran-uthmani (Hafs).
class QuranRepo {
  static const _base = 'https://api.alquran.cloud/v1';

  Future<List<Surah>> surahs() async {
    final p = await SharedPreferences.getInstance();
    var raw = p.getString('asfar_quran_surahs_v1');
    if (raw == null) {
      final r = await http.get(Uri.parse('$_base/surah')).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) throw Exception('surah list ${r.statusCode}');
      raw = utf8.decode(r.bodyBytes);
      await p.setString('asfar_quran_surahs_v1', raw);
    }
    final d = jsonDecode(raw)['data'] as List;
    return [for (final s in d) Surah(s['number'], s['name'], s['numberOfAyahs'])];
  }

  Future<List<String>> ayahs(int surah) async {
    final p = await SharedPreferences.getInstance();
    final key = 'asfar_quran_hafs_$surah';
    var raw = p.getString(key);
    if (raw == null) {
      final r = await http.get(Uri.parse('$_base/surah/$surah/quran-uthmani')).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) throw Exception('surah $surah ${r.statusCode}');
      raw = utf8.decode(r.bodyBytes);
      await p.setString(key, raw);
    }
    final a = jsonDecode(raw)['data']['ayahs'] as List;
    return [for (final x in a) x['text'] as String];
  }
}

String arabicDigits(int n) => n.toString().split('').map((c) => String.fromCharCode(0x0660 + int.parse(c))).join();

final _tashkeel = RegExp('[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u08D3-\u08FF]');
String stripTashkeel(String s) => s.replaceAll(_tashkeel, '');
