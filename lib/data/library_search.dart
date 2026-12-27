import 'dart:async';

import 'library_online.dart';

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

  /// سبب المطابقة كما يُعرض للمستخدم: «طابق: الصلاة (حرفي)، صبر (جذر)».
  final String reason;

  /// نسبة كلمات السؤال التي طابقت في هذه الصفحة (٠–١). صفر = غير محسوبة.
  final double coverage;

  /// صفحات المستند المطابق في الفهرس (حزمة من الصفحات). [page] أولها،
  /// والصفحة الدقيقة تُحدَّد من نصها.
  final List<int> pages;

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
    this.reason = '',
    this.coverage = 0,
    this.pages = const [],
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

/// الخدمة الحالية للتطبيق: الفهرس المنزَّل إن وُجد، وإلا البحث الأونلاين على
/// الفهرس المقسّم — فالبحث يعمل بلا تنزيل، والتنزيل يبقى اختياريًا للأوفلاين.
class LibrarySearch {
  static LibrarySearchService? service;

  static LibrarySearchService get current => service ?? online;

  /// خدمة الأونلاين (تُبنى عند أول بحث، فلا يُقرأ ملف عند الإقلاع).
  static LibrarySearchService online = _LazyOnline();

  /// هل هناك فهرس منزَّل الآن؟
  static bool get offlineReady => service != null;
}

/// تأخير بناء خدمة الأونلاين إلى أول استعمال.
class _LazyOnline implements LibrarySearchService {
  LibrarySearchService? _real;
  LibrarySearchService get _s => _real ??= OnlineLibrarySearch();

  @override
  Future<List<LibrarySearchHit>> search(String query,
          {LibrarySearchFilter filter = const LibrarySearchFilter(), int limit = 40}) =>
      _s.search(query, filter: filter, limit: limit);

  @override
  Future<List<String>> libraries() => _s.libraries();

  @override
  Future<List<String>> authors() => _s.authors();
}
