/// بحث المكتبة أونلاين: نفس واجهة [LibrarySearchService] لكن النتائج من الفهرس
/// المقسّم على الشبكة، فلا حاجة لتنزيل الفهرس (٧١٫٨ م.ب) لمجرد البحث. التنزيل
/// يبقى اختياريًا لمن يريد البحث بلا إنترنت.
library;

import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'library_search.dart';
import 'search_index/ar_norm.dart';
import 'search_index/online_index.dart';

/// جذر فهرس البحث الأونلاين (مرفوع مرة واحدة؛ تحديث الفهرس = إصدار جديد).
const onlineIndexBase = 'https://raw.githubusercontent.com/Mustafa7310/asfar-index/main/online4';

class OnlineLibrarySearch implements LibrarySearchService {
  OnlineLibrarySearch({OnlineIndex? index}) : _index = index;

  OnlineIndex? _index;
  List<Map<String, dynamic>>? _books;

  Future<OnlineIndex> _idx() async {
    final i = _index;
    if (i != null) return i;
    final dir = await getApplicationSupportDirectory();
    return _index = OnlineIndex(base: onlineIndexBase, cacheDir: Directory('${dir.path}/online-index'));
  }

  /// ألفاظ الاستعلام بنفس تطبيع الفهرس: الحرفي، والجذعي، والجذري.
  static List<String> termsOf(String query) {
    final out = <String>{};
    for (final w in arTokens(query)) {
      final n = arNormalize(w);
      if (n.isNotEmpty) out.add(n);
      final s = arStem(w);
      if (s.isNotEmpty) out.add(s);
      final r = arRootKey(w);
      if (r.isNotEmpty) out.add(r);
    }
    return out.toList();
  }

  @override
  Future<List<LibrarySearchHit>> search(String query,
      {LibrarySearchFilter filter = const LibrarySearchFilter(), int limit = 40}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final words = queryWordsOf(q);
    if (words.isEmpty) return const [];
    final idx = await _idx();
    final hits = await idx.searchWords(words, limit: limit * 3, minCoverage: 0.34);
    final books = _books ??= await idx.books();
    final out = <LibrarySearchHit>[];
    for (final h in hits) {
      if (h.book < 0 || h.book >= books.length) continue;
      final b = books[h.book];
      final lib = '${b['library'] ?? ''}';
      final title = '${b['title'] ?? ''}';
      if ((filter.library ?? '').isNotEmpty && lib != filter.library) continue;
      if ((filter.author ?? '').isNotEmpty && lib != filter.author) continue;
      out.add(LibrarySearchHit(
        bookId: '${b['id'] ?? ''}',
        bookTitle: title,
        author: lib,
        library: lib,
        page: h.page,
        // المقتطف يحتاج نص الصفحة، وهو في ملف الكتاب لا في الفهرس: يُترك فارغًا
        // ويُفتح الكتاب على الصفحة نفسها، فلا يُخترع نص.
        snippet: '',
        matchStart: 0,
        matchEnd: 0,
        format: title.toLowerCase().endsWith('.epub') ? 'epub' : 'pdf',
        bookUrl: '${b['url'] ?? ''}',
        coverage: h.coverage,
        reason: matchReasonLine(h.reasons),
        pages: h.pages,
      ));
      if (out.length >= limit) break;
    }
    return out;
  }

  @override
  Future<List<String>> libraries() async {
    final idx = await _idx();
    final books = _books ??= await idx.books();
    final s = <String>{for (final b in books) if ('${b['library'] ?? ''}'.isNotEmpty) '${b['library']}'};
    return s.toList()..sort();
  }

  @override
  Future<List<String>> authors() async => libraries();
}
