import 'dart:convert';
import 'package:http/http.dart' as http;
import 'quran_repo.dart';
import 'bible_repo.dart';
import 'bolls_repo.dart';
import 'hadith_store.dart';
import 'parallels_data.g.dart';
import '../core/num_safe.dart';

/// Chapter counts of the 66 books in the page's order (ctx.BOOKS ids 1..66).
const _chapters = [50, 40, 27, 36, 34, 24, 21, 4, 31, 24, 22, 25, 29, 36, 10, 13, 10, 42, 150, 31, 12, 8, 66, 52, 5, 48, 12, 14, 3, 9, 1, 4, 7, 3, 3, 3, 2, 14, 4, 28, 16, 24, 21, 28, 16, 16, 13, 6, 6, 4, 4, 5, 3, 6, 4, 3, 1, 13, 5, 5, 3, 5, 1, 1, 1, 22];
const _usfm = ['GEN', 'EXO', 'LEV', 'NUM', 'DEU', 'JOS', 'JDG', 'RUT', '1SA', '2SA', '1KI', '2KI', '1CH', '2CH', 'EZR', 'NEH', 'EST', 'JOB', 'PSA', 'PRO', 'ECC', 'SNG', 'ISA', 'JER', 'LAM', 'EZK', 'DAN', 'HOS', 'JOL', 'AMO', 'OBA', 'JON', 'MIC', 'NAM', 'HAB', 'ZEP', 'HAG', 'ZEC', 'MAL', 'MAT', 'MRK', 'LUK', 'JHN', 'ACT', 'ROM', '1CO', '2CO', 'GAL', 'EPH', 'PHP', 'COL', '1TH', '2TH', '1TI', '2TI', 'TIT', 'PHM', 'HEB', 'JAS', '1PE', '2PE', '1JN', '2JN', '3JN', 'JUD', 'REV'];
const hadithNames = ['صحيح البخاري', 'صحيح مسلم', 'سنن أبي داود', 'جامع الترمذي', 'سنن النسائي', 'سنن ابن ماجه', 'موطأ مالك', 'سنن الدارمي', 'مسند أحمد'];

const corpusNames = {
  'bible': 'الكتاب المقدس',
  'quran': 'القرآن الكريم',
  'sefaria': 'التقليد اليهودي · Sefaria',
  'external': 'مصدر خارج التطبيق',
  'hadith': 'الحديث الشريف',
};

/// Bible version used for parallels and concepts. 'SVD' (the page's default, via bolls.life) or any other bolls id
/// (KJV...) works, and so does a HelloAO id such as 'arb_gna' (it contains '_'). The lead can set this from the app's reading version.
String parallelsBibleApi = 'SVD';

const _bollsNames = {'SVD': 'فاندايك (SVD)', 'KJV': 'King James Version (KJV)'};

class Ref {
  final String c; // bible | quran | sefaria | hadith | external
  final int b, ch, v1, v2; // bible (b = 1..66, v1/v2 = 0 when whole chapter)
  final int s, a1, a2; // quran
  final int bi, n; // hadith
  final String ref, label, summary, url, note;
  const Ref(this.c, {this.b = 0, this.ch = 0, this.v1 = 0, this.v2 = 0, this.s = 0, this.a1 = 0, this.a2 = 0, this.bi = 0, this.n = 0, this.ref = '', this.label = '', this.summary = '', this.url = '', this.note = ''});

  factory Ref.fromJson(Map j) {
    int i(String k) => asInt(j[k]);
    String t(String k) => (j[k] ?? '').toString();
    return Ref(j['c'].toString(), b: i('b'), ch: i('ch'), v1: i('v1'), v2: i('v2'), s: i('s'), a1: i('a1'), a2: i('a2'), bi: i('bi'), n: i('n'), ref: t('ref'), label: t('label'), summary: t('summary'), url: t('url'), note: t('note'));
  }

  Map<String, dynamic> toJson() => {
        'c': c,
        if (c == 'bible') ...{'b': b, 'ch': ch, 'v1': v1 == 0 ? null : v1, 'v2': v2 == 0 ? null : v2},
        if (c == 'quran') ...{'s': s, 'a1': a1, 'a2': a2},
        if (c == 'hadith') ...{'bi': bi, 'n': n, 'label': label},
        if (c == 'sefaria') ...{'ref': ref, 'label': label},
        if (c == 'external') ...{'label': label, 'summary': summary, if (url.isNotEmpty) 'url': url},
        if (note.isNotEmpty) 'note': note,
      };
}

