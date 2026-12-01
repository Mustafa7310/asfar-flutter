import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'downloader.dart';

class HadithBook {
  final String id, name, sha, url; // url empty = fawazahmed0 JSON; otherwise an OpenITI markdown file
  const HadithBook(this.id, this.name, this.sha, [this.url = '']);
  bool get openiti => url.isNotEmpty;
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
  // OpenITI (CC BY-NC-SA 4.0), pinned commits, same files and SHA-256 as the page (0.11.0).
  HadithBook('darimi', 'سنن الدارمي', '9018a1a6cb4301d4e085c0f35a248cc0e0b4d88b4deed8ab2ee92995a5c8b248',
      'https://raw.githubusercontent.com/OpenITI/0275AH/44e1c36738a2bf5c14dafa232a6ae1891e6171cd/data/0255CabdAllahDarimi/0255CabdAllahDarimi.Sunan/0255CabdAllahDarimi.Sunan.JK000842-ara1'),
  HadithBook('ahmad', 'مسند الإمام أحمد', '00ee0f74327d83af587153983d04ad45367fea42338566c82e871df30c2ceaa6',
      'https://raw.githubusercontent.com/OpenITI/0250AH/0cc00c0646c81988c75a3815fe6d9a5fa65ce592/data/0241IbnHanbal/0241IbnHanbal.Musnad/0241IbnHanbal.Musnad.Shamela0025794-ara1.mARkdown'),
];

/// Display group like the page: the six books, then the other three of the nine.
String hadithGroup(HadithBook b) => hadithBooks.indexOf(b) < 6 ? 'الكتب الستة' : 'كتب أخرى من الكتب التسعة';
const hadithSizes = {'bukhari': '≈٩ م.ب', 'muslim': '≈٨ م.ب', 'abudawud': '≈٧ م.ب', 'tirmidhi': '≈٧ م.ب', 'nasai': '≈٧ م.ب', 'ibnmajah': '≈٥ م.ب', 'malik': '≈٢ م.ب', 'darimi': '≈١٫٥ م.ب', 'ahmad': '≈١٦ م.ب'};
const hadithAuthors = {
  'bukhari': 'محمد بن إسماعيل البخاري', 'muslim': 'مسلم بن الحجاج', 'abudawud': 'أبو داود السجستاني', 'tirmidhi': 'أبو عيسى الترمذي',
  'nasai': 'أحمد بن شعيب النسائي', 'ibnmajah': 'ابن ماجه القزويني', 'malik': 'مالك بن أنس (رواية يحيى الليثي)', 'darimi': 'عبد الله بن عبد الرحمن الدارمي', 'ahmad': 'أحمد بن حنبل',
};

List<Hadith> _parseAny(List<String> a) => a[0] == '1' ? parseOpenITI(a[1], a[2] == 'ahmad') : _parse(a[1]);

/// Port of the page's parseOI: paragraphs that start with the running hadith number.
List<Hadith> parseOpenITI(String text, bool ahmad) {
  final hi = text.indexOf('#META#Header#End#');
  final body = text.substring(hi < 0 ? 0 : hi + 17);
  final j = ahmad ? 100 : 3;
  final rx = ahmad ? RegExp(r'^# (\d{1,6}) - ') : RegExp(r'^# (?:\| )?\(? ?(\d{1,6}) ');
  String clean(String x) => x.replaceAll(RegExp(r'PageV\S+'), '').replaceAll(RegExp(r'\bms\d+\b'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  final out = <Hadith>[];
  var last = 0;
  int? curN;
  List<String>? curP;
  String? hb;
  void flush() {
    if (curN != null) out.add(Hadith(curN!, clean(curP!.join(' '))));
    curN = null; curP = null;
  }
  final endRx = RegExp(r'\)\s*$');
  for (final line in body.split('\n')) {
    if (hb != null) {
      if (line.startsWith('~~')) {
        hb = '$hb ${line.substring(2)}';
        if (endRx.hasMatch(hb)) hb = null;
        continue;
      }
      hb = null;
    }
    if (!ahmad) {
      final m = RegExp(r'^# \| 1 \( (\d+) (.*)$').firstMatch(line);
      if (m != null) { flush(); hb = m.group(2); if (endRx.hasMatch(hb ?? '')) hb = null; continue; }
    } else {
      if (RegExp(r'^### (\|+) (.*)$').hasMatch(line)) { flush(); continue; }
    }
    final m = rx.firstMatch(line);
    if (m != null) {
      final n = int.parse(m.group(1)!);
      if (n - last > 0 && n - last <= j) {
        flush();
        curN = n; curP = [line.replaceFirst(rx, '')]; last = n;
        continue;
      }
    }
    if (curN != null && (line.startsWith('~~') || line.startsWith('# '))) curP!.add(line.substring(2));
  }
  flush();
  return out;
}

List<Hadith> _parse(String raw) {
  final j = jsonDecode(raw);
  return [for (final x in j['hadiths'] as List) Hadith(((x['arabicnumber'] ?? x['hadithnumber']) as num).toInt(), x['text'] as String)];
}

class HadithStore {
  static String file(HadithBook b) => b.openiti ? 'hadith_${b.id}.md' : 'hadith_${b.id}.json';
  static String _url(HadithBook b) => b.openiti ? b.url : '${hadithBase}ara-${b.id}.min.json';

  static Future<bool> has(HadithBook b) => Downloader().exists(file(b));

  static Future<void> download(HadithBook b, {Progress? onProgress}) =>
      Downloader().fetch(_url(b), file(b), sha: b.sha, onProgress: onProgress);

  static Future<List<Hadith>> load(HadithBook b) async {
    final dir = await getApplicationSupportDirectory();
    final raw = await File('${dir.path}/downloads/${file(b)}').readAsString();
    return compute(_parseAny, [b.openiti ? '1' : '0', raw, b.id]);
  }

  /// Online reading (0.11.0): the book is fetched into memory only, checked against the pinned SHA-256, nothing is saved.
  static final _mem = <String, List<Hadith>>{};
  static Future<List<Hadith>> loadOnline(HadithBook b) async {
    final c = _mem[b.id];
    if (c != null) return c;
    final r = await http.get(Uri.parse(_url(b))).timeout(const Duration(seconds: 90));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    if (sha256.convert(r.bodyBytes).toString() != b.sha) throw Exception('فشل فحص السلامة (sha256)، لم يتم الحفظ');
    final l = await compute(_parseAny, [b.openiti ? '1' : '0', utf8.decode(r.bodyBytes), b.id]);
    return _mem[b.id] = l;
  }
}

final _norm = RegExp('[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
String hadithNorm(String s) => s.replaceAll(_norm, '').replaceAll(RegExp('[إأآٱ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');
