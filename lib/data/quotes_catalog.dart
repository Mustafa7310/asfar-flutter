import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// كتالوج «اقتباساتي» على نمط كتالوج المكتبة: ملف واحد يُقرأ من المستودع
/// ويُخزَّن على الجهاز، فتُضاف مجلدات الاقتباسات وصورها بلا بناء جديد.
///
/// البنية: folders [{id,name,cat,cover,note}] و images [{id,folder,name,url,bytes,source}].
/// الصور لا تُحمَّل إلا عند الطلب، وتُحفظ في مجلد الكتالوج على الجهاز كما تُحفظ الأغلفة.
class QuoteFolder {
  final String id, name, cat, cover, note;
  /// المجلد الأب داخل الشجرة نفسها كما في الملف المضغوط ('' للجذر).
  final String parent;
  final int count;
  const QuoteFolder({
    required this.id, required this.name, this.cat = '', this.cover = '',
    this.note = '', this.count = 0, this.parent = '',
  });
}

class QuoteImage {
  final String id, folder, name, url, source;
  /// مسار المجلد الفرعي داخل الملف المضغوط بأسماء عربية كما هي، و'' للجذر.
  /// هذا هو مصدر الحقيقة لبناء الشجرة.
  final String path;
  final int bytes;
  const QuoteImage({
    required this.id, required this.folder, required this.name, required this.url,
    this.bytes = 0, this.source = '', this.path = '',
  });
}

/// عقدة في شجرة مجلد اقتباسات، مبنية من مسارات الصور.
class QuoteNode {
  final String name, path;
  final List<QuoteImage> images;
  final List<QuoteNode> children;
  const QuoteNode(this.name, this.path, this.images, this.children);
  int get deepCount => images.length + children.fold<int>(0, (a, c) => a + c.deepCount);
  /// أول صورة في العقدة أو في أول مجلد فرعي فيها: غلاف البطاقة.
  QuoteImage? get cover {
    if (images.isNotEmpty) return images.first;
    for (final c in children) {
      final k = c.cover;
      if (k != null) return k;
    }
    return null;
  }
}

class QuotesCatalog {
  final int version;
  final List<QuoteFolder> folders;
  final List<QuoteImage> images;
  final String origin;
  const QuotesCatalog(this.folders, this.images, {this.version = 0, this.origin = 'cache'});

  static const remoteUrl =
      'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/quotes.json';

  bool get isEmpty => folders.isEmpty && images.isEmpty;

  List<QuoteImage> imagesOf(String folder) =>
      [for (final i in images) if (i.folder == folder) i];

  /// المجلدات الفرعية المباشرة.
  List<QuoteFolder> childrenOf(String folder) =>
      [for (final f in folders) if (f.parent == folder) f];

  /// المجلد نفسه وكل ما تحته، بترتيب العمق.
  List<QuoteFolder> subtreeOf(String folder) {
    final out = <QuoteFolder>[];
    void go(String id) {
      final me = folders.where((f) => f.id == id).firstOrNull;
      if (me != null) out.add(me);
      for (final c in childrenOf(id)) {
        go(c.id);
      }
    }
    go(folder);
    return out;
  }

  /// شجرة المجلد مبنيّة من مسارات الصور (`path`) — لا تعتمد على `subfolders`.
  /// الصور التي لا مسار لها تبقى في جذر الشجرة.
  QuoteNode treeOf(String folder) {
    final root = <String, _Node>{};
    _Node at(List<String> segs) {
      _Node n = root.putIfAbsent('', () => _Node('', ''));
      var acc = '';
      for (final s in segs) {
        acc = acc.isEmpty ? s : '$acc/$s';
        n = n.kids.putIfAbsent(s, () => _Node(s, acc));
      }
      return n;
    }

    final own = folders.where((f) => f.id == folder).firstOrNull?.name.trim() ?? '';
    for (final i in imagesOf(folder)) {
      final segs = i.path
          .split(RegExp(r'[\\/]+'))
          .map((x) => x.trim())
          .where((x) => x.isNotEmpty)
          .toList();
      // مسار يبدأ باسم المجلد نفسه لا يُكرَّر في الشجرة.
      if (segs.isNotEmpty && own.isNotEmpty && segs.first == own) segs.removeAt(0);
      at(segs).imgs.add(i);
    }
    QuoteNode build(_Node n) => QuoteNode(
          n.name, n.path, n.imgs,
          [for (final k in n.kids.values) build(k)],
        );
    return build(root[''] ?? _Node('', ''));
  }

