/// «الإجابة من مكتبتي»: يجمع نصوص صفحات من كتب المستخدم نفسها، بنصّها لا
/// بصياغة، ومعها الكتاب والمؤلف والصفحة. لا يخترع نصًّا ولا يجيب من خارج
/// المكتبة حين لا يجد شيئًا.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import '../core/log.dart';
import 'library_local.dart';
import 'library_search.dart';
import 'library_store.dart';

/// مقطع حقيقي من صفحة كتاب: النص كما هو في الصفحة.
class LibraryPassage {
  final String bookId, title, author;
  final int page;
  final String text;
  const LibraryPassage({required this.bookId, required this.title, required this.author, required this.page, required this.text});

  /// سطر الاستشهاد: الكتاب — المؤلف — الصفحة.
  String get citation => '«$title» — $author — ص $page';
}

/// نصوص الصفحات المنشورة (مشروع asfar-ocr): ملف لكل كتاب بصيغة
/// `{"p": رقم الصفحة, "t": نص الصفحة}` سطرًا سطرًا. تُجلب عند الحاجة فقط،
/// فملفات PDF في الكتالوج ممسوحة بلا طبقة نص (مقيسة: صفحة من كتاب حقيقي = ٠ حرف).
class BookTextSource {
  static const repo = 'https://github.com/Mustafa7310/asfar-ocr/releases/download';
  static const mapBase = 'https://raw.githubusercontent.com/Mustafa7310/asfar-index/main/online4';

  /// حدّ أمان للتنزيل الكامل: كتاب أكبر من ده لا يُنزَّل كاملًا لصفحتين.
  static const maxBytes = 6 * 1024 * 1024;

  /// سقف صفحات في التنزيل المتدفّق، حماية من ملف ضخم بلا الصفحة المطلوبة.
  static const maxStreamLines = 200000;

  Map<String, String>? _map;

  Future<Map<String, String>> map() async {
    final m = _map;
    if (m != null) return m;
    final f = await _cacheFile('texts_map.json.gz');
    if (!await f.exists()) {
      final r = await http.get(Uri.parse('$mapBase/texts_map.json.gz')).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return _map = const {};
      await f.parent.create(recursive: true);
      await f.writeAsBytes(r.bodyBytes, flush: true);
    }
    final j = jsonDecode(utf8.decode(gzip.decode(await f.readAsBytes()))) as Map;
    return _map = {for (final e in (j['books'] as Map).entries) '${e.key}': '${e.value}'};
  }

  Future<File> _cacheFile(String name) async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/online-index/$name');
  }

  Future<File> _pageCache(String bookId) => _cacheFile('ocr-pages/$bookId.jsonl');

  /// الصفحات المحفوظة سابقًا من الكتاب (ملف صغير: صفحة ونصها).
  Future<Map<int, String>> _cachedPages(String bookId) async {
    final out = <int, String>{};
    try {
      final f = await _pageCache(bookId);
      if (!await f.exists()) return out;
      for (final line in const LineSplitter().convert(await f.readAsString())) {
        final i = line.indexOf('\t');
        if (i <= 0) continue;
        final p = int.tryParse(line.substring(0, i));
        final t = line.substring(i + 1).trim();
        if (p != null && t.isNotEmpty) out[p] = t;
      }
    } catch (e) {
      quietCatch(e);
    }
    return out;
  }

  Future<void> _savePages(String bookId, Map<int, String> pages) async {
    try {
      final f = await _pageCache(bookId);
      await f.parent.create(recursive: true);
      final keys = pages.keys.toList()..sort();
      await f.writeAsString(keys.map((k) => '$k\t${pages[k]!.replaceAll(RegExp(r'[\r\n]+'), ' ')}').join('\n'), flush: true);
    } catch (e) {
      quietCatch(e);
    }
  }

  /// صفحات محددة من كتاب: المحفوظ أولًا، ثم تنزيل متدفّق يتوقف عند اكتمال
  /// المطلوب (فلا يُنزَّل كتاب ٣٠ م.ب لصفحتين في أوله)، ثم تنزيل كامل محدود
  /// بـ[maxBytes] كاحتياط لو فشل التدفّق.
  Future<Map<int, String>> pages(String bookId, Set<int> want) async {
    if (want.isEmpty) return const {};
    final rel = (await map())[bookId];
    if (rel == null) return const {};
    final cached = await _cachedPages(bookId);
    final out = <int, String>{
      for (final p in want)
        if ((cached[p] ?? '').isNotEmpty) p: cached[p]!,
    };
    final missing = want.difference(out.keys.toSet());
    if (missing.isEmpty) return out;
    final url = Uri.parse('$repo/$rel/$bookId.jsonl.gz');
    var got = <int, String>{};
    try {
      got = await _streamPages(url, missing);
    } catch (e) {
      quietCatch(e);
    }
    if (got.isEmpty) {
      try {
        got = await _bufferedPages(url, missing);
      } catch (e) {
        quietCatch(e);
      }
    }
    if (got.isNotEmpty) {
      out.addAll(got);
      await _savePages(bookId, {...cached, ...got});
    }
    return out;
  }

  /// تنزيل متدفّق: يفكّ gz وهو بينزل ويقرأ سطرًا سطرًا، ويقطع الاتصال أول ما
  /// تكتمل الصفحات المطلوبة.
  Future<Map<int, String>> _streamPages(Uri url, Set<int> want) async {
    final out = <int, String>{};
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(url);
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return out;
      var lines = 0;
      final stream = res
          .cast<List<int>>()
          .transform(gzip.decoder)
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final line in stream.timeout(const Duration(seconds: 60))) {
        if (++lines > maxStreamLines) break;
        if (line.isEmpty) continue;
        final o = jsonDecode(line);
        if (o is! Map) continue;
        final p = int.tryParse('${o['p']}');
        if (p == null || !want.contains(p)) continue;
        final t = '${o['t'] ?? ''}'.trim();
        if (t.isNotEmpty) out[p] = t;
        if (out.length == want.length) break;
      }
    } finally {
      client.close(force: true);
    }
    return out;
  }

  /// احتياط: تنزيل كامل ثم فكّ، بحدّ [maxBytes].
  Future<Map<int, String>> _bufferedPages(Uri url, Set<int> want) async {
    final head = await http.head(url).timeout(const Duration(seconds: 15));
    final len = int.tryParse(head.headers['content-length'] ?? '') ?? 0;
    if (len > maxBytes) return const {};
    final r = await http.get(url).timeout(const Duration(seconds: 45));
    if (r.statusCode != 200 || r.bodyBytes.length > maxBytes) return const {};
    return parseOcrPages(r.bodyBytes, want);
  }
}

