import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'downloader.dart';

class HadithBook {
  final String id, name, sha;
  const HadithBook(this.id, this.name, this.sha);
}

class Hadith {
  final int n;
  final String text;
  Hadith(this.n, this.text);
}

/// Six books plus Malik from fawazahmed0/hadith-api at the page's pinned commit, SHA-256 checked.
const hadithCommit = 'df57907be35291c91ad6a6691180e22ca9920784';
const hadithBase = 'https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@$hadithCommit/editions/';
const hadithBooks = [
  HadithBook('bukhari', 'صحيح البخاري', 'f887d8724f75fb6e1d5d29342a173af5346ad9b933173c85e6e3cb570063ea33'),
  HadithBook('muslim', 'صحيح مسلم', '2cb296f3455ff8a3da9f6a0ca3de75da675788b2fb446ad316df297838e48217'),
  HadithBook('abudawud', 'سنن أبي داود', '30dd3792ea65abe7fd0be8d568809d4eac04e38cbbd588b9c6055218fe43675f'),
  HadithBook('tirmidhi', 'جامع الترمذي', '22b7ffbbca9beb5d4f108cc0389a3cd16917876b3ceb32993c46e1554afd871b'),
  HadithBook('nasai', 'سنن النسائي', '18294d8da9ec9a735719f26709858ac30657c1122f6a39d179f128bfc59ecb80'),
  HadithBook('ibnmajah', 'سنن ابن ماجه', '495fcccdea5f2d157794d2b1bd1eaa0e0a5ff5aeb6be2d7817de8f25e3b3349c'),
  HadithBook('malik', 'موطأ مالك', '8bcc8001df35cfff1697f792d99d9fa5a865e7d89734ff8a77bd49d12f7465b7'),
];

List<Hadith> _parse(String raw) {
  final j = jsonDecode(raw);
  return [for (final x in j['hadiths'] as List) Hadith(((x['arabicnumber'] ?? x['hadithnumber']) as num).toInt(), x['text'] as String)];
}

class HadithStore {
  static String file(HadithBook b) => 'hadith_${b.id}.json';

  static Future<bool> has(HadithBook b) => Downloader().exists(file(b));

  static Future<void> download(HadithBook b, {Progress? onProgress}) =>
      Downloader().fetch('${hadithBase}ara-${b.id}.min.json', file(b), sha: b.sha, onProgress: onProgress);

  static Future<List<Hadith>> load(HadithBook b) async {
    final dir = await getApplicationSupportDirectory();
    final raw = await File('${dir.path}/downloads/${file(b)}').readAsString();
    return compute(_parse, raw);
  }

  static final _mem = <String, List<Hadith>>{};

  /// The page's online reading (0.11.0): a book opened without downloading is fetched,
  /// SHA-256 checked against the pinned digest, and kept in memory only.
  static Future<List<Hadith>> loadOnline(HadithBook b) async {
    final hit = _mem[b.id];
    if (hit != null) return hit;
    final r = await http.get(Uri.parse('${hadithBase}ara-${b.id}.min.json')).timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    if (sha256.convert(r.bodyBytes).toString() != b.sha) throw Exception('فشل فحص السلامة (sha256)');
    final l = await compute(_parse, utf8.decode(r.bodyBytes));
    return _mem[b.id] = l;
  }
}

final _norm = RegExp('[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
String hadithNorm(String s) => s.replaceAll(_norm, '').replaceAll(RegExp('[إأآٱ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');
