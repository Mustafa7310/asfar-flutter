/// قارئ فهرس البحث الأونلاين (asfar-online-index v1).
///
/// الفهرس الأوفلاين ملفات تجميع كبيرة تُنزَّل كاملة. هنا العكس: الفهرس مقسّم
/// إلى ٥١٢ شاردًا بصيغة ASFARIDX1 نفسها، وشارد اللفظ يُحسب بالدالة
/// `fnv1a32(term_utf8) % bucketCount`، فيُجلب شارد كل لفظ في الاستعلام وحده
/// (١٣٥ ك.ب في المتوسط) بدل ٧١ م.ب. جدول المستندات (رقم مستند → كتاب وصفحة)
/// وبيانات الكتب ملفان صغيران يُجلبان مرة واحدة.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'query_words.dart';

export 'query_words.dart';

const _magic = 'ASFARIDX1';

/// حساب رقم الشارد لفظًا: نفس دالة البناء بالبايت (FNV-1a 32 بت).
int bucketOf(String term, int buckets) {
  var h = 0x811C9DC5;
  for (final b in utf8.encode(term)) {
    h ^= b;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h % buckets;
}

(int, int) _readVarint(Uint8List b, int i) {
  var shift = 0, v = 0;
  while (true) {
    final x = b[i++];
    v |= (x & 0x7f) << shift;
    if (x & 0x80 == 0) return (v, i);
    shift += 7;
  }
}

/// شارد واحد مفكوك: قاموس كل حقل موضعيًا، والبحث ثنائي على البايتات.
class OnlineShard {
  OnlineShard._(this.blob, this.header, this._fields);

  final Uint8List blob;
  final Map<String, dynamic> header;
  final Map<String, ({int terms, int dictStart, int dictEnd, int postStart})> _fields;

  static OnlineShard parse(Uint8List blob) {
    final magic = _magic.codeUnits;
    for (var i = 0; i < magic.length; i++) {
      if (blob[i] != magic[i]) throw const FormatException('ليس شارد فهرس أسفار');
    }
    var i = magic.length;
    final (len, after) = _readVarint(blob, i);
    i = after;
    final header = Map<String, dynamic>.from(jsonDecode(utf8.decode(Uint8List.sublistView(blob, i, i + len))) as Map);
    i += len;
    final fields = <String, ({int terms, int dictStart, int dictEnd, int postStart})>{};
    for (final f in const ['t', 's', 'r']) {
      final info = (header['fields'] as Map)[f] as Map;
      final dictStart = i;
      final dictEnd = dictStart + (info['dict_len'] as int);
      fields[f] = (terms: info['terms'] as int, dictStart: dictStart, dictEnd: dictEnd, postStart: dictEnd);
      i = dictEnd + (info['post_len'] as int);
    }
    return OnlineShard._(blob, header, fields);
  }

  int get bucket => header['bucket'] as int;

  /// موضع بداية اللفظ داخل القاموس (بحث ثنائي)، أو null إن لم يكن فيه.
  int? _find(String field, String term) {
    final f = _fields[field];
    if (f == null || f.terms == 0) return null;
    final target = utf8.encode(term);
    var lo = 0, hi = f.terms - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      var p = f.dictStart;
      for (var k = 0; k < mid; k++) {
        final (l, p1) = _readVarint(blob, p);
        p = p1 + l;
        final (_, p2) = _readVarint(blob, p);
        final (_, p3) = _readVarint(blob, p2);
        p = p3;
      }
      final (l, q1) = _readVarint(blob, p);
      final bytes = Uint8List.sublistView(blob, q1, q1 + l);
      final cmp = _compareBytes(bytes, target);
      if (cmp == 0) return p;
      if (cmp < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return null;
  }

  static int _compareBytes(List<int> a, List<int> b) {
    final n = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    return a.length.compareTo(b.length);
  }

  /// مستندات اللفظ وتكراره في كل واحد، أو خريطة فارغة.
  Map<int, int> postings(String field, String term) {
    final at = _find(field, term);
    if (at == null) return const {};
    final (len, p1) = _readVarint(blob, at);
    final (df, p2) = _readVarint(blob, p1 + len);
    final (off, _) = _readVarint(blob, p2);
    final f = _fields[field]!;
    var k = f.postStart + off;
    var doc = 0;
    final out = <int, int>{};
    for (var n = 0; n < df; n++) {
      final (delta, q1) = _readVarint(blob, k);
      doc += delta;
      final (tf, q2) = _readVarint(blob, q1);
      out[doc] = tf;
      k = q2;
    }
    return out;
  }

  /// كل ألفاظ حقل (للتشخيص والاختبار).
  List<String> terms(String field) {
    final f = _fields[field];
    if (f == null) return const [];
    final out = <String>[];
    var p = f.dictStart;
    while (p < f.dictEnd) {
      final (l, q1) = _readVarint(blob, p);
      out.add(utf8.decode(Uint8List.sublistView(blob, q1, q1 + l)));
      final (_, q2) = _readVarint(blob, q1 + l);
      final (_, q3) = _readVarint(blob, q2);
      p = q3;
    }
    return out;
  }
}

/// جدول المستندات: رقم مستند (= رقم حزمة) → (رقم الكتاب، صفحات الحزمة).
/// المستند في الفهرس حزمة من الصفحات (١٦ في الغالب)، فأرقام المستندات متباعدة
/// لا متتالية، والبحث فيها ثنائي. الصفحة الدقيقة تُحدَّد من نص الحزمة بالكلمة.
class OnlineDocs {
  OnlineDocs(this._ids, this._books, this._pages);
  final List<int> _ids;
  final List<int> _books;
  final List<List<int>> _pages;

  int get length => _ids.length;

  /// (رقم الكتاب، صفحات الحزمة) أو null إن لم يكن للمستند صف.
  (int, List<int>)? lookup(int docid) {
    var lo = 0, hi = _ids.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final v = _ids[mid];
      if (v == docid) return (_books[mid], _pages[mid]);
      if (v < docid) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return null;
  }

  static OnlineDocs fromGzip(Uint8List gz) {
    final ids = <int>[];
    final books = <int>[];
    final pages = <List<int>>[];
    for (final r in jsonDecode(utf8.decode(gzip.decode(gz))) as List) {
      final row = r as List;
      ids.add(row[0] as int);
      books.add(row[1] as int);
      pages.add([for (final p in row[2] as List) p as int]);
    }
    return OnlineDocs(ids, books, pages);
  }

  static OnlineDocs fromFile(File f) => fromGzip(f.readAsBytesSync());
}

/// نتيجة بحث أونلاين واحدة: كتاب وصفحة ودرجة الصلة.
class OnlineHit {
  final int book;
  final int page; // أول صفحة في الحزمة
  final List<int> pages; // صفحات الحزمة كاملة
  final double score;
  final List<String> terms; // الألفاظ التي طابقت هذه الصفحة
  final List<MatchReason> reasons; // سبب لكل كلمة سؤال طابقت
  final double coverage; // نسبة كلمات السؤال التي طابقت (٠–١)
  const OnlineHit(this.book, this.page, this.score, this.terms,
      {this.pages = const [], this.reasons = const [], this.coverage = 1});
}

/// فهرس أونلاين: يجلب شارد كل لفظ عند الحاجة ويحفظه على الجهاز، فلا يُعاد
/// تنزيله. جدول المستندات وبيانات الكتب ملفان صغيران يُجلبان مرة واحدة.
class OnlineIndex {
  OnlineIndex({required this.base, required this.cacheDir, http.Client? client}) : _c = client ?? http.Client();

  /// مجلد الفهرس على الشبكة (يحوي manifest.json وdocs.json.gz وbooks.json.gz وs/).
  final String base;

  /// مجلد الكاش على الجهاز.
  final Directory cacheDir;
  final http.Client _c;

  Map<String, dynamic>? _manifest;
  OnlineDocs? _docs;
  List<Map<String, dynamic>>? _books;
  final _shards = <int, OnlineShard>{};

  int get bucketCount => (_manifest?['bucket_count'] as int?) ?? 512;

  Future<File> _cached(String name, {bool gz = true}) async {
    final f = File('${cacheDir.path}/$name');
    if (await f.exists() && await f.length() > 0) return f;
    await cacheDir.create(recursive: true);
    final res = await _c.get(Uri.parse('$base/$name'));
    if (res.statusCode != 200) throw StateError('تعذر جلب $name (${res.statusCode})');
    await f.parent.create(recursive: true); // مجلد s/ لا يكون موجودًا قبل أول شارد
    await f.writeAsBytes(res.bodyBytes, flush: true);
    return f;
  }

  Future<Map<String, dynamic>> manifest() async {
    final m = _manifest;
    if (m != null) return m;
    final f = await _cached('manifest.json');
    return _manifest = Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map);
  }

  Future<OnlineDocs> docs() async {
    final d = _docs;
    if (d != null) return d;
    return _docs = OnlineDocs.fromFile(await _cached('docs.json.gz'));
  }

  Future<List<Map<String, dynamic>>> books() async {
    final b = _books;
    if (b != null) return b;
    final f = await _cached('books.json.gz');
    return _books = [for (final x in jsonDecode(utf8.decode(gzip.decode(await f.readAsBytes()))) as List) Map<String, dynamic>.from(x as Map)];
  }

  /// شارد رقم [bucket] من الذاكرة أو من الكاش أو من الشبكة.
  Future<OnlineShard> shard(int bucket) async {
    final hit = _shards[bucket];
    if (hit != null) return hit;
    final f = await _cached('s/b_$bucket.pack.gz');
    final s = OnlineShard.parse(Uint8List.fromList(gzip.decode(await f.readAsBytes())));
    if (_shards.length > 24) _shards.remove(_shards.keys.first); // حد للذاكرة
    return _shards[bucket] = s;
  }

  /// بحث بكلمات السؤال: لكل كلمة تُرجَّح أقوى مطابقة في الصفحة (حرفي ثم جذعي
  /// ثم جذري)، والترتيب بالتغطية × الندرة، ولكل نتيجة سبب مطابقة.
  Future<List<OnlineHit>> searchWords(List<QueryWord> words,
      {int limit = 40, double minCoverage = 0}) async {
    final qw = <QueryWord>[];
    final seen = <String>{};
    for (final w in words) {
      if (w.literal.isEmpty || !seen.add(w.literal)) continue;
      qw.add(w);
    }
    if (qw.isEmpty) return const [];
    final man = await manifest();
    final n = (man['docs'] as int?) ?? 1;
    final keys = <String>{};
    for (final w in qw) {
      for (final k in [w.literal, w.stem, w.root]) {
        if (k.isNotEmpty) keys.add(k);
      }
    }
    final shards = <int, OnlineShard>{};
    for (final b in {for (final k in keys) bucketOf(k, bucketCount)}) {
      try {
        shards[b] = await shard(b);
      } catch (_) {
        // شارد تعذّر جلبه لا يُسقط البحث كله.
      }
    }
    final scores = <int, double>{};
    final matched = <int, Set<String>>{};
    final reasons = <int, List<MatchReason>>{};
    for (final w in qw) {
      // أفضل مطابقة لكل مستند على حدة: صفحة فيها «الصلاة» حرفيًا تسبق صفحة
      // فيها جذرها فقط، ولا تُجمع المطابقتان للكلمة نفسها.
      final best = <int, ({double weight, double score, String how})>{};
      void consider(String key, String field, double weight, String how) {
        if (key.isEmpty) return;
        final s = shards[bucketOf(key, bucketCount)];
        if (s == null) return;
        final post = s.postings(field, key);
        if (post.isEmpty) return;
        final idf = (1 + (n / (post.length + 1))).clamp(0.0, 12.0);
        post.forEach((docid, tf) {
          final cur = best[docid];
          if (cur != null && cur.weight >= weight) return;
          best[docid] = (
            weight: weight,
            score: idf * weight * (1 + (tf > 5 ? 5 : tf) * 0.1),
            how: how,
          );
        });
      }

      consider(w.literal, 't', wLiteral, 'حرفي');
      consider(w.stem, 's', wStem, 'جذعي');
      consider(w.root, 'r', wRoot, 'جذري');
      best.forEach((docid, c) {
        scores[docid] = (scores[docid] ?? 0) + c.score;
        (matched[docid] ??= <String>{}).add(w.literal);
        (reasons[docid] ??= <MatchReason>[]).add(MatchReason(w.word, c.how, c.weight));
      });
    }
    if (scores.isEmpty) return const [];
    final ranked = <({int doc, double score, double coverage})>[];
    scores.forEach((docid, raw) {
      final coverage = (matched[docid]?.length ?? 0) / qw.length;
      if (coverage < minCoverage) return;
      ranked.add((doc: docid, score: math.pow(coverage, 1.5) * raw, coverage: coverage));
    });
    if (ranked.isEmpty) return const [];
    ranked.sort((a, b) => b.score.compareTo(a.score));
    final table = await docs();
    final out = <OnlineHit>[];
    for (final e in ranked.take(limit)) {
      final row = table.lookup(e.doc);
      if (row == null) continue;
      final (book, pages) = row;
      out.add(OnlineHit(book, pages.isEmpty ? 1 : pages.first, e.score, (matched[e.doc] ?? const <String>{}).toList(),
          pages: pages, reasons: reasons[e.doc] ?? const [], coverage: e.coverage));
    }
    return out;
  }

  /// بحث بعدة ألفاظ (مطبّعة مسبقًا): كل لفظ كلمة حرفية، والترتيب بالتغطية × الندرة.
  Future<List<OnlineHit>> search(List<String> terms, {int limit = 40}) async {
    return searchWords([for (final t in terms) QueryWord(t, literal: t)], limit: limit);
  }
}
