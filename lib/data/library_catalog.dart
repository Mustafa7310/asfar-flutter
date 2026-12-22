import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/num_safe.dart';

/// كتالوج المكتبة: مكتبات المؤلفين والأقسام، ولكل مكتبة كتبها.
/// البيانات لا الكود: يُقرأ من المستودع ويُخزَّن على الجهاز، والمرفق مع التطبيق للصور فقط.
/// جزء من ملف كبير قُسِّم على أصول متعددة في الإصدار (حد GitHub جيجابايتان للأصل).
/// التطبيق ينزّل الأجزاء بالترتيب ويلصقها في ملف واحد، فلا يرى المستخدم التقسيم.
class LibraryPart {
  final String url, asset;
  final int bytes;
  const LibraryPart({required this.url, required this.asset, required this.bytes});
}

class LibraryBook {
  final String id, title, filename, format, state, path, cover, link, rights, linkStatusAr;
  /// مصغّرة أول صفحة من الملف نفسه، مولَّدة مرة على الخادم (WebP بعرض ٣٦٠).
  /// تُعرض قبل التنزيل، وتُخزَّن على الجهاز، ثم تُستبدل بأول صفحة من الملف المنزَّل.
  final String thumb;
  final double sizeMb;
  final int pages;
  final List<LibraryPart> parts;
  /// لا نسخة مقروءة موثّقة: تُعرض البطاقة باهتة بوسم «غير متوفر حالياً» ولا تُفتح.
  final bool unavailable;
  final String unavailableNote;
  const LibraryBook({
    required this.id, required this.title, required this.filename, required this.format,
    required this.state, required this.path, required this.cover, required this.link,
    required this.rights, required this.linkStatusAr, required this.sizeMb, required this.pages,
    this.thumb = '',
    this.parts = const [], this.unavailable = false, this.unavailableNote = '',
  });

  /// ما لا يُعرض كتابًا قابلًا للفتح: المحجوب والمغلق.
  bool get hidden => state == 'unavailable';
  bool get openable => !hidden && state != 'closed' && !unavailable;
  bool get hasLink => link.trim().isNotEmpty && link.startsWith('http');
  /// ملف مقسّم أجزاء: يُنزَّل ويُلصق في ملف واحد على الجهاز.
  bool get hasParts => parts.length > 1;
  /// كل روابط التنزيل: الجزء الأول هو الرابط العام، والباقي في parts.
  List<String> get downloadUrls => hasParts ? [for (final p in parts) p.url] : (hasLink ? [link] : const []);
}

/// مسار الغلاف داخل المرفقات: الكتالوج يكتب authors/س/ملف.jpg، والمرفق assets/covers/س/ملف.jpg.
/// لا غلاف مخترع: ما ليس له صورة يعيد null فيُعرض العنوان.
String? coverAsset(LibraryBook b) {
  final c = b.cover.trim();
  if (c.isEmpty || !c.toLowerCase().endsWith('.jpg')) return null;
  final parts = c.split('/').where((x) => x.isNotEmpty && x != 'covers').toList();
  if (parts.length < 2) return null;
  return 'assets/covers/${parts.join('/')}';
}

class LibraryEntry {
  final String id, kind, name, bio, image, imageStatus;
  final List<MapEntry<String, String>> links;
  final List<LibraryBook> books;
  final int bookCount, otherCount;
  const LibraryEntry({
    required this.id, required this.kind, required this.name, required this.bio, required this.image,
    required this.imageStatus, required this.links, required this.books, required this.bookCount, required this.otherCount,
  });
  bool get isAuthor => kind == 'author';
  List<LibraryBook> get visibleBooks => [for (final b in books) if (!b.hidden) b];
}

class LibraryCatalog {
  final int version;
  final List<LibraryEntry> libraries;
  final String origin;
  const LibraryCatalog(this.libraries, {this.version = 0, this.origin = 'cache'});

  static const remoteUrl =
      'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/libraries.json';

