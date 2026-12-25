/// نص كتاب من إصدارات `ocr-v1-sNN`، واستخراج الصفحة والمقتطف من البحث.
///
/// الملف: `<bookId>.jsonl.gz`، كل سطر `{"p": رقم الصفحة, "t": نصها}`.
/// الفهرس لا يحمل نصًا، فالنص يُجلب عند فتح نتيجة ويُخزَّن على الجهاز.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/log.dart';
import 'ar_norm.dart';
import 'index_manifest.dart';
import 'index_store.dart';

/// صفحة واحدة من كتاب.
class BookPage {
  final int page;
  final String text;
  const BookPage(this.page, this.text);
}

/// موضع مطابقة داخل كتاب.
class BookSpot {
  final int page;
  final String snippet;
  final int start, end; // موضع المطابقة داخل المقتطف
  const BookSpot({required this.page, required this.snippet, required this.start, required this.end});
}

class BookTextStore {
  static http.Client client = http.Client();

  /// الشاردة التي وُجد فيها كل كتاب (كاش في الذاكرة + ملف).
  static final Map<String, int> _shardOf = {};

  static Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/search_index/text');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> _cacheFile(String bookId) async =>
      File('${(await _dir()).path}/${bookId.replaceAll(RegExp(r'[^\w.-]'), '_')}.jsonl.gz');

  static Future<File> _shardMapFile() async {
    final d = await IndexStore.dir();
    return File('${d.path}/shards.json');
  }

  static Future<void> _loadShardMap() async {
    if (_shardOf.isNotEmpty) return;
    try {
      final f = await _shardMapFile();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is Map) {
        j.forEach((k, v) {
          final n = v is num ? v.toInt() : int.tryParse('$v');
          if (n != null) _shardOf['$k'] = n;
        });
      }
    } catch (e) {
      quietCatch(e);
    }
  }

  static Future<void> _saveShardMap() async {
    try {
      final f = await _shardMapFile();
      await f.writeAsString(jsonEncode(_shardOf), flush: true);
    } catch (e) {
      quietCatch(e);
    }
  }

  /// يجد الشاردة التي فيها الكتاب: يعتمد الكاش، ثم يجسّ النهايات بـHEAD.
  static Future<int> shardFor(String bookId, {http.Client? c}) async {
    await _loadShardMap();
    final known = _shardOf[bookId];
    if (known != null) return known;
    final cl = c ?? client;
    final cached = await _cacheFile(bookId);
    if (await cached.exists()) {
      // موجود محليًا: لا حاجة لمعرفة الشاردة إلا لو أردنا التحديث.
      return -1;
    }
    for (var s = 0; s < IndexUrls.ocrShards; s++) {
      try {
        final req = http.Request('HEAD', Uri.parse(IndexUrls.bookText(bookId, s)));
        final res = await cl.send(req).timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          _shardOf[bookId] = s;
          await _saveShardMap();
          return s;
        }
      } catch (e) {
        quietCatch(e);
      }
    }
    return -1;
  }

  /// يحمّل نص كتاب (من الكاش أو الشبكة) ويفكّه إلى صفحات.
  static Future<List<BookPage>?> load(String bookId, {http.Client? c}) async {
    final cl = c ?? client;
    try {
      final f = await _cacheFile(bookId);
      if (!await f.exists()) {
        final s = await shardFor(bookId, c: cl);
        if (s < 0) return null;
        final r = await cl.get(Uri.parse(IndexUrls.bookText(bookId, s))).timeout(const Duration(seconds: 40));
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) return null;
        await f.writeAsBytes(r.bodyBytes, flush: true);
      }
      final raw = await f.readAsBytes();
      final text = utf8.decode(gzip.decode(raw), allowMalformed: true);
      final pages = <BookPage>[];
      for (final line in const LineSplitter().convert(text)) {
        if (line.trim().isEmpty) continue;
        try {
          final j = jsonDecode(line);
          if (j is! Map) continue;
          final p = j['p'];
          final t = j['t'];
          final n = p is num ? p.toInt() : int.tryParse('$p');
          if (n == null || t is! String || t.trim().isEmpty) continue;
          pages.add(BookPage(n, t));
        } catch (e) {
          quietCatch(e);
        }
      }
      return pages;
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  /// أول موضع لكلمة الطلب: تمريرة حرفية على كل الصفحات، فإن لم تُوجد فتمريرة
  /// جذعية، ثم جذرية. التدرّج مقصود: لا يُعرض مقتطف من جذر بعيد بينما الكلمة
  /// نفسها موجودة في صفحة أخرى.
  static BookSpot? locate(
    List<BookPage> pages, {
    required List<String> norms,
    required List<String> stems,
    required List<String> roots,
    List<int>? onlyPages,
    int words = 14,
  }) {
    if (norms.isEmpty) return null;
    final want = onlyPages == null || onlyPages.isEmpty ? null : onlyPages.toSet();
    for (final tier in [0, 1, 2]) {
      for (final pg in pages) {
        if (want != null && !want.contains(pg.page)) continue;
        final toks = _tokenSpans(pg.text);
        for (var i = 0; i < toks.length; i++) {
          final t = toks[i];
          final n = arNormalize(t.text);
          if (n.isEmpty) continue;
          final hit = tier == 0
              ? norms.contains(n)
              : tier == 1
                  ? stems.contains(arStem(t.text))
                  : roots.contains(arRootKey(t.text));
          if (!hit) continue;
          return _window(pg, toks, i, words);
        }
      }
    }
    return null;
  }

  static BookSpot _window(BookPage pg, List<({String text, int start, int end})> toks, int i, int words) {
    final t = toks[i];
    final from = i - words < 0 ? 0 : i - words;
    final to = i + words + 1 > toks.length ? toks.length : i + words + 1;
    final startOff = toks[from].start;
    final endOff = toks[to - 1].end;
    final raw = pg.text.substring(startOff, endOff);
    final matchStart = t.start - startOff;
    final pre = from > 0 ? '…' : '';
    final post = to < toks.length ? '…' : '';
    final snippet = '$pre${raw.replaceAll(RegExp(r'\s+'), ' ')}$post';
    return BookSpot(
      page: pg.page,
      snippet: snippet,
      start: pre.length + matchStart,
      end: pre.length + matchStart + t.text.length,
    );
  }

  static List<({String text, int start, int end})> _tokenSpans(String s) {
    final out = <({String text, int start, int end})>[];
    var i = 0;
    while (i < s.length) {
      while (i < s.length && !_isWordChar(s.codeUnitAt(i))) {
        i++;
      }
      final start = i;
      while (i < s.length && _isWordChar(s.codeUnitAt(i))) {
        i++;
      }
      if (i > start) out.add((text: s.substring(start, i), start: start, end: i));
    }
    return out;
  }

  static bool _isWordChar(int c) {
    if (c >= 0x30 && c <= 0x39) return true;
    if (c >= 0x41 && c <= 0x5a) return true;
    if (c >= 0x61 && c <= 0x7a) return true;
    if (c >= 0x0621 && c <= 0x064a) return true;
    if (c >= 0x0660 && c <= 0x0669) return true;
    if (c >= 0x06f0 && c <= 0x06f9) return true;
    return false;
  }
}
