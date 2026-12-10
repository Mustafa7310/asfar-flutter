import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:path_provider/path_provider.dart';
import 'analysis_catalog.g.dart';
import 'analysis_store.dart';
import 'ling_online.dart';

/// One word of the interlinear. OT: [orig, translit, gloss, strong, morph, root]. NT adds editions + variants.
class OrigWord {
  final String orig, translit, gloss, strong, morph, root, editions, variants;
  final bool nt;
  const OrigWord(this.orig, this.translit, this.gloss, this.strong, this.morph, this.root, this.editions, this.variants, this.nt);

  static final _strongRe = RegExp(r'[HG]\d{4}[A-Za-z]?');
  String get strongId => nt ? (_strongRe.firstMatch(strong)?.group(0) ?? '') : (_strongRe.firstMatch(strong.split('/').last)?.group(0) ?? '');
  String get base => strongId.length >= 5 ? strongId.substring(0, 5) : strongId;
  String get rootId => nt || root.isEmpty ? '' : (RegExp(r'H\d{4}').firstMatch(root.split('+').first.replaceAll(RegExp(r'[{}]'), ''))?.group(0) ?? '');
}

class LexEntry {
  final String lemma, translit, morph, gloss, def;
  const LexEntry(this.lemma, this.translit, this.morph, this.gloss, this.def);
}

const bookCodes = [
  'Gen','Exo','Lev','Num','Deu','Jos','Jdg','Rut','1Sa','2Sa','1Ki','2Ki','1Ch','2Ch','Ezr','Neh','Est','Job','Psa','Pro','Ecc','Sng','Isa','Jer','Lam','Ezk','Dan','Hos',
  'Jol','Amo','Oba','Jon','Mic','Nam','Hab','Zep','Hag','Zec','Mal','Mat','Mrk','Luk','Jhn','Act','Rom','1Co','2Co','Gal','Eph','Php','Col','1Th','2Th','1Ti','2Ti','Tit','Phm','Heb','Jas','1Pe','2Pe','1Jn','2Jn','3Jn','Jud','Rev',
];
const bookNamesAr = [
  'التكوين','الخروج','اللاويين','العدد','التثنية','يشوع','القضاة','راعوث','صموئيل الأول','صموئيل الثاني','الملوك الأول','الملوك الثاني','أخبار الأيام الأول','أخبار الأيام الثاني','عزرا','نحميا','أستير','أيوب','المزامير','الأمثال','الجامعة','نشيد الأنشاد','إشعياء','إرميا','مراثي إرميا','حزقيال','دانيال','هوشع',
  'يوئيل','عاموس','عوبديا','يونان','ميخا','ناحوم','حبقوق','صفنيا','حجي','زكريا','ملاخي','متى','مرقس','لوقا','يوحنا','أعمال الرسل','رومية','كورنثوس الأولى','كورنثوس الثانية','غلاطية','أفسس','فيلبي','كولوسي','تسالونيكي الأولى','تسالونيكي الثانية','تيموثاوس الأولى','تيموثاوس الثانية','تيطس','فليمون','العبرانيين','يعقوب','بطرس الأولى','بطرس الثانية','يوحنا الأولى','يوحنا الثانية','يوحنا الثالثة','يهوذا','الرؤيا',
];
const bookChapters = [
  50,40,27,36,34,24,21,4,31,24,22,25,29,36,10,13,10,42,150,31,12,8,66,52,5,48,12,14,
  3,9,1,4,7,3,3,3,2,14,4,28,16,24,21,28,16,16,13,6,6,4,4,5,3,6,4,3,1,13,5,5,3,5,1,1,1,22,
];

bool isNt(String code) => bookCodes.indexOf(code) >= 39;

// Catalogue order of files: TAHOT = Gen-Deu, Isa-Mal, Job-Sng, Jos-Est; TAGNT = Act-Rev, Mat-Jhn.
// Index remap so _fileFor can use book order above.
AnalysisFile _fileForBook(String code) {
  final i = bookCodes.indexOf(code);
  final hp = analysisPacks.firstWhere((p) => p.id == 'hebrew-positions', orElse: () => analysisPacks.first).files;
  final gp = analysisPacks.firstWhere((p) => p.id == 'greek-positions', orElse: () => analysisPacks.first).files;
  if (i < 0) throw ArgumentError(code);
  if (i < 5) return hp[0];
  if (i < 17) return hp[3];
  if (i < 22) return hp[2];
  if (i < 39) return hp[1];
  if (i < 43) return gp[1];
  return gp[0];
}