  static Future<File> _cache() async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory('${d.path}/packs');
    await dir.create(recursive: true);
    return File('${dir.path}/libraries.json');
  }

  /// هل هذا القسم هو «اقتباساتي»؟ (له تبويبه الخاص، ولا يُعرض بين الكتب)
  static bool _isQuotesSection(Map l) {
    final id = '${l['id'] ?? ''}'.trim();
    final name = '${l['name'] ?? ''}'.trim();
    final kind = '${l['kind'] ?? ''}'.trim().toLowerCase();
    if (id == 'section-اقتباساتي' || id == 'اقتباساتي') return true;
    if (kind == 'quotes' || kind == 'quote' || kind == 'اقتباسات') return true;
    if (name == 'اقتباساتي') return true;
    return false;
  }

  static LibraryCatalog parse(String raw, {String origin = 'cache'}) {
    final doc = jsonDecode(raw) as Map<String, dynamic>;
    final out = <LibraryEntry>[];
    for (final l in (doc['libraries'] as List? ?? const [])) {
      if (l is! Map) continue;
      // قسم «اقتباساتي» ليس مكتبة كتب: لا يظهر في «كتبي» ولو جاء في نسخة قديمة.
      if (_isQuotesSection(l)) continue;
      final books = <LibraryBook>[];
      for (final b in (l['books'] as List? ?? const [])) {
        if (b is! Map) continue;
        final title = '${b['title'] ?? ''}'.trim();
        if (title.isEmpty) continue;
        books.add(LibraryBook(
          id: '${b['id'] ?? title}',
          title: title,
          filename: '${b['filename'] ?? ''}',
          format: '${b['format'] ?? ''}',
          state: '${b['state'] ?? 'saved'}',
          path: '${b['path'] ?? ''}',
          cover: '${b['cover'] ?? ''}',
          thumb: '${b['thumb'] ?? ''}',
          link: '${b['link'] ?? ''}',
          rights: '${b['rights'] ?? ''}',
          linkStatusAr: '${b['link_status_ar'] ?? ''}',
          sizeMb: asDouble(b['size_mb']),
          pages: asInt(b['pages']),
          unavailable: b['unavailable'] == true,
          unavailableNote: '${b['unavailable_note'] ?? ''}',
          parts: [
            for (final q in (b['parts'] as List? ?? const []))
              if (q is Map && '${q['url'] ?? ''}'.trim().startsWith('http'))
                LibraryPart(
                  url: '${q['url']}'.trim(),
                  asset: '${q['asset'] ?? ''}',
                  bytes: asInt(q['bytes']),
                ),
          ],
        ));
      }
      final links = <MapEntry<String, String>>[];
      for (final k in (l['links'] as List? ?? const [])) {
        if (k is! Map) continue;
        final url = '${k['url'] ?? ''}'.trim();
        if (!url.startsWith('http')) continue; // بريد أو نص بلا رابط لا يُفتح
        links.add(MapEntry('${k['label'] ?? 'رابط'}', url));
      }
      out.add(LibraryEntry(
        id: '${l['id'] ?? l['name']}',
        kind: '${l['kind'] ?? 'author'}',
        name: '${l['name'] ?? ''}',
        bio: '${l['bio'] ?? ''}',
        image: '${l['image'] ?? ''}',
        imageStatus: '${l['image_status'] ?? ''}',
        links: links,
        books: books,
        bookCount: asNumOrNull(l['book_count'])?.toInt() ?? books.length,
        otherCount: asInt(l['other_count']),
      ));
    }
    final totals = doc['totals'];
    final v = totals is Map ? asInt(totals['entries_total']) : 0;
    return LibraryCatalog(out, version: v, origin: origin);
  }

  static Future<LibraryCatalog?> load({http.Client? client}) async {
    LibraryCatalog? cached;
    try {
      final f = await _cache();
      if (await f.exists()) cached = parse(await f.readAsString());
    } catch (_) {}
    try {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse(remoteUrl)).timeout(const Duration(seconds: 12));
      if (client == null) c.close();
      if (r.statusCode == 200) {
        final remote = parse(utf8.decode(r.bodyBytes), origin: 'remote');
        if (remote.libraries.isNotEmpty) {
          try {
            await (await _cache()).writeAsString(utf8.decode(r.bodyBytes));
          } catch (_) {}
          return remote;
        }
      }
    } catch (_) {}
    return cached;
  }

  /// صور المؤلفين المرفقة: اسم المؤلف ← ملف الصورة.
  static Map<String, String>? _images;
  static Future<Map<String, String>> authorImages() async {
    if (_images != null) return _images!;
    try {
      final raw = await rootBundle.loadString('assets/authors/index.json');
      _images = {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      _images = {};
    }
    return _images!;
  }

  List<LibraryEntry> get authors => [for (final l in libraries) if (l.isAuthor && l.visibleBooks.isNotEmpty) l];
  List<LibraryEntry> get sections => [for (final l in libraries) if (!l.isAuthor && l.visibleBooks.isNotEmpty) l];
}