/// يستخرج صفحات محددة من ملف نص كتاب (gz يحوي سطر JSON لكل صفحة).
/// لا يفكّ إلا ما يلزم ويقف عند اكتمال المطلوب.
Map<int, String> parseOcrPages(List<int> gzBytes, Set<int> want) {
  final out = <int, String>{};
  if (want.isEmpty) return out;
  final List<int> bytes;
  try {
    bytes = gzip.decode(gzBytes);
  } catch (e) {
    quietCatch(e); // ملف تالف: لا صفحات
    return out;
  }
  for (final line in const LineSplitter().convert(utf8.decode(bytes, allowMalformed: true))) {
    if (line.isEmpty) continue;
    final o = jsonDecode(line);
    if (o is! Map) continue;
    final p = int.tryParse('${o['p']}');
    if (p == null || !want.contains(p)) continue;
    final t = '${o['t'] ?? ''}'.trim();
    if (t.isNotEmpty) out[p] = t;
    if (out.length == want.length) break;
  }
  return out;
}

/// المصدر الوحيد المستعمل في التطبيق.
BookTextSource bookTexts = BookTextSource();

/// نصّ حول أول موضع لكلمة من السؤال، وإلا أول [window] حرفًا.
String passageWindow(String full, List<String> terms, int window) {
  final t = full.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (t.length <= window) return t;
  var at = -1;
  for (final w in terms) {
    if (w.length < 3) continue;
    final i = t.indexOf(w);
    if (i >= 0 && (at < 0 || i < at)) at = i;
  }
  if (at < 0) at = 0;
  var start = at - window ~/ 3;
  if (start < 0) start = 0;
  var end = start + window;
  if (end > t.length) {
    end = t.length;
    start = end - window < 0 ? 0 : end - window;
  }
  return t.substring(start, end);
}

/// صفحات المكتبة التي تجيب عن [question]، بنصوصها الحقيقية.
/// فشل كتاب واحد لا يُسقط الباقي، ولا يُعاد نصّ لم يُقرأ.
Future<List<LibraryPassage>> libraryPassages(
  String question, {
  int limit = 12,
  int maxBooks = 3,
  int perBook = 2,
  int window = 900,
}) async {
  final q = question.trim();
  if (q.length < 3) return const [];
  List<LibrarySearchHit> hits;
  try {
    hits = await LibrarySearch.current.search(q, limit: limit);
  } catch (e) {
    quietCatch(e);
    return const [];
  }
  // لا شواهد إلا بتغطية معقولة لكلمات السؤال: صفحة تطابق جذر كلمة واحدة
  // نادرة ليست جوابًا، وهذا ما كان يمرّر شواهد لا علاقة لها بالسؤال.
  final usable = hits.where((h) => h.coverage >= 0.5).toList();
  if (usable.isEmpty) return const [];
  final byBook = <String, List<LibrarySearchHit>>{};
  for (final h in usable) {
    (byBook[h.bookId] ??= <LibrarySearchHit>[]).add(h);
  }
  final terms = q.split(RegExp(r'\s+')).where((w) => w.length >= 3).toList();
  final out = <LibraryPassage>[];
  for (final entry in byBook.entries.take(maxBooks)) {
    final list = entry.value;
    // المستند في الفهرس حزمة صفحات: نطلب صفحات المرشحين كلها ونختار صفحة الكلمة.
    final want = <int>{
      for (final h in list.take(perBook)) ...(h.pages.isEmpty ? [h.page] : h.pages),
    };
    Map<int, String> texts = const {};
    try {
      // ١) نصوص الصفحات المنشورة (OCR): النص الحقيقي الذي قرأه الفهرس نفسه.
      texts = await bookTexts.pages(entry.key, want);
    } catch (e) {
      quietCatch(e);
    }
    // ٢) احتياط أخير: طبقة نص الـPDF إن كانت الصفحة منها ولم يوجد ملف نص.
    if (texts.isEmpty) texts = await _pdfPages(list, want);
    for (final h in list.take(perBook)) {
      final pg = _pickPage(texts, h, terms);
      if (pg == null) continue;
      final full = texts[pg]!.trim();
      out.add(LibraryPassage(bookId: h.bookId, title: h.bookTitle, author: h.author, page: pg, text: passageWindow(full, terms, window)));
    }
  }
  return out;
}