class ParallelsData {
  final Map<String, String> relations;
  final List<Map<String, dynamic>> sets;
  final Map<String, List<Ref>> concepts;
  final List<String> surahs, bookNames;
  final Map<String, List<String>> aliases;
  final List<List<dynamic>> tracks, events, points;
  ParallelsData._(this.relations, this.sets, this.concepts, this.surahs, this.bookNames, this.aliases, this.tracks, this.events, this.points);

  static final ParallelsData instance = _build();
  static ParallelsData _build() {
    final d = jsonDecode(parallelsDataJson) as Map<String, dynamic>;
    return ParallelsData._(
      Map<String, String>.from(d['rel'] as Map),
      [for (final x in d['par'] as List) Map<String, dynamic>.from(x as Map)],
      {for (final e in (d['con'] as Map).entries) e.key as String: [for (final r in e.value as List) Ref.fromJson(r as Map)]},
      [for (final s in d['sur'] as List) (s as String).replaceAll('_', ' ')],
      List<String>.from(d['bnames'] as List),
      {for (final e in (d['ali'] as Map).entries) e.key as String: List<String>.from(e.value as List)},
      [for (final t in d['tracks'] as List) List<dynamic>.from(t as List)],
      [for (final t in d['ev'] as List) List<dynamic>.from(t as List)],
      [for (final t in d['pts'] as List) List<dynamic>.from(t as List)],
    );
  }
}

const _ad = '٠١٢٣٤٥٦٧٨٩';
String arNum(int n) => n.toString().split('').map((c) => _ad[(int.tryParse(c) ?? 0)]).join();
String toLatinDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    final a = _ad.indexOf(ch);
    final p = '۰۱۲۳۴۵۶۷۸۹'.indexOf(ch);
    b.write(a >= 0 ? '$a' : (p >= 0 ? '$p' : ch));
  }
  return b.toString();
}

