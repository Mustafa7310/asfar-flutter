/// مانيفست فهرس البحث المنشور (`index-v1` في مستودع asfar-ocr).
///
/// `index.json` هو العقد: قائمة الملفات المجمّعة بأحجامها وبصماتها، وبيانات كل
/// كتاب (العنوان والمكتبة والصفحات). لا نص داخل الفهرس: النص يُجلب من إصدارات
/// `ocr-v1-sNN` عند فتح نتيجة.
library;

import 'dart:convert';

/// مضيف الإصدارات الثابتة.
class IndexUrls {
  static const repo = 'Mustafa7310/asfar-ocr';
  static const release = 'index-v1';
  static const base = 'https://github.com/$repo/releases/download';
  static String manifest() => '$base/$release/index.json';
  static String aggregate(String name) => '$base/$release/$name';

  /// ملف نص كتاب داخل إصدار OCR: `ocr-v1-sNN/<id>.jsonl.gz`.
  static String bookText(String bookId, int shard) =>
      '$base/ocr-v1-s${shard.toString().padLeft(2, '0')}/${Uri.encodeComponent(bookId)}.jsonl.gz';

  /// عدد شوارد OCR المنشورة.
  static const ocrShards = 20;

  /// مانيفست الكتب: يربط معرّف الكتاب في الفهرس بملف PDF/EPUB المنشور.
  /// ١٠٢٠ كتابًا، ١٠٠٪ منها موجودة (تحقّقت: ١٠٢٠/١٠٢٠).
  static const bookManifest =
      'https://raw.githubusercontent.com/Mustafa7310/asfar-ocr/main/manifest/manifest.json';
}

/// ملف مجمّع واحد (١٠٠ كتاب).
class AggregatePart {
  final String name;
  final int bytes;
  final String sha256;
  final int books;
  const AggregatePart({required this.name, required this.bytes, required this.sha256, this.books = 0});
}

/// كتاب في الفهرس.
class BookEntry {
  final String id, title, library;
  final int pages;
  const BookEntry({required this.id, required this.title, required this.library, this.pages = 0});
}

/// المانيفست كاملًا.
class IndexManifest {
  final int schema, books, pages, chunks;
  final List<AggregatePart> aggregates;
  final Map<String, BookEntry> bookIndex;

  const IndexManifest({
    required this.schema,
    required this.books,
    required this.pages,
    required this.chunks,
    required this.aggregates,
    required this.bookIndex,
  });

  int get totalBytes => aggregates.fold(0, (a, b) => a + b.bytes);

  /// إجمالي ما سيُنزَّل: المانيفست + الملفات المجمّعة.
  int get downloadBytes => totalBytes;

  static IndexManifest? parse(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return null;
      final parts = <AggregatePart>[];
      for (final a in (j['aggregates'] as List? ?? const [])) {
        if (a is! Map) continue;
        final file = '${a['file'] ?? ''}';
        final name = file.split('/').last;
        if (name.isEmpty) continue;
        parts.add(AggregatePart(
          name: name,
          bytes: (a['bytes'] as num?)?.toInt() ?? 0,
          sha256: '${a['sha256'] ?? ''}',
          books: (a['books'] as num?)?.toInt() ?? 0,
        ));
      }
      final books = <String, BookEntry>{};
      final bi = j['book_index'];
      if (bi is Map) {
        for (final e in bi.entries) {
          final v = e.value;
          if (v is! Map) continue;
          books['${e.key}'] = BookEntry(
            id: '${e.key}',
            title: '${v['title'] ?? ''}',
            library: '${v['library'] ?? ''}',
            pages: (v['pages'] as num?)?.toInt() ?? 0,
          );
        }
      }
      if (parts.isEmpty) return null;
      return IndexManifest(
        schema: (j['schema'] as num?)?.toInt() ?? 0,
        books: (j['books'] as num?)?.toInt() ?? books.length,
        pages: (j['pages'] as num?)?.toInt() ?? 0,
        chunks: (j['chunks'] as num?)?.toInt() ?? 0,
        aggregates: parts,
        bookIndex: books,
      );
    } catch (e) {
      return null;
    }
  }
}

/// حجم مقروء للمستخدم.
String sizeText(int bytes) {
  if (bytes >= 1048576) return '${(bytes / 1048576).toStringAsFixed(1)} م.ب';
  if (bytes >= 1024) return '${(bytes / 1024).round()} ك.ب';
  return '$bytes بايت';
}