/// الصفحة التي تغطي أكثر كلمات السؤال داخل المستند. تُرفض الصفحة التي لا
/// تغطي معظم الكلمات: صفحة فيها كلمة واحدة من سؤال من أربع ليست جوابًا.
int? _pickPage(Map<int, String> texts, LibrarySearchHit h, List<String> terms) {
  final pages = h.pages.isEmpty ? [h.page] : h.pages;
  final words = <String>{for (final w in terms) if (w.length >= 3) w};
  if (words.isEmpty) {
    for (final p in pages) {
      if ((texts[p] ?? '').trim().isNotEmpty) return p;
    }
    return null;
  }
  final need = words.length <= 1 ? 1 : (words.length * 0.6).ceil();
  int? best;
  var bestHits = 0;
  for (final p in pages) {
    final t = texts[p];
    if (t == null || t.isEmpty) continue;
    final n = t.replaceAll(RegExp(r'\s+'), ' ');
    var c = 0;
    for (final w in words) {
      if (n.contains(w)) c++;
    }
    if (c > bestHits) {
      bestHits = c;
      best = p;
    }
  }
  return bestHits >= need ? best : null;
}

/// احتياط: نصوص الصفحات من طبقة نص الـPDF نفسها (كثير من كتب الكتالوج ممسوحة
/// بلا طبقة نص، فترجع فاضية ونتخطاها).
Future<Map<int, String>> _pdfPages(List<LibrarySearchHit> list, Set<int> want) async {
  final out = <int, String>{};
  PdfDocument? doc;
  try {
    doc = await _open(list.first);
    if (doc == null) return out;
    for (final p in want) {
      if (p < 1 || p > doc.pages.length) continue;
      final t = await doc.pages[p - 1].loadText();
      final full = (t?.fullText ?? '').trim();
      if (full.isNotEmpty) out[p] = full;
    }
  } catch (e) {
    quietCatch(e);
  } finally {
    doc?.dispose();
  }
  return out;
}

/// يفتح الكتاب للقراءة: الملف على الجهاز إن وُجد، وإلا الرابط المنشور بأجزاء.
Future<PdfDocument?> _open(LibrarySearchHit h) async {
  final local = LibraryLocal.find(h.bookTitle);
  if (local != null) {
    try {
      final f = await LibraryStore.getBlob('book', '${local['id']}');
      if (f != null && await f.exists()) return PdfDocument.openFile(f.path);
    } catch (e) {
      quietCatch(e);
    }
  }
  if (h.bookUrl.isEmpty) return null;
  return PdfDocument.openUri(Uri.parse(h.bookUrl), preferRangeAccess: true, useProgressiveLoading: true);
}

/// نصّ الإجابة المفروض على النموذج: الشواهد الحقيقية وقواعد الالتزام بها.
String libraryPrompt(List<LibraryPassage> passages) {
  if (passages.isEmpty) return '';
  final b = StringBuffer()
    ..writeln('# الإجابة من مكتبة المستخدم (وضع مُلزِم)')
    ..writeln('المصدر الوحيد المسموح هو المقاطع التالية من كتب المستخدم. لا تستعمل معرفتك العامة، ولا تخترع نصًّا أو صفحة أو مرجعًا.')
    ..writeln('انقل النصّ حرفيًا بين علامتي تنصيص عند الاقتباس، واذكر بعد كل اقتباس: «اسم الكتاب — المؤلف — ص رقم الصفحة».')
    ..writeln('إن لم تكفِ المقاطع للإجابة، قل صريحًا ما الذي لم تجده في المكتبة، ولا تُكمل من خارجها.')
    ..writeln();
  for (final p in passages) {
    b
      ..writeln('## ${p.citation}')
      ..writeln('> ${p.text}')
      ..writeln();
  }
  return b.toString();
}

/// رسالة الوضع حين لا يجد البحث شيئًا في المكتبة.
const libraryEmptyMessage = 'لم أجد في مكتبتك ما يجيب عن هذا السؤال. '
    'جرّبت البحث في نصوص كتبك كلها ولم تظهر صفحات مطابقة. '
    'جرّب ألفاظًا أخرى، أو نزّل كتبًا أكثر، أو أوقف «الإجابة من مكتبتي» ليجيب المساعد من معرفته العامة.';