final _lineRe = RegExp(r'^([0-9A-Za-z]{3})\.(\d+)\.(\d+)#\d+=');

OrigWord? parseOrigLine(String line, bool nt) {
  final f = line.split('\t');
  if (nt) {
    final g = RegExp(r'^(\S+?)\s*\((.*)\)\s*$').firstMatch(f.length > 1 ? f[1] : '');
    final ds = (f.length > 3 ? f[3] : '').split('=');
    final lem = (f.length > 4 ? f[4] : '').split('=');
    String at(int i) => i < f.length ? f[i] : '';
    return OrigWord(g != null ? g.group(1)! : at(1), g != null ? g.group(2)! : '', at(2), ds[0], ds.length > 1 ? ds[1] : '', lem[0], at(5), '${at(6)} ${at(7)}'.trim(), true);
  }
  String at(int i) => i < f.length ? f[i] : '';
  return OrigWord(at(1), at(2), at(3), at(4).replaceAll(RegExp(r'[{}]'), ''), at(5), at(8), '', '', false);
}

class OriginalLang {
  static Map<String, LexEntry>? _lex;
  static final _chapterCache = <String, Map<int, List<OrigWord>>>{};

  static Future<bool> ready() async {
    final dl = await getApplicationSupportDirectory();
    for (final f in [..._allText()]) {
      if (!await File('${dl.path}/downloads/${analysisFileName(f)}').exists()) return false;
    }
    return true;
  }

  static List<AnalysisFile> _allText() => originalPackFiles();

