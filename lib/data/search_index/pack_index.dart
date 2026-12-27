/// قارئ فهرس `index-v1` (ملفات `agg-sNN.pack`) — نقل لصيغة
/// `asfar_search/pack.py` من مستودع asfar-ocr.
///
/// التخطيط: `ASFARIDX1` + varint(طول الهيدر) + هيدر JSON + [قاموس + postings]×٣
/// (حقول: t حرفي، s جذعي، r جذري). القاموس مفروز، فالبحث الثنائي على البايتات
/// يغني عن بناء خريطة لكل المصطلحات (مئات الآلاف) في الذاكرة.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as m;
import 'dart:typed_data';

import 'query_words.dart';


const magic = 'ASFARIDX1';

/// نتيجة بحث واحدة: حزمة (chunk) داخل ملف مجمّع.
class PackHit {
  final int docid; // رقم الحزمة العالمية داخل الملف
  final double score;
  final String bookId;
  final String title;
  final String library;
  final int p0, p1;
  final List<int> pages;
  final List<MatchReason> reasons;
  final double coverage;

  const PackHit({
    required this.docid,
    required this.score,
    required this.bookId,
    required this.title,
    required this.library,
    required this.p0,
    required this.p1,
    required this.pages,
    this.reasons = const [],
    this.coverage = 1,
  });
}

class _FieldDict {
  final int terms;
  final int dictStart;
  final int dictLen;
  final int postStart;
  final int postLen;
  final Int32List offsets; // موضع بداية كل مصطلح داخل القاموس
  _FieldDict(this.terms, this.dictStart, this.dictLen, this.postStart, this.postLen, this.offsets);
}

/// فهرس ملف `agg` واحد مفتوح للبحث.
class PackIndex {
  final Uint8List blob;
  final Map<String, dynamic> header;
  final List<Map<String, dynamic>> books;
  final List<List<dynamic>> chunks;
  final Map<String, List<int>> doclen;
  final Map<String, _FieldDict> _fields;
  final int n;
  final Map<String, double> avgdl;
  static const double k1 = 1.2, b = 0.75;

  PackIndex._(this.blob, this.header, this.books, this.chunks, this.doclen, this._fields, this.n, this.avgdl);

  /// يفكّ الضغط ويجهّز القواميس. يُنادى داخل isolate.
  static PackIndex fromGzip(Uint8List gz) {
    final blob = Uint8List.fromList(gzip.decode(gz));
    return fromBlob(blob);
  }