  /// كل صور المجلد وكل مجلداته الفرعية.
  List<QuoteImage> deepImagesOf(String folder) {
    final ids = {for (final f in subtreeOf(folder)) f.id};
    return [for (final i in images) if (ids.contains(i.folder)) i];
  }

  static Future<File> _cache() async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory('${d.path}/packs');
    await dir.create(recursive: true);
    return File('${dir.path}/quotes.json');
  }

  static QuotesCatalog parse(String raw, {String origin = 'cache'}) {
    final j = jsonDecode(raw);
    if (j is! Map) return const QuotesCatalog([], [], origin: 'bad');
    final folders = <QuoteFolder>[];
    final images = <QuoteImage>[];

    void takeImages(Object? list, String folderId) {
      for (final i in (list is List ? list : const [])) {
        if (i is! Map) continue;
        final id = '${i['id'] ?? ''}'.trim();
        final url = '${i['url'] ?? ''}'.trim();
        if (id.isEmpty || !(url.startsWith('https://') || url.startsWith('http://'))) continue;
        images.add(QuoteImage(
          id: id, folder: folderId,
          name: '${i['name'] ?? id}'.trim(), url: url,
          bytes: (i['bytes'] is num) ? (i['bytes'] as num).toInt() : 0,
          source: '${i['source'] ?? ''}'.trim(),
          path: '${i['path'] ?? ''}'.trim(),
        ));
      }
    }

    // شجرة المجلدات كما في الملف المضغوط: تُسطَّح مع حفظ الأب، فتُعرض متداخلة.
    void walk(Object? list, String parent) {
      for (final f in (list is List ? list : const [])) {
        if (f is! Map) continue;
        final id = '${f['id'] ?? ''}'.trim();
        final name = '${f['name'] ?? ''}'.trim();
        if (id.isEmpty || name.isEmpty) continue;
        folders.add(QuoteFolder(
          id: id, name: name,
          cat: '${f['cat'] ?? ''}'.trim(),
          cover: '${f['cover'] ?? ''}'.trim(),
          note: '${f['note'] ?? ''}'.trim(),
          count: (f['count'] is num) ? (f['count'] as num).toInt() : 0,
          parent: '${f['parent'] ?? parent}'.trim(),
        ));
        takeImages(f['images'], id);
        walk(f['folders'] ?? f['children'], id);
      }
    }

    walk(j['folders'], '');
    for (final i in (j['images'] as List? ?? const [])) {
      if (i is! Map) continue;
      final id = '${i['id'] ?? ''}'.trim();
      final url = '${i['url'] ?? ''}'.trim();
      if (id.isEmpty || !(url.startsWith('https://') || url.startsWith('http://'))) continue;
      if (images.any((x) => x.id == id)) continue;
      images.add(QuoteImage(
        id: id, folder: '${i['folder'] ?? ''}'.trim(),
        name: '${i['name'] ?? id}'.trim(), url: url,
        bytes: (i['bytes'] is num) ? (i['bytes'] as num).toInt() : 0,
        source: '${i['source'] ?? ''}'.trim(),
        path: '${i['path'] ?? ''}'.trim(),
      ));
    }
    final v = (j['v'] is num) ? (j['v'] as num).toInt() : 0;
    return QuotesCatalog(folders, images, version: v, origin: origin);
  }

  /// الكتالوج المخزّن على الجهاز فقط، بلا أي طلب شبكة: يصلح للبحث عن معرّف صورة
  /// من رابطها داخل وسوم قديمة، وللعرض بلا إنترنت.
  static Future<QuotesCatalog?> cachedOnly() async {
    try {
      final c = await _cache();
      if (!await c.exists()) return null;
      return parse(await c.readAsString(), origin: 'cache');
    } catch (_) {
      return null;
    }
  }

  /// معرّف صورة اقتباس من رابطها: من الكتالوج المخزّن إن وُجد، وإلا مفتاح ثابت
  /// مشتق من الرابط نفسه (فوسم قديم بلا معرّف يبقى قابلًا للعرض من المخزّن).
  static Future<String> idForUrl(String url) async {
    final u = url.trim();
    if (u.isEmpty) return '';
    final cat = await cachedOnly();
    final hit = cat?.images.where((i) => i.url.trim() == u).firstOrNull;
    if (hit != null && hit.id.isNotEmpty) return hit.id;
    final tail = u.length <= 90 ? u : u.substring(u.length - 90);
    return 'url-${tail.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}';
  }

  /// المخزّن أولًا (يفتح بلا إنترنت)، ثم الشبكة تحدّثه في الخلفية.
  static Future<QuotesCatalog> load() async {
    final c = await _cache();
    QuotesCatalog? local;
    if (await c.exists()) {
      try {
        local = parse(await c.readAsString(), origin: 'cache');
      } catch (_) {}
    }
    try {
      final r = await http.get(Uri.parse(remoteUrl)).timeout(const Duration(seconds: 20));
      if (r.statusCode == 200) {
        final fresh = parse(utf8.decode(r.bodyBytes), origin: 'remote');
        await c.writeAsString(utf8.decode(r.bodyBytes));
        return fresh;
      }
    } catch (_) {}
    return local ?? const QuotesCatalog([], [], origin: 'none');
  }
}

