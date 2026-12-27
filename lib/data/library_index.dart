/// بحث المكتبة الحقيقي فوق فهرس `index-v1` المنشور.
///
/// المراحل: كلمة الطلب تُطبَّع وتُجذَّع بنفس دوال الفهرس ← بحث في الملفات
/// المجمّعة (حرفي ثم جذعي ثم جذري، بترتيب BM25) ← لكل نتيجة يُجلب نص الكتاب من
/// إصدار OCR ويُستخرج رقم الصفحة والمقتطف الحقيقي.
///
/// كل عمل فكّ الملفات وبحثها يجري في isolate عامل، فلا تتجمد الواجهة.
library;

import 'dart:io';
import 'dart:isolate';

import '../core/log.dart';
import 'library_search.dart';
import 'search_index/book_text.dart';
import 'search_index/index_manifest.dart';
import 'search_index/index_store.dart';
import 'search_index/pack_index.dart';
import 'search_index/query_words.dart';

/// نتيجة خام من ملف مجمّع (قبل جلب النص).
class RawHit {
  final String bookId, title, library;
  final List<int> pages;
  final double score;
  final String tier; // exact | stem | root (أقوى مطابقة في الحزمة)
  final String reason; // «طابق: … (حرفي/جذعي/جذري)»
  final double coverage;
  const RawHit({
    required this.bookId,
    required this.title,
    required this.library,
    required this.pages,
    required this.score,
    required this.tier,
    this.reason = '',
    this.coverage = 1,
  });
}

class LibraryIndexService implements LibrarySearchService {
  LibraryIndexService({required this.manifest});

  final IndexManifest manifest;

  /// حد أقصى للمرشحات قبل جلب النصوص.
  static const int candidates = 24;

  /// هل الملفات كلها على الجهاز؟
  Future<bool> ready() => IndexStore.isComplete(manifest);

  @override
  Future<List<LibrarySearchHit>> search(String query,
      {LibrarySearchFilter filter = const LibrarySearchFilter(), int limit = 40}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final words = queryWordsOf(q);
    if (words.isEmpty) return const [];
    final norms = <String>[];
    final stems = <String>[];
    final roots = <String>[];
    for (final w in words) {
      if (!norms.contains(w.literal)) norms.add(w.literal);
      if (w.stem.isNotEmpty && !stems.contains(w.stem)) stems.add(w.stem);
      if (w.root.isNotEmpty && !roots.contains(w.root)) roots.add(w.root);
    }

    final paths = <String>[];
    for (final a in manifest.aggregates) {
      final f = await IndexStore.packFile(a.name);
      if (!await f.exists()) continue;
      paths.add(f.path);
    }
    if (paths.isEmpty) throw const LibrarySearchException('فهرس البحث غير منزّل');

    final raw = await Isolate.run(() => searchPacks(paths, words, candidates));
    if (raw.isEmpty) return const [];
    final books = await IndexStore.bookUrls();

    // جلب النص: الصفحة والمقتطف الحقيقيان.
    final out = <LibrarySearchHit>[];
    for (final h in raw) {
      if (out.length >= limit) break;
      final title = h.title.isNotEmpty ? h.title : (manifest.bookIndex[h.bookId]?.title ?? h.bookId);
      final library = h.library.isNotEmpty ? h.library : (manifest.bookIndex[h.bookId]?.library ?? '');
      if (filter.library != null && filter.library!.isNotEmpty && library != filter.library) continue;
      if (filter.author != null && filter.author!.isNotEmpty && library != filter.author) continue;
      final pages = await BookTextStore.load(h.bookId);
      if (pages == null || pages.isEmpty) continue;
      final spot = BookTextStore.locate(
        pages,
        norms: norms,
        stems: stems,
        roots: roots,
        onlyPages: h.pages,
      );
      final hit = spot ??
          BookTextStore.locate(pages, norms: norms, stems: stems, roots: roots);
      if (hit == null) continue;
      final pub = books[h.bookId];
      out.add(LibrarySearchHit(
        bookId: h.bookId,
        bookTitle: title,
        author: library,
        library: library,
        page: hit.page,
        snippet: hit.snippet,
        matchStart: hit.start,
        matchEnd: hit.end,
        format: pub?.format ?? 'pdf',
        bookUrl: pub?.url ?? '',
        reason: h.reason,
        coverage: h.coverage,
      ));
    }
    return out;
  }

  @override
  Future<List<String>> libraries() async {
    final set = <String>{};
    for (final b in manifest.bookIndex.values) {
      if (b.library.trim().isNotEmpty) set.add(b.library.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  @override
  Future<List<String>> authors() => libraries();
}

/// بحث خام في ملفات مجمّعة — دالة عليا لأنها تُنادى داخل isolate.
List<RawHit> searchPacks(List<String> paths, List<QueryWord> words, int limit) {
  final out = <RawHit>[];
  for (final p in paths) {
    PackIndex idx;
    try {
      idx = PackIndex.fromGzip(File(p).readAsBytesSync());
    } catch (e) {
      quietCatch(e);
      continue;
    }
    final hits = idx.searchWords(words, limit: limit);
    for (final h in hits) {
      final best = h.reasons.isEmpty ? null : h.reasons.reduce((a, b) => a.weight >= b.weight ? a : b);
      out.add(RawHit(
        bookId: h.bookId,
        title: h.title,
        library: h.library,
        pages: h.pages,
        score: h.score,
        tier: switch (best?.how) { 'حرفي' => 'exact', 'جذعي' => 'stem', 'جذري' => 'root', _ => 'exact' },
        reason: matchReasonLine(h.reasons),
        coverage: h.coverage,
      ));
    }
  }
  // الأعلى صلة أولًا، والمطابقة الحرفية قبل الجذرية عند تساوي التقريب.
  out.sort((a, b) {
    if (a.tier != b.tier) {
      const rank = {'exact': 0, 'stem': 1, 'root': 2};
      return (rank[a.tier] ?? 3).compareTo(rank[b.tier] ?? 3);
    }
    return b.score.compareTo(a.score);
  });
  return out.take(limit).toList();
}