  static Future<File> _file(AnalysisFile f) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/downloads/${analysisFileName(f)}');
  }

  /// Words of one chapter, by verse number. Streams the file and stops after the chapter.
  static Future<Map<int, List<OrigWord>>> chapter(String code, int ch) async {
    final key = '$code.$ch';
    final hit = _chapterCache[key];
    if (hit != null) return hit;
    final file = await _file(_fileForBook(code));
    if (!await file.exists()) {
      final on = await _chapterOnline(code, ch);
      if (_chapterCache.length > 6) _chapterCache.remove(_chapterCache.keys.first);
      return _chapterCache[key] = on;
    }
    final nt = isNt(code);
    final out = <int, List<OrigWord>>{};
    final prefix = '$code.$ch.';
    var seen = false;
    await for (final line in file.openRead().transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.startsWith(prefix)) {
        final m = _lineRe.firstMatch(line);
        if (m == null) continue;
        seen = true;
        final w = parseOrigLine(line, nt);
        if (w != null) (out[(int.tryParse(m.group(3)!) ?? 0)] ??= []).add(w);
      } else if (seen && _lineRe.hasMatch(line)) {
        break; // past the chapter; verses are in order
      }
    }
    if (_chapterCache.length > 6) _chapterCache.remove(_chapterCache.keys.first);
    return _chapterCache[key] = out;
  }

  /// Greek TBESG + Hebrew TBESH. Keyed by extended Strong's (e.g. H7225G) and by the plain id.
  static Future<Map<String, LexEntry>> lexicon() async {
    final have = _lex;
    if (have != null) return have;
    final lex = <String, LexEntry>{};
    final greek = analysisPacks.firstWhere((p) => p.id == 'greek', orElse: () => analysisPacks.first).files.first;
    for (final f in [greek, tbeshFile]) {
      final file = await _file(f);
      if (!await file.exists()) continue;
      await for (final line in file.openRead().transform(utf8.decoder).transform(const LineSplitter())) {
        final c = line.split('\t');
        if (c.isEmpty || !RegExp(r'^[HG]\d{4}').hasMatch(c[0])) continue;
        String at(int i) => i < c.length ? c[i] : '';
        final d = at(7).replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ').replaceAll(RegExp(r'<[^>]+>'), '');
        final e = LexEntry(at(3), at(4), at(5), at(6), d.length > 700 ? d.substring(0, 700) : d);
        final u = at(2).trim();
        if (u.isNotEmpty) lex.putIfAbsent(u, () => e);
        lex.putIfAbsent(c[0], () => e);
      }
    }
    return _lex = lex;
  }

  static Future<LexEntry?> lookup(String strong) async {
    if (strong.isEmpty) return null;
    final lex = await lexicon();
    final hit = lex[strong] ?? lex[strong.length >= 5 ? strong.substring(0, 5) : strong];
    if (hit != null) return hit;
    return _lookupOnline(strong);
  }

  /// Chapter words read online from the Asfar content shards (web 0.11.0 ling protocol).
  static Future<Map<int, List<OrigWord>>> _chapterOnline(String code, int ch) async {
    final nt = isNt(code);
    final j = await LingOnline.read(nt ? 'greek-positions' : 'hebrew-positions', verse: code);
    final verses = (j as Map?)?['verses'] as Map?;
    if (verses == null) return {};
    final out = <int, List<OrigWord>>{};
    final prefix = '$code.$ch.';
    verses.forEach((k, v) {
      if (k is! String || !k.startsWith(prefix) || v is! List) return;
      final vn = int.tryParse(k.split('.').last) ?? 0;
      for (final e in v) {
        if (e is! List) continue;
        String at(int i) => i < e.length ? '${e[i]}' : '';
        if (nt) {
          final sm = at(2).split('=');
          final lg = at(4).split('=');
          (out[vn] ??= []).add(OrigWord(at(1), '', at(5), sm[0], sm.length > 1 ? sm[1] : '', lg[0], at(3), '', true));
        } else {
          (out[vn] ??= []).add(OrigWord(at(1), '', at(4), at(2).replaceAll(RegExp(r'[{}]'), ''), at(3), '', '', '', false));
        }
      }
    });
    return out;
  }

  /// Lexicon entry read online (Greek TBESG / Hebrew Strong rows), same row shapes as the packs.
  static Future<LexEntry?> _lookupOnline(String strong) async {
    final base = strong.length >= 5 ? strong.substring(0, 5) : strong;
    final greek = strong.startsWith('G');
    final unpadded = base.replaceFirstMapped(RegExp(r'^([HG])0+'), (m) => m[1]!);
    final keys = <String>{'i:$strong', 'i:$base', 'i:$unpadded'}.toList();
    final j = await LingOnline.read(greek ? 'greek' : 'hebrew-strong', keys: keys);
    final rows = (j as Map?)?['rows'] as List?;
    if (rows == null) return null;
    for (final r in rows) {
      if (r is! List || r.isEmpty) continue;
      final c = [for (final x in r) '$x'];
      String at(int i) => i < c.length ? c[i] : '';
      if (greek) {
        if (!RegExp(r'^[HG]\d{4}').hasMatch(at(0))) continue;
        final d = at(7).replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ').replaceAll(RegExp(r'<[^>]+>'), '');
        return LexEntry(at(3), at(4), at(5), at(6), d.length > 700 ? d.substring(0, 700) : d);
      }
      if (!RegExp(r'^H\d+').hasMatch(at(0))) continue;
      return LexEntry(at(1), at(3), '', '', at(2));
    }
    return null;
  }

  /// "code|chapter:verse" of every verse containing the Strong's base. Reads all stored text files in an isolate.
  /// Downloaded pack: scanned from the stored files. Not downloaded: read online from the per-book position shards
  /// (same ling protocol as the web 0.11.0), so counts work without the pack too.
  static Future<List<String>> occurrences(String strong, {void Function(double)? onProgress}) async {
    final base = strong.length >= 5 ? strong.substring(0, 5) : strong;
    if (base.isEmpty) return [];
    if (!await ready()) return _occurrencesOnline(base, onProgress);
    final hebrew = base.startsWith('H');
    final dir = await getApplicationSupportDirectory();
    final pack = analysisPacks.firstWhere((p) => p.id == (hebrew ? 'hebrew-positions' : 'greek-positions'), orElse: () => analysisPacks.first);
    final paths = [for (final f in pack.files) '${dir.path}/downloads/${analysisFileName(f)}'];
    return Isolate.run(() => scanStrong(paths, base, !hebrew));
  }
}

final _occCache = <String, List<String>>{};

Future<List<String>> _occurrencesOnline(String base, void Function(double)? onProgress) async {
  final hit = _occCache[base];
  if (hit != null) return hit;
  final hebrew = base.startsWith('H');
  final id = hebrew ? 'hebrew-positions' : 'greek-positions';
  final codes = [for (var i = 0; i < bookCodes.length; i++) if (isNt(bookCodes[i]) != hebrew) bookCodes[i]];
  final found = <String>{};
  var done = 0, next = 0;
  Future<void> worker() async {
    while (next < codes.length) {
      final code = codes[next++];
      final body = await LingOnline.fetchShardRaw(id, code);
      if (body != null) {
        final part = await Isolate.run(() => scanShardBody(body, base, !hebrew));
        found.addAll(part);
      }
      done++;
      onProgress?.call(done / codes.length);
    }
  }
  await Future.wait([for (var i = 0; i < 4; i++) worker()]);
  final out = sortVerseKeys(found.toList());
  if (_occCache.length > 40) _occCache.remove(_occCache.keys.first);
  return _occCache[base] = out;
}