/// مجلد صور الاقتباسات على الجهاز: تحميل عند الطلب وحفظ دائم، فلا تُنزَّل الصورة مرتين.
class QuoteCache {
  static Future<Directory> _dir() async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory('${d.path}/quote_images');
    await dir.create(recursive: true);
    return dir;
  }

  static String _key(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  static Future<File?> cached(String id) async {
    final f = File('${(await _dir()).path}/${_key(id)}.img');
    return await f.exists() && await f.length() > 0 ? f : null;
  }

  /// صورة من رابطها: من المخزّن إن كانت محفوظة، وإلا تُنزَّل مرة واحدة بمفتاح
  /// ثابت من الرابط. تُرجع null إن لم تكن متاحة (بلا إنترنت أول مرة مثلًا).
  static Future<File?> byUrl(String url) async {
    final id = await QuotesCatalog.idForUrl(url);
    if (id.isEmpty) return null;
    final have = await cached(id);
    if (have != null) return have;
    try {
      return await fetch(QuoteImage(id: id, folder: '', name: id, url: url));
    } catch (_) {
      return null;
    }
  }

  static Future<File> fetch(QuoteImage img) async {
    final have = await cached(img.id);
    if (have != null) return have;
    final r = await http.get(Uri.parse(img.url)).timeout(const Duration(minutes: 3));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) {
      throw Exception('رد الخادم برمز ${r.statusCode}');
    }
    final f = File('${(await _dir()).path}/${_key(img.id)}.img');
    await f.writeAsBytes(r.bodyBytes, flush: true);
    return f;
  }

  /// حجم ما نُزّل من الكتالوج على الجهاز، لعرضه في السطر التوضيحي.
  static Future<int> totalBytes() async {
    final dir = await _dir();
    var n = 0;
    await for (final e in dir.list()) {
      if (e is File) n += await e.length();
    }
    return n;
  }
}

/// عقدة بناء مؤقتة لشجرة المسارات.
class _Node {
  final String name, path;
  final List<QuoteImage> imgs = [];
  final Map<String, _Node> kids = {};
  _Node(this.name, this.path);
}