  static PackIndex fromBlob(Uint8List blob) {
    final m = magic.codeUnits;
    for (var i = 0; i < m.length; i++) {
      if (blob[i] != m[i]) throw const FormatException('ليس ملف فهرس أسفار');
    }
    var i = m.length;
    final len = _varint(blob, i);
    i = len.$2;
    final header = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(Uint8List.sublistView(blob, i, i + len.$1))) as Map);
    i += len.$1;
    if (header['kind'] != 'aggregate') throw const FormatException('ملف غير مجمّع');

    final books = [
      for (final x in (header['books'] as List)) Map<String, dynamic>.from(x as Map),
    ];
    final chunks = [for (final x in (header['chunks'] as List)) List<dynamic>.from(x as List)];
    final doclen = <String, List<int>>{
      for (final e in (header['doclen'] as Map).entries)
        '${e.key}': [for (final v in (e.value as List)) (v as num).toInt()],
    };
    final fieldsJson = Map<String, dynamic>.from(header['fields'] as Map);
    final fields = <String, _FieldDict>{};
    var pos = i;
    for (final f in fieldsJson.keys) {
      final info = Map<String, dynamic>.from(fieldsJson[f] as Map);
      final terms = (info['terms'] as num).toInt();
      final dictLen = (info['dict_len'] as num).toInt();
      final postLen = (info['post_len'] as num).toInt();
      final dictStart = pos;
      final offsets = Int32List(terms);
      var j = dictStart;
      for (var t = 0; t < terms; t++) {
        offsets[t] = j - dictStart;
        final r = _varint(blob, j);
        j = r.$2 + r.$1; // تخطي المصطلح
        final df = _varint(blob, j);
        j = df.$2;
        final off = _varint(blob, j);
        j = off.$2;
      }
      fields[f] = _FieldDict(terms, dictStart, dictLen, dictStart + dictLen, postLen, offsets);
      pos = dictStart + dictLen + postLen;
    }
    final n = chunks.isEmpty ? 1 : chunks.length;
    final avgdl = <String, double>{};
    for (final f in fields.keys) {
      final dl = doclen[f] ?? const <int>[];
      var sum = 0;
      for (final v in dl) {
        sum += v;
      }
      avgdl[f] = dl.isEmpty ? 1 : sum / n;
    }
    return PackIndex._(blob, header, books, chunks, doclen, fields, n, avgdl);
  }

  int get bookCount => books.length;
  List<String> get fields => _fields.keys.toList();

  /// بحث بكلمات السؤال: لكل كلمة تُرجَّح أقوى مطابقة داخل الحزمة (حرفي ثم
  /// جذعي ثم جذري)، فلا تُجمع مطابقتان للكلمة نفسها، ولا يُسقط لفظٌ غائب
  /// البحث كله. الترتيب: تغطية السؤال^1.5 × BM25.
  List<PackHit> searchWords(List<QueryWord> words, {int limit = 10, double minCoverage = 0}) {
    final qw = <QueryWord>[];
    final seen = <String>{};
    for (final w in words) {
      if (w.literal.isEmpty || !seen.add(w.literal)) continue;
      qw.add(w);
    }
    if (qw.isEmpty) return const [];
    final scores = <int, double>{};
    final cov = <int, int>{};
    final reasons = <int, List<MatchReason>>{};
    for (final w in qw) {
      final best = <int, ({double weight, double score, String how})>{};
      void consider(String key, String field, double weight, String how) {
        if (key.isEmpty) return;
        final dict = _fields[field];
        if (dict == null) return;
        final entry = _lookup(dict, key);
        if (entry == null) return;
        final postings = _postings(dict, entry.off, entry.df);
        if (postings.isEmpty) return;
        final idf = m.log(1 + (n - entry.df + 0.5) / (entry.df + 0.5));
        final avg = avgdl[field] ?? 1;
        final dl = doclen[field] ?? const <int>[];
        for (final p in postings) {
          final cur = best[p.$1];
          if (cur != null && cur.weight >= weight) continue;
          final tf = p.$2;
          final l = (p.$1 < dl.length ? dl[p.$1] : 0) == 0 ? 1 : dl[p.$1];
          best[p.$1] = (
            weight: weight,
            score: idf * (tf * (k1 + 1)) / (tf + k1 * (1 - b + b * l / avg)),
            how: how,
          );
        }
      }

      consider(w.literal, 't', wLiteral, 'حرفي');
      consider(w.stem, 's', wStem, 'جذعي');
      consider(w.root, 'r', wRoot, 'جذري');
      best.forEach((docid, c) {
        scores[docid] = (scores[docid] ?? 0) + c.score;
        cov[docid] = (cov[docid] ?? 0) + 1;
        (reasons[docid] ??= <MatchReason>[]).add(MatchReason(w.word, c.how, c.weight));
      });
    }
    final ranked = <({int doc, double score, double coverage})>[];
    scores.forEach((docid, raw) {
      final coverage = (cov[docid] ?? 0) / qw.length;
      if (coverage < minCoverage) return;
      ranked.add((doc: docid, score: m.pow(coverage, 1.5) * raw, coverage: coverage));
    });
    if (ranked.isEmpty) return const [];
    ranked.sort((x, y) => y.score.compareTo(x.score));
    final out = <PackHit>[];
    for (final e in ranked.take(limit)) {
      final c = chunks[e.doc];
      final bookIdx = (c[0] as num).toInt();
      final bk = books[bookIdx];
      out.add(PackHit(
        docid: e.doc,
        score: double.parse(e.score.toStringAsFixed(4)),
        bookId: '${bk['id'] ?? ''}',
        title: '${bk['title'] ?? ''}',
        library: '${bk['library'] ?? ''}',
        p0: (c[1] as num).toInt(),
        p1: (c[2] as num).toInt(),
        pages: [for (final p in (c[3] as List)) (p as num).toInt()],
        reasons: reasons[e.doc] ?? const [],
        coverage: e.coverage,
      ));
    }
    return out;
  }

  /// بحث بمصطلحات (بعد التطبيع) في حقل واحد. تعيد فارغة لو أي مصطلح غير موجود.
  List<PackHit> search(List<String> terms, {String field = 't', int limit = 10}) {
    final dict = _fields[field];
    if (dict == null || terms.isEmpty) return const [];
    final scores = <int, double>{};
    for (final t in terms) {
      final entry = _lookup(dict, t);
      if (entry == null) return const [];
      final df = entry.df;
      final postings = _postings(dict, entry.off, df);
      if (postings.isEmpty) return const [];
      final idf = m.log(1 + (n - df + 0.5) / (df + 0.5));
      final avg = avgdl[field] ?? 1;
      final dl = doclen[field] ?? const <int>[];
      for (final p in postings) {
        final docid = p.$1;
        final tf = p.$2;
        final l = (docid < dl.length ? dl[docid] : 0) == 0 ? 1 : dl[docid];
        final s = idf * (tf * (k1 + 1)) / (tf + k1 * (1 - b + b * l / avg));
        scores[docid] = (scores[docid] ?? 0) + s;
      }
    }
    final ranked = scores.entries.toList()..sort((x, y) => y.value.compareTo(x.value));
    final out = <PackHit>[];
    for (final e in ranked.take(limit)) {
      final c = chunks[e.key];
      final bookIdx = (c[0] as num).toInt();
      final bk = books[bookIdx];
      out.add(PackHit(
        docid: e.key,
        score: double.parse(e.value.toStringAsFixed(4)),
        bookId: '${bk['id'] ?? ''}',
        title: '${bk['title'] ?? ''}',
        library: '${bk['library'] ?? ''}',
        p0: (c[1] as num).toInt(),
        p1: (c[2] as num).toInt(),
        pages: [for (final p in (c[3] as List)) (p as num).toInt()],
      ));
    }
    return out;
  }

  ({int df, int off})? _lookup(_FieldDict d, String term) {
    final target = _utf8(term);
    var lo = 0, hi = d.terms - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final start = d.dictStart + d.offsets[mid];
      final len = _varint(blob, start);
      final termStart = len.$2;
      final cmp = _compare(blob, termStart, len.$1, target);
      if (cmp == 0) {
        var j = termStart + len.$1;
        final df = _varint(blob, j);
        final off = _varint(blob, df.$2);
        return (df: df.$1, off: off.$1);
      }
      if (cmp < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return null;
  }

  List<(int, int)> _postings(_FieldDict d, int off, int df) {
    var i = d.postStart + off;
    var prev = 0;
    final out = <(int, int)>[];
    for (var k = 0; k < df; k++) {
      final delta = _varint(blob, i);
      final tf = _varint(blob, delta.$2);
      i = tf.$2;
      prev += delta.$1;
      out.add((prev, tf.$1));
    }
    return out;
  }

  static int _compare(Uint8List b, int start, int len, List<int> target) {
    final m = len < target.length ? len : target.length;
    for (var i = 0; i < m; i++) {
      final x = b[start + i], y = target[i];
      if (x != y) return x < y ? -1 : 1;
    }
    if (len == target.length) return 0;
    return len < target.length ? -1 : 1;
  }
}

(int, int) _varint(Uint8List b, int i) {
  var shift = 0, val = 0;
  while (true) {
    final x = b[i++];
    val |= (x & 0x7f) << shift;
    if ((x & 0x80) == 0) return (val, i);
    shift += 7;
  }
}

List<int> _utf8(String s) => const Utf8Encoder().convert(s);