/// One online position shard ({"verses":{"Gen.1.1":[[ref, word, strong, ...]]}}) -> "code|chapter:verse" of verses holding [base].
List<String> scanShardBody(String body, String base, bool nt) {
  final j = jsonDecode(body);
  final verses = (j is Map ? j['verses'] : null) as Map?;
  if (verses == null) return [];
  final strip = RegExp(r'[A-Za-z]$');
  final out = <String>[];
  verses.forEach((k, v) {
    if (k is! String || v is! List) return;
    final m = RegExp(r'^([0-9A-Za-z]{3})\.(\d+)\.(\d+)$').firstMatch(k);
    if (m == null) return;
    for (final e in v) {
      if (e is! List || e.length < 3) continue;
      var s = '${e[2]}';
      s = nt ? s.split('=').first : s.replaceAll(RegExp(r'[{}]'), '');
      if (s.split(RegExp(r'[\\/]')).any((x) => x.replaceAll(strip, '').replaceAll(RegExp(r'_.*'), '') == base)) {
        out.add('${m.group(1)}|${m.group(2)}:${m.group(3)}');
        break;
      }
    }
  });
  return out;
}

List<String> sortVerseKeys(List<String> order) {
  order.sort((a, b) {
    final ca = bookCodes.indexOf(a.split('|').first), cb = bookCodes.indexOf(b.split('|').first);
    if (ca != cb) return ca.compareTo(cb);
    final ra = a.split('|').last.split(':'), rb = b.split('|').last.split(':');
    final x = (int.tryParse(ra[0]) ?? 0).compareTo((int.tryParse(rb[0]) ?? 0));
    return x != 0 ? x : (int.tryParse(ra[1]) ?? 0).compareTo((int.tryParse(rb[1]) ?? 0));
  });
  return order;
}

List<String> scanStrong(List<String> paths, String base, bool nt) {
  final res = <String>{};
  final order = <String>[];
  final strip = RegExp(r'[A-Za-z]$');
  for (final p in paths) {
    final f = File(p);
    if (!f.existsSync()) continue;
    for (final line in f.readAsLinesSync()) {
      final m = _lineRe.firstMatch(line);
      if (m == null) continue;
      final c = line.split('\t');
      var s = '';
      if (nt) {
        s = (c.length > 3 ? c[3] : '').split('=').first;
      } else {
        s = (c.length > 4 ? c[4] : '').replaceAll(RegExp(r'[{}]'), '');
      }
      final hit = s.split(RegExp(r'[\\/]')).any((x) => x.replaceAll(strip, '').replaceAll(RegExp(r'_.*'), '') == base);
      if (hit) {
        final k = '${m.group(1)}|${m.group(2)}:${m.group(3)}';
        if (res.add(k)) order.add(k);
      }
    }
  }
  order.sort((a, b) {
    final ca = bookCodes.indexOf(a.split('|').first), cb = bookCodes.indexOf(b.split('|').first);
    if (ca != cb) return ca.compareTo(cb);
    final ra = a.split('|').last.split(':'), rb = b.split('|').last.split(':');
    final x = (int.tryParse(ra[0]) ?? 0).compareTo((int.tryParse(rb[0]) ?? 0));
    return x != 0 ? x : (int.tryParse(ra[1]) ?? 0).compareTo((int.tryParse(rb[1]) ?? 0));
  });
  return order;
}

// ---- Arabic grammar labels (ported from the web page) ----
const _hb = {'N': 'اسم', 'V': 'فعل', 'A': 'صفة', 'R': 'حرف جر', 'C': 'عطف', 'D': 'ظرف', 'T': 'أداة تعريف', 'S': 'ضمير متصل', 'P': 'ضمير', 'I': 'تعجب', 'X': 'أخرى'};
const _hs = {'q': 'قال (بسيط)', 'N': 'نفعل (مبني للمجهول/انعكاسي)', 'p': 'بيعيل (تكثيف)', 'P': 'بوعال (تكثيف مجهول)', 'h': 'هفعيل (تعدية)', 'H': 'هوفعل (تعدية مجهول)', 't': 'هيتبعيل (انعكاسي)'};
const _ha = {'p': 'ماضٍ', 'q': 'ماضٍ معطوف', 'i': 'مضارع', 'w': 'مضارع بواو القلب', 'v': 'أمر', 'a': 'مصدر مطلق', 'c': 'مصدر مضاف', 'r': 'اسم فاعل', 's': 'اسم مفعول', 'j': 'أمر طلبي'};
const _pn = {'1': 'متكلم', '2': 'مخاطب', '3': 'غائب'};
const _gn = {'m': 'مذكر', 'f': 'مؤنث', 'c': 'مشترك', 'b': 'مشترك'};
const _nb = {'s': 'مفرد', 'p': 'جمع', 'd': 'مثنى'};
const _st = {'a': 'مطلق', 'c': 'مضاف', 'd': 'معرّف'};

