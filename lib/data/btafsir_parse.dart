import '../core/num_safe.dart';

// Pure parsing for HelloAO commentary JSON (same rules as the page's helloAoText).

String helloAoText(dynamic v) {
  if (v is String) return v;
  if (v is List) return v.map(helloAoText).where((s) => s.isNotEmpty).join(' ');
  if (v is Map) return '${v['text'] ?? v['value'] ?? ''}';
  return '';
}

class BChapter {
  final String intro;
  final Map<int, String> verses;
  const BChapter(this.intro, this.verses);
  Map<String, dynamic> toJson() => {'i': intro, 'v': {for (final e in verses.entries) '${e.key}': e.value}};
  static BChapter fromJson(Map<String, dynamic> m) =>
      BChapter('${m['i'] ?? ''}', {for (final e in (m['v'] as Map).entries) (int.tryParse('${e.key}') ?? 0): '${e.value}'});
}

BChapter parseChapter(dynamic j) {
  final ch = j is Map ? j['chapter'] : null;
  final content = (ch is Map ? ch['content'] : null) as List? ?? [];
  final verses = <int, String>{};
  for (final x in content) {
    if (x is Map && x['type'] == 'verse') {
      final n = asInt(x['number']);
      final t = helloAoText(x['content']).trim();
      if (n > 0 && t.isNotEmpty) verses[n] = t;
    }
  }
  return BChapter(ch is Map ? helloAoText(ch['introduction']).trim() : '', verses);
}

class BBook {
  final String code;
  final int first, last;
  final String intro;
  const BBook(this.code, this.first, this.last, this.intro);
}

const oldTestament = ['GEN','EXO','LEV','NUM','DEU','JOS','JDG','RUT','1SA','2SA','1KI','2KI','1CH','2CH','EZR','NEH','EST','JOB','PSA','PRO','ECC','SNG','ISA','JER','LAM','EZK','DAN','HOS','JOL','AMO','OBA','JON','MIC','NAM','HAB','ZEP','HAG','ZEC','MAL'];
const canonBooks = [
  ...oldTestament,
  'MAT','MRK','LUK','JHN','ACT','ROM','1CO','2CO','GAL','EPH','PHP','COL','1TH','2TH','1TI','2TI','TIT','PHM','HEB','JAS','1PE','2PE','1JN','2JN','3JN','JUD','REV'
];

List<BBook> parseBooks(dynamic j) {
  final out = <BBook>[];
  final rows = j is Map ? j['books'] : null;
  if (rows is! List) return out;
  for (final b in rows) {
    if (b is! Map) continue;
    final code = '${b['id'] ?? ''}'.toUpperCase();
    final n = asInt(b['numberOfChapters']);
    if (!canonBooks.contains(code) || n <= 0) continue;
    final first = asNumOrNull(b['firstChapterNumber'])?.toInt() ?? 1;
    final last = asNumOrNull(b['lastChapterNumber'])?.toInt() ?? n;
    out.add(BBook(code, first, last < first ? n : last, helloAoText(b['introduction']).trim()));
  }
  out.sort((a, b) => canonBooks.indexOf(a.code).compareTo(canonBooks.indexOf(b.code)));
  return out;
}
