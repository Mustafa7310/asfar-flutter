import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'downloader.dart';
import 'hadith_arsec.g.dart';
import '../core/num_safe.dart';

class HadithBook {
  final String id, name, sha, url; // url empty = fawazahmed0 JSON; otherwise an OpenITI markdown file
  const HadithBook(this.id, this.name, this.sha, [this.url = '']);
  bool get openiti => url.isNotEmpty;
}

class Hadith {
  final int n;
  final String text;
  final List<(String, String)> g; // (grader name, grade) as in the source
  final String? k, c; // section (كتاب) and chapter (باب) numbers
  const Hadith(this.n, this.text, [this.g = const [], this.k, this.c]);
}

/// One loaded book: section (كتاب) names, chapter (باب) names per section, and the hadiths.
class HadithData {
  final Map<String, String> sections;
  final Map<String, List<(String, String)>> chaps;
  final List<Hadith> h;
  const HadithData(this.sections, this.chaps, this.h);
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

/// Section label like the page: Arabic name from ARSEC first, then the source's own name.
String hadithSectionLabel(HadithBook b, String k, Map<String, String> sections) => hadithArsec[b.id]?[k] ?? sections[k] ?? '';

String _oiClean(String x) => x.replaceAll(RegExp(r'PageV\S+'), '').replaceAll(RegExp(r'\bms\d+\b'), '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// fawazahmed0 JSON: metadata.sections + per-hadith reference {book, hadith}; grades kept as in the source.
HadithData _parseJson(String raw) {
  final j = jsonDecode(raw);
  final md = j['metadata'];
  final sections = <String, String>{};
  if (md is Map && md['sections'] is Map) {
    (md['sections'] as Map).forEach((k, v) {
      if ('$v'.trim().isNotEmpty) sections['$k'] = '$v';
    });
  }
  final h = <Hadith>[];
  for (final x in j['hadiths'] as List) {
    final ref = x['reference'];
    String? k, c;
    if (ref is Map) {
      if (ref['book'] != null) k = '${ref['book']}';
      if (ref['chap'] != null) c = '${ref['chap']}';
    }
    final g = <(String, String)>[
      for (final y in (x['grades'] as List? ?? const []))
        if (y is Map) ('${y['name'] ?? ''}', '${y['grade'] ?? ''}'),
    ];
    // `hadithnumber` رقم صحيح في كل الكتب؛ و`arabicnumber` في صحيح مسلم نص
    // مرجعي مثل "8.01" (٧٢١٩ حديثًا) أو غائب، فلا يصلح معرّفًا رقميًا.
    h.add(Hadith(asInt(x['hadithnumber'] ?? x['arabicnumber']), '${x['text'] ?? ''}', g, k, c));
  }
  return HadithData(sections, {}, h);
}

/// مدخل الاختبار: نفس مسار التحليل الذي يقرأ به التطبيق ملفات الأحاديث.
@visibleForTesting
HadithData parseHadithJsonForTest(String raw) => _parseJson(raw);

/// Port of the page's parseOI (0.11.0): books (كتاب) and chapters (باب) from OpenITI headings,
/// paragraphs that start with the running hadith number.
HadithData parseOpenITI(String text, bool ahmad) {
  final hi = text.indexOf('#META#Header#End#');
  final body = text.substring(hi < 0 ? 0 : hi + 17);
  final j = ahmad ? 100 : 3;
  final rx = ahmad ? RegExp(r'^# (\d{1,6}) - ') : RegExp(r'^# (?:\| )?\(? ?(\d{1,6}) ');
  final sections = <String, String>{if (!ahmad) '0': 'المقدمة'};
  final chaps = <String, List<(String, String)>>{};
  final out = <Hadith>[];
  var last = 0, nb = 0, nc = 0;
  String? book = ahmad ? null : '0';
  var chap = '';
  int? curN;
  List<String>? curP;
  String? curK, curC;
  String? hb;
  void flush() {
    if (curN != null) out.add(Hadith(curN!, _oiClean(curP!.join(' ')), const [], curK, curC));
    curN = null; curP = null;
  }

  void addBook(String name) {
    book = '${++nb}';
    sections[book!] = _oiClean(name);
    chap = '';
  }

  void addChap(String name) {
    if (book == null) return;
    chap = '${++nc}';
    (chaps[book!] ??= []).add((chap, _oiClean(name)));
  }

  final endRx = RegExp(r'\)\s*$');
  void endHead() {
    final x = _oiClean(hb!.replaceAll(endRx, ''));
    hb = null;
    if (RegExp(r'^(?:من |ومن )?كتاب ').hasMatch(x)) {
      addBook(x.replaceAll(RegExp(r'^(?:من |ومن )'), ''));
    } else {
      addChap(x);
    }
  }

  for (final line in body.split('\n')) {
    if (hb != null) {
      if (line.startsWith('~~')) {
        hb = '$hb ${line.substring(2)}';
        if (endRx.hasMatch(hb!)) endHead();
        continue;
      }
      endHead();
    }
    if (!ahmad) {
      final m = RegExp(r'^# \| 1 \( (\d+) (.*)$').firstMatch(line);
      if (m != null) {
        flush();
        hb = m.group(2);
        if (endRx.hasMatch(hb ?? '')) endHead();
        continue;
      }
    } else {
      final m = RegExp(r'^### (\|+) (.*)$').firstMatch(line);
      if (m != null) {
        flush();
        if (m.group(1)!.length == 1) addBook(m.group(2)!);
        else if (m.group(1)!.length == 2) addChap(m.group(2)!);
        continue;
      }
    }
    final m = rx.firstMatch(line);
    if (m != null) {
      final n = (int.tryParse(m.group(1)!) ?? 0);
      if (n - last > 0 && n - last <= j) {
        flush();
        curN = n; curP = [line.replaceFirst(rx, '')]; curK = book; curC = chap; last = n;
        continue;
      }
    }
    if (curN != null && (line.startsWith('~~') || line.startsWith('# '))) curP!.add(line.substring(2));
  }
  flush();
  return HadithData(sections, chaps, out);
}

HadithData _parseAny(List<String> a) => a[0] == '1' ? parseOpenITI(a[1], a[2] == 'ahmad') : _parseJson(a[1]);

class HadithStore {
  static String file(HadithBook b) => b.openiti ? 'hadith_${b.id}.md' : 'hadith_${b.id}.json';
  static String _url(HadithBook b) => b.openiti ? b.url : '${hadithBase}ara-${b.id}.min.json';

  static Future<bool> has(HadithBook b) => Downloader().exists(file(b));

  static Future<void> download(HadithBook b, {Progress? onProgress}) =>
      Downloader().fetch(_url(b), file(b), sha: b.sha, onProgress: onProgress);

  static Future<HadithData> load(HadithBook b) async {
    final dir = await getApplicationSupportDirectory();
    final raw = await File('${dir.path}/downloads/${file(b)}').readAsString();
    return compute(_parseAny, [b.openiti ? '1' : '0', raw, b.id]);
  }

  static final _mem = <String, HadithData>{};

  /// Online reading (0.11.0): the book is fetched into memory only, checked against the pinned SHA-256, nothing is saved.
  static Future<HadithData> loadOnline(HadithBook b) async {
    final c = _mem[b.id];
    if (c != null) return c;
    final r = await http.get(Uri.parse(_url(b))).timeout(const Duration(seconds: 90));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    if (sha256.convert(r.bodyBytes).toString() != b.sha) throw Exception('فشل فحص السلامة (sha256)، لم يتم الحفظ');
    final l = await compute(_parseAny, [b.openiti ? '1' : '0', utf8.decode(r.bodyBytes), b.id]);
    return _mem[b.id] = l;
  }
  static Future<void> delete(HadithBook b) => Downloader().delete(file(b));

}

final _norm = RegExp('[ً-ٰٟۖ-ۭـ]');
String hadithNorm(String s) => s.replaceAll(_norm, '').replaceAll(RegExp('[إأآٱ]'), 'ا').replaceAll('ى', 'ي').replaceAll('ة', 'ه');