String _at(Map<String, String> m, String s, int i) => i < s.length ? (m[s[i]] ?? '') : '';

String decodeHeb(String code) {
  if (code.isEmpty) return '';
  final out = <String>[];
  for (var raw in code.split('/')) {
    final p = raw.startsWith('H') ? raw.substring(1) : raw;
    if (p.isEmpty) continue;
    final c = p[0];
    var s = _hb[c] ?? p;
    if (c == 'V') {
      final stem = _at(_hs, p, 1), asp = _at(_ha, p, 2);
      final rest = p.length > 3 ? p.substring(3) : '';
      final tail = rest.isEmpty ? '' : ' · ${[_at(_pn, rest, 0), _at(_gn, rest, 1), _at(_nb, rest, 2)].where((x) => x.isNotEmpty).join(' ')}';
      s = 'فعل${stem.isNotEmpty ? ' · $stem' : ''}${asp.isNotEmpty ? ' · $asp' : ''}$tail';
    } else if (c == 'N' || c == 'A') {
      final r = p.length > 2 ? p.substring(2) : '';
      final tail = r.isEmpty ? '' : ' · ${[_at(_gn, r, 0), _at(_nb, r, 1), _at(_st, r, 2)].where((x) => x.isNotEmpty).join(' ')}';
      s = '${c == 'N' ? 'اسم' : 'صفة'}${p.length > 1 && p[1] == 'p' ? ' علم' : ''}$tail';
    }
    out.add(s);
  }
  return '${out.join(' + ')} ($code)';
}

const _gpos = {'N': 'اسم', 'V': 'فعل', 'A': 'صفة', 'ADV': 'ظرف', 'CONJ': 'عطف', 'PREP': 'حرف جر', 'T': 'أداة تعريف', 'P': 'ضمير', 'D': 'إشارة', 'R': 'موصول', 'C': 'ضمير انعكاسي', 'PRT': 'جسيم', 'INJ': 'تعجب', 'COND': 'شرط', 'I': 'استفهام', 'K': 'تبادلي', 'X': 'ضمير استفهام', 'Q': 'كمّي'};
const _gcase = {'N': 'فاعل (رفع)', 'G': 'إضافة (جر)', 'D': 'مفعول غير مباشر', 'A': 'مفعول (نصب)', 'V': 'نداء'};
const _gtense = {'P': 'مضارع', 'I': 'ناقص', 'F': 'مستقبل', 'A': 'أورست', 'R': 'تام', 'L': 'تام سابق'};
const _gvoice = {'A': 'مبني للمعلوم', 'M': 'وسط', 'P': 'مبني للمجهول'};
const _gmood = {'I': 'خبري', 'S': 'شرطي/التماس', 'O': 'تمنّي', 'M': 'أمر', 'N': 'مصدر', 'P': 'اسم فاعل'};
const _ggen = {'M': 'مذكر', 'F': 'مؤنث', 'N': 'محايد'};

String decodeGrk(String code) {
  if (code.isEmpty) return '';
  final p = code.split('-');
  var s = _gpos[p[0]] ?? p[0];
  if (p[0] == 'V' && p.length > 1 && p[1].isNotEmpty) {
    final x = p[1];
    s += ' · ${[_at(_gtense, x, 0), _at(_gvoice, x, 1), _at(_gmood, x, 2)].where((e) => e.isNotEmpty).join(' ')}';
    if (p.length > 2 && p[2].isNotEmpty) {
      s += ' · ${[_at(_pn, p[2], 0), _nb[p[2].length > 1 ? p[2][1].toLowerCase() : ''] ?? ''].where((e) => e.isNotEmpty).join(' ')}';
    }
  } else if (p.length > 1 && p[1].isNotEmpty) {
    final x = p[1];
    s += ' · ${[_at(_gcase, x, 0), _nb[x.length > 1 ? x[1].toLowerCase() : ''] ?? '', _ggen[x.length > 2 ? x[2] : ''] ?? _gn[x.length > 2 ? x[2].toLowerCase() : ''] ?? ''].where((e) => e.isNotEmpty).join(' ')}';
  }
  return '$s ($code)';
}