final _diac = RegExp('[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
String normAr(String s) => toLatinDigits(s)
    .replaceAll(_diac, '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceFirst(RegExp(r'^سوره\s+'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

typedef _Ix = (String, int, int);

List<_Ix> _bookIndex() {
  final d = ParallelsData.instance;
  final out = <_Ix>[];
  for (var i = 0; i < d.bookNames.length; i++) {
    final id = i + 1;
    final n = normAr(d.bookNames[i]);
    out.add((n, id, 3));
    if (n.startsWith('ال')) out.add((n.substring(2), id, 3));
    final m = RegExp(r'^(.*) (الاول|الاولي|الثاني|الثانيه|الثالث|الثالثه)$').firstMatch(n);
    if (m != null) {
      final k = m[2]!.contains('اول') ? 1 : (m[2]!.contains('ثاني') ? 2 : 3);
      final base = m[1]!;
      out.add(('$k $base', id, 3));
      out.add(('$k$base', id, 3));
      out.add(('$k ${base.replaceFirst(RegExp(r'^ال'), '')}', id, 3));
    }
  }
  d.aliases.forEach((id, list) {
    for (final a in list) {
      out.add((normAr(a), (int.tryParse(id) ?? 0), 1));
    }
  });
  return out;
}

List<_Ix> _surahIndex() {
  final out = <_Ix>[];
  final s = ParallelsData.instance.surahs;
  for (var i = 0; i < s.length; i++) {
    final n = normAr(s[i]);
    out.add((n, i + 1, 2));
    if (n.startsWith('ال') && n.length > 4) out.add((n.substring(2), i + 1, 0));
  }
  return out;
}

const _hb = [('بخاري', 0), ('مسلم', 1), ('ابو داود', 2), ('ابي داود', 2), ('ترمذي', 3), ('نسائي', 4), ('ابن ماجه', 5), ('ابن ماجة', 5), ('موطا مالك', 6), ('الموطا', 6), ('موطا', 6), ('دارمي', 7), ('مسند احمد', 8), ('احمد', 8)];

/// Port of the page's parseRef. Returns null when the text is not understood.
Ref? parseRef(String raw) {
  final text = toLatinDigits(raw).trim();
  if (text.isEmpty) return null;
  final hm = RegExp(r'^(?:(?:صحيح|سنن|جامع)\s+)?(?:ال)?([^\d:：.]+?)\s*[:：]?\s*(?:حديث|رقم|ح)?\s*(\d{1,5})$').firstMatch(normAr(text).replaceFirst(RegExp('^و'), ''));
  if (hm != null) {
    final k = hm[1]!.trim().replaceFirst(RegExp('^ال'), '');
    for (final h in _hb) {
      if (h.$1 == k) return Ref('hadith', bi: h.$2, n: (int.tryParse(hm[2]!) ?? 0), label: '${hadithNames[h.$2]} ${hm[2]}');
    }
  }
  final sef = RegExp(r'^(?:sefaria|سفاريا)\s*[:：]\s*(.+)$', caseSensitive: false).firstMatch(text);
  if (sef != null) return Ref('sefaria', ref: sef[1]!.trim(), label: sef[1]!.trim());
  if (RegExp(r"^[A-Za-z][A-Za-z' .-]+\d").hasMatch(text) && !RegExp(r'^q\s', caseSensitive: false).hasMatch(text)) return Ref('sefaria', ref: text, label: text);
  final qn = RegExp(r'^(?:q|ق|سورة|سوره)\s*(\d{1,3})\s*[:：.]\s*(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?$', caseSensitive: false).firstMatch(text);
  if (qn != null) {
    final s = (int.tryParse(qn[1]!) ?? 0), a1 = (int.tryParse(qn[2]!) ?? 0), a2 = (int.tryParse(qn[3] ?? qn[2]!) ?? 0);
    return (s >= 1 && s <= 114) ? Ref('quran', s: s, a1: a1, a2: a2 < a1 ? a1 : a2) : null;
  }
  final nt = normAr(text);
  final forceQuran = RegExp(r'^(سورة|سوره)\s+').hasMatch(nt) || RegExp(r'^سور[ةه]\s+').hasMatch(text);
  final m = RegExp(r'^(\d?\s*[^\d]+?)\s*(\d+)(?:\s*[:：.]\s*(\d+))?(?:\s*[-–]\s*(\d+))?\s*$').firstMatch(nt);
  if (m == null) return null;
  final name = m[1]!.replaceAll(RegExp(r'[:：.,،\s]+$'), '').trim();
  final n1 = (int.tryParse(m[2]!) ?? 0);
  final n2 = m[3] == null ? null : (int.tryParse(m[3]!) ?? 0);
  final n3 = m[4] == null ? null : (int.tryParse(m[4]!) ?? 0);
  final books = forceQuran ? <_Ix>[] : _bookIndex();
  final surahs = _surahIndex();
  int? pick(List<_Ix> l, int minScore) {
    for (final x in l) {
      if (x.$1 == name && x.$3 >= minScore) return x.$2;
    }
    return null;
  }

  var bid = pick(books, 3);
  int? sid;
  if (bid == null) sid = pick(surahs, 2);
  if (bid == null && sid == null) bid = pick(books, 1);
  if (bid == null && sid == null) sid = pick(surahs, 0);
  if (sid != null) {
    final a1 = n2 ?? n1, a2 = n3 ?? a1;
    return Ref('quran', s: sid, a1: a1, a2: a2 < a1 ? a1 : a2);
  }
  if (bid != null) {
    if (n1 < 1 || n1 > _chapters[bid - 1]) return null;
    final v1 = n2 ?? 0, v2 = n3 ?? n2 ?? 0;
    return Ref('bible', b: bid, ch: n1, v1: v1, v2: v1 == 0 ? 0 : (v2 < v1 ? v1 : v2));
  }
  return null;
}

String refLabel(Ref it) {
  final d = ParallelsData.instance;
  if (it.c == 'bible') {
    final name = it.b >= 1 && it.b <= 66 ? d.bookNames[it.b - 1] : '${it.b}';
    if (it.v1 == 0) return '$name ${arNum(it.ch)}';
    return '$name ${arNum(it.ch)} : ${arNum(it.v1)}${it.v2 != 0 && it.v2 != it.v1 ? '–${arNum(it.v2)}' : ''}';
  }
  if (it.c == 'quran') {
    final nm = it.s >= 1 && it.s <= 114 ? d.surahs[it.s - 1] : 'سورة ${it.s}';
    return '$nm ${arNum(it.a1)}${it.a2 != 0 && it.a2 != it.a1 ? '–${arNum(it.a2)}' : ''}';
  }
  return it.label.isNotEmpty ? it.label : it.ref;
}

/// The text a ref is written as in the editors (reverse of parseRef).
String refEditorText(Ref it) {
  if (it.c == 'sefaria') return 'sefaria: ${it.ref}';
  return toLatinDigits(refLabel(it)).replaceAll(' : ', ':').replaceAll('–', '-');
}

class RefLine {
  final int n;
  final String text;
  final String? lang; // he | en
  const RefLine(this.n, this.text, [this.lang]);
}

class RefText {
  final List<RefLine> lines;
  final String source;
  const RefText(this.lines, this.source);
}

class RefLoadError implements Exception {
  final String message;
  RefLoadError(this.message);
  @override
  String toString() => message;
}

/// Loads the text of a ref from the app's own sources (HelloAO Bible, alquran.cloud, downloaded hadith, Sefaria).
Future<RefText> loadRefText(Ref it) async {
  try {
    return await _loadRaw(it);
  } on RefLoadError {
    rethrow;
  } catch (e) {
    final m = e.toString();
    if (RegExp('SocketException|ClientException|TimeoutException|Failed host|HTTP').hasMatch(m)) {
      throw RefLoadError('تعذر الاتصال بالإنترنت. النص هيظهر لما يرجع الاتصال، أو بعد تنزيل المصدر من التنزيلات.');
    }
    throw RefLoadError('تعذر التحميل.');
  }
}

Future<RefText> _loadRaw(Ref it) async {
  if (it.c == 'bible') {
    final helloao = parallelsBibleApi.contains('_');
    final map = helloao ? await BibleRepo().chapter(parallelsBibleApi, _usfm[it.b - 1], it.ch) : await BollsRepo().chapter(parallelsBibleApi, it.b, it.ch);
    final from = it.v1 == 0 ? 1 : it.v1;
    final to = it.v1 == 0 ? (map.keys.isEmpty ? 0 : map.keys.reduce((a, b) => a > b ? a : b)) : (it.v2 == 0 ? it.v1 : it.v2);
    final lines = [for (var v = from; v <= to; v++) if (map[v] != null) RefLine(v, map[v]!)];
    if (lines.isEmpty) throw RefLoadError('النص غير متاح في الترجمة الحالية.');
    final v = bibleVersions.where((x) => x.api == parallelsBibleApi);
    return RefText(lines, v.isNotEmpty ? v.first.shortName : (_bollsNames[parallelsBibleApi] ?? parallelsBibleApi));
  }
  if (it.c == 'quran') {
    final ay = await QuranRepo().ayahs(it.s);
    final to = it.a2 == 0 ? it.a1 : it.a2;
    final lines = [for (var a = it.a1; a <= to && a <= ay.length; a++) if (a >= 1) RefLine(a, ay[a - 1])];
    return RefText(lines, 'الرسم العثماني');
  }
  if (it.c == 'sefaria') {
    final r = await http.get(Uri.parse('https://www.sefaria.org/api/texts/${Uri.encodeComponent(it.ref.replaceAll(' ', '_'))}?context=0&commentary=0')).timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw RefLoadError('تعذر الاتصال بـ Sefaria.');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is Map && j['error'] != null) throw RefLoadError(j['error'].toString());
    List<String> flat(dynamic x) {
      final out = <String>[];
      void walk(dynamic y) {
        if (y is List) {
          for (final z in y) {
            walk(z);
          }
        } else if (y != null && y.toString().trim().isNotEmpty) {
          out.add(y.toString().replaceAll(RegExp('<[^>]+>'), '').trim());
        }
      }

      walk(x);
      return out.where((s) => s.isNotEmpty).toList();
    }

    final he = flat(j['he']), en = flat(j['text']);
    final lines = <RefLine>[
      for (var i = 0; i < he.length; i++) RefLine(i + 1, he[i], 'he'),
      for (var i = 0; i < en.length; i++) RefLine(i + 1, en[i], 'en'),
    ];
    if (lines.isEmpty) throw RefLoadError('لا يوجد نص لهذا المرجع.');
    final vt = j['versionTitle'];
    return RefText(lines, 'Sefaria${vt != null ? ' · $vt' : ''}');
  }
  if (it.c == 'hadith') {
    if (it.bi < 0 || it.bi >= hadithBooks.length) throw RefLoadError('هذا الكتاب غير متاح داخل التطبيق بعد.');
    final b = hadithBooks[it.bi];
    if (!await HadithStore.has(b)) throw RefLoadError('نزّل الكتاب من التنزيلات ← السنة النبوية أولًا، ثم أعد الفتح.');
    final all = await HadithStore.load(b);
    final h = all.h.where((x) => x.n == it.n);
    if (h.isEmpty) throw RefLoadError('لم أجد الحديث رقم ${arNum(it.n)}.');
    return RefText([RefLine(it.n, h.first.text)], '${b.name} · fawazahmed0/hadith-api');
  }
  return const RefText([], '');
}

/// Diacritic- and alef-tolerant matcher for a highlight term (same idea as the page's markRegex).
RegExp markRegex(String term) {
  final t = normAr(term);
  final b = StringBuffer();
  for (final r in t.runes) {
    final ch = String.fromCharCode(r);
    String cls;
    if ('اأإآٱ'.contains(ch)) {
      cls = '[اأإآٱ]';
    } else if (ch == 'ي' || ch == 'ى') {
      cls = '[يى]';
    } else if (ch == 'ه' || ch == 'ة') {
      cls = '[هة]';
    } else if (ch == ' ') {
      cls = r'\s+';
    } else {
      cls = RegExp.escape(ch);
    }
    b.write(cls);
    b.write('[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]*');
  }
  return RegExp(b.toString());
}
