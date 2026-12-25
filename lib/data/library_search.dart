import 'dart:async';

/// بحث داخل كتب المكتبة: طبقة خدمة واحدة، فلا تتغير الواجهة حين يُركَّب فهرس
/// السيرفر الحقيقي، بل يتغير مصدر النتائج فقط.
///
/// العقد: [LibrarySearchService.search] يعيد نتائج مرتّبة بالصلة، كل نتيجة تحمل
/// معرّف الكتاب ورقم الصفحة والمقتطف وموضع الكلمة فيه (span) لتُميَّز في الواجهة.
/// الفشل يُرمى [LibrarySearchException] لتظهر حالة «فشل الاتصال» مع إعادة المحاولة.

/// نتيجة واحدة: كتاب وصفحة ومقتطف.
class LibrarySearchHit {
  final String bookId;
  final String bookTitle;
  final String author;
  final String library;
  final int page;

  /// مقتطف حوالين الكلمة كما يعيده الفهرس.
  final String snippet;

  /// موضع الكلمة داخل [snippet] (بداية، نهاية) بالوحدات النصية.
  final int matchStart;
  final int matchEnd;

  /// الصيغة: pdf أو نص (epub/docx/cbz…) — تحدّد كيف يُفتح الكتاب على الصفحة.
  final String format;

  /// رابط الملف المنشور لفتح الكتاب على صفحته حين لا يكون الملف على الجهاز.
  final String bookUrl;

  const LibrarySearchHit({
    required this.bookId,
    required this.bookTitle,
    required this.author,
    required this.library,
    required this.page,
    required this.snippet,
    required this.matchStart,
    required this.matchEnd,
    this.format = 'pdf',
    this.bookUrl = '',
  });

  bool get isPdf => format.toLowerCase() == 'pdf';
}

/// فلتر اختياري: مكتبة أو مؤلف.
class LibrarySearchFilter {
  final String? library;
  final String? author;
  const LibrarySearchFilter({this.library, this.author});
  bool get isEmpty => (library ?? '').isEmpty && (author ?? '').isEmpty;
  LibrarySearchFilter copyWith({String? library, String? author, bool clear = false}) => clear
      ? const LibrarySearchFilter()
      : LibrarySearchFilter(library: library ?? this.library, author: author ?? this.author);
}

/// فشل البحث: تعرضه الواجهة كحالة خطأ مع إعادة محاولة.
class LibrarySearchException implements Exception {
  final String message;
  const LibrarySearchException(this.message);
  @override
  String toString() => message;
}

abstract class LibrarySearchService {
  /// بحث نصي في كل الكتب. [limit] أقصى عدد نتائج.
  Future<List<LibrarySearchHit>> search(String query, {LibrarySearchFilter filter = const LibrarySearchFilter(), int limit = 40});

  /// قيم الفلتر المتاحة (المكتبات ثم المؤلفون).
  Future<List<String>> libraries();
  Future<List<String>> authors();
}

/// الخدمة الحالية للتطبيق: تُركَّب بعد تنزيل فهرس البحث.
/// قبل التنزيل تُرمى [LibrarySearchException] فتظهر حالة «الفهرس غير منزّل».
class LibrarySearch {
  static LibrarySearchService? service;

  static LibrarySearchService get current =>
      service ?? (throw const LibrarySearchException('فهرس البحث غير منزّل'));
}
