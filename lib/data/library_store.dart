import 'dart:convert';
import 'package:koni_archive/koni_archive.dart';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/log.dart';

/// Storage and helpers for المكتبة, mirroring the web page's "p99" script (asfar011.html).
/// Metadata lives in SharedPreferences under the SAME keys as the web localStorage:
///   asfar_videos_v1  {folders:[{id,name}], items:[{id,url,src,title,thumbUrl,folder,cat,at}]}
///   asfar_quotes_v1  {folders:[{id,name,parent,cat,color,at}], images:[{id,folder,name,at}]}
///   asfar_library_v1 {folders:[{id,name,parent,cats,cat,color,pic}], files:[{id,folder,name,size,at,th,nt}]}
/// Blobs (the web keeps them in IndexedDB "asfar99") are files under <documents>/asfar99/<store>/<id>
/// with stores img, thumb, book, bthumb (library pictures use the id "lib:<folderId>" like the web).
class LibraryStore {
  static const videosKey = 'asfar_videos_v1';
  static const quotesKey = 'asfar_quotes_v1';
  static const libraryKey = 'asfar_library_v1';
  // keys of the previous native build (text-only lists); read once for migration, never deleted
  static const oldVideosKey = 'asfar_lib_videos_v1';
  static const maxQuoteDepth = 8;

  static final _rnd = Random();
  static String uid() => DateTime.now().millisecondsSinceEpoch.toRadixString(36) + (_rnd.nextInt(1 << 30)).toRadixString(36).padRight(5, '0').substring(0, 5);

  // ---------- metadata ----------
  static Future<Map<String, dynamic>> _read(String key, List<String> lists) async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> d = {};
    final raw = p.getString(key);
    if (raw != null) {
      try {
        final v = jsonDecode(raw);
        if (v is Map) d = Map<String, dynamic>.from(v);
      } catch (e) { quietCatch(e); }
    }
    for (final l in lists) {
      d[l] = [for (final x in (d[l] is List ? d[l] as List : const [])) if (x is Map) Map<String, dynamic>.from(x)];
    }
    return d;
  }

  static Future<void> _write(String key, Map<String, dynamic> d) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(key, jsonEncode(d));
  }

  static Future<Map<String, dynamic>> readVideos() async {
    final p = await SharedPreferences.getInstance();
    if (p.getString(videosKey) == null && p.getString(oldVideosKey) != null) {
      // migrate the old native list [{title,url}] into the web structure
      try {
        final old = jsonDecode(p.getString(oldVideosKey)!) as List;
        final items = <Map<String, dynamic>>[];
        var n = 0;
        for (final x in old) {
          if (x is! Map) continue;
          final url = (x['url'] ?? x['title'] ?? '').toString();
          if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(url)) continue;
          items.add({'id': uid(), 'url': url, 'src': srcName(url), 'title': (x['title'] ?? '').toString(), 'thumbUrl': '', 'folder': '', 'cat': '', 'at': DateTime.now().millisecondsSinceEpoch + n++});
        }
        await _write(videosKey, {'folders': [], 'items': items});
      } catch (e) { quietCatch(e); }
    }
    return _read(videosKey, ['folders', 'items']);
  }

  static Future<Map<String, dynamic>> readQuotes() => _read(quotesKey, ['folders', 'images']);
  static Future<Map<String, dynamic>> readLibrary() => _read(libraryKey, ['folders', 'files']);
  static Future<void> writeVideos(Map<String, dynamic> d) => _write(videosKey, d);
  static Future<void> writeQuotes(Map<String, dynamic> d) => _write(quotesKey, d);
  static Future<void> writeLibrary(Map<String, dynamic> d) => _write(libraryKey, d);

  // ---------- blobs ----------
  static Directory? _root;
  static Future<Directory> _dir(String store) async {
    _root ??= Directory('${(await getApplicationDocumentsDirectory()).path}/asfar99');
    final d = Directory('${_root!.path}/$store');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static String _safe(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
  static Future<File> blobFile(String store, String id) async => File('${(await _dir(store)).path}/${_safe(id)}');
  static Future<void> putBlob(String store, String id, Uint8List bytes) async => (await blobFile(store, id)).writeAsBytes(bytes, flush: true);
  static Future<void> putBlobFromFile(String store, String id, String path) async => File(path).copy((await blobFile(store, id)).path);
  static Future<File?> getBlob(String store, String id) async {
    final f = await blobFile(store, id);
    return (await f.exists() && await f.length() > 0) ? f : null;
  }

  static Future<void> delBlob(String store, String id) async {
    try {
      final f = await blobFile(store, id);
      if (await f.exists()) await f.delete();
    } catch (e) { quietCatch(e); }
  }

  // ---------- small helpers (same logic as the page) ----------
  static final imgRe = RegExp(r'\.(jpe?g|png|webp|gif|bmp)$', caseSensitive: false);
  static String ext(String n) => RegExp(r'\.([a-z0-9]{1,6})$', caseSensitive: false).firstMatch(n)?.group(1)?.toLowerCase() ?? '';
  static String sizeText(num n) => n >= 1048576 ? '${(n / 1048576).toStringAsFixed(1)} م.ب' : '${max(1, (n / 1024).round())} ك.ب';

  static String ytId(String u) {
    try {
      final x = Uri.parse(u);
      final h = x.host.replaceFirst(RegExp(r'^www\.|^m\.'), '');
      if (h == 'youtu.be') return x.pathSegments.isEmpty ? '' : x.pathSegments.first;
      if (h.endsWith('youtube.com')) {
        final v = x.queryParameters['v'];
        if (v != null && v.isNotEmpty) return v;
        final m = RegExp(r'/(?:shorts|embed|live)/([\w-]{6,})').firstMatch(x.path);
        return m?.group(1) ?? '';
      }
    } catch (e) { quietCatch(e); }
    return '';
  }

  static String playlistId(String u) {
    try {
      final x = Uri.parse(u);
      if (RegExp(r'(^|\.)(youtube\.com|youtu\.be)$').hasMatch(x.host)) {
        final l = x.queryParameters['list'] ?? '';
        if (l.isNotEmpty && !RegExp(r'^RD', caseSensitive: false).hasMatch(l)) return l;
      }
    } catch (e) { quietCatch(e); }
    return '';
  }

  static String srcName(String u) {
    try {
      final h = Uri.parse(u).host.replaceFirst(RegExp(r'^www\.|^m\.|^web\.'), '');
      if (RegExp(r'youtu').hasMatch(h)) return 'YouTube';
      if (RegExp(r'facebook|fb\.watch').hasMatch(h)) return 'Facebook';
      if (RegExp(r'instagram').hasMatch(h)) return 'Instagram';
      if (RegExp(r'tiktok').hasMatch(h)) return 'TikTok';
      if (RegExp(r'vimeo').hasMatch(h)) return 'Vimeo';
      if (RegExp(r'(^|\.)x\.com|twitter').hasMatch(h)) return 'X';
      return h;
    } catch (_) {
      return 'رابط';
    }
  }

  /// Video title/thumbnail from free public oEmbed endpoints (no keys). Meta sites give nothing, like the page.
  static Future<({String title, String thumbUrl, bool meta, bool viaMicrolink})> videoMeta(String u) async {
    var title = '', thumb = '';
    final id = ytId(u);
    final host = (() {
      try {
        return Uri.parse(u).host.replaceFirst(RegExp(r'^www\.|^m\.|^web\.'), '');
      } catch (_) {
        return '';
      }
    })();
    final eps = <String>[];
    if (id.isNotEmpty) {
      thumb = 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
      eps.add('https://www.youtube.com/oembed?format=json&url=${Uri.encodeComponent(u)}');
    } else if (RegExp(r'vimeo\.com').hasMatch(u)) {
      eps.add('https://vimeo.com/api/oembed.json?url=${Uri.encodeComponent(u)}');
    } else if (RegExp(r'tiktok\.com').hasMatch(u)) {
      eps.add('https://www.tiktok.com/oembed?url=${Uri.encodeComponent(u)}');
    }
    if (RegExp(r'(^|\.)(facebook\.com|fb\.watch|fb\.com|instagram\.com|threads\.net)$').hasMatch(host)) {
      return (title: '', thumbUrl: '', meta: true, viaMicrolink: false);
    }
    if (host.endsWith('spotify.com')) eps.add('https://open.spotify.com/oembed?url=${Uri.encodeComponent(u)}');
    if (host.endsWith('soundcloud.com')) eps.add('https://soundcloud.com/oembed?format=json&url=${Uri.encodeComponent(u)}');
    if (host.endsWith('streamable.com')) eps.add('https://api.streamable.com/oembed.json?url=${Uri.encodeComponent(u)}');
    eps.add('https://noembed.com/embed?url=${Uri.encodeComponent(u)}');
    Future<Map?> getJ(String url) async {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map ? j : null;
    }

    for (final e in eps) {
      try {
        final j = await getJ(e);
        if (j != null && j['error'] == null) {
          if (title.isEmpty) title = (j['title'] ?? '').toString();
          if (thumb.isEmpty) thumb = (j['thumbnail_url'] ?? '').toString();
          if (title.isNotEmpty && thumb.isNotEmpty) break;
        }
      } catch (e) { quietCatch(e); }
    }
    var micro = false;
    if (thumb.isEmpty || title.isEmpty) {
      try {
        final j = await getJ('https://api.microlink.io/?url=${Uri.encodeComponent(u)}');
        final x = (j?['data'] is Map) ? j!['data'] as Map : {};
        if (j?['status'] == 'success') {
          if (title.isEmpty) title = (x['title'] ?? '').toString();
          if (thumb.isEmpty) thumb = ((x['image'] is Map ? x['image']['url'] : null) ?? (x['logo'] is Map ? x['logo']['url'] : null) ?? '').toString();
          micro = true;
        }
      } catch (e) { quietCatch(e); }
    }
    return (title: title, thumbUrl: thumb, meta: false, viaMicrolink: micro);
  }

  static Future<void> saveVideoThumb(String id, String url) async {
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('HTTP ${r.statusCode}');
    await putBlob('thumb', id, await shrinkImage(r.bodyBytes, 480));
  }

  /// Scale an image so its longest side is <= max (PNG re-encode); keeps the original when that is smaller.
  static Future<Uint8List> shrinkImage(Uint8List b, int maxSide) async {
    final c0 = await ui.instantiateImageCodec(b);
    final f0 = await c0.getNextFrame();
    final w = f0.image.width, h = f0.image.height;
    f0.image.dispose();
    c0.dispose();
    final k = min(1.0, maxSide / max(w, h));
    if (k >= 1) return b;
    final c = await ui.instantiateImageCodec(b, targetWidth: max(1, (w * k).round()), targetHeight: max(1, (h * k).round()));
    final f = await c.getNextFrame();
    final bd = await f.image.toByteData(format: ui.ImageByteFormat.png);
    f.image.dispose();
    c.dispose();
    if (bd == null) return b;
    final out = bd.buffer.asUint8List();
    return out.length < b.length ? out : b;
  }

  // ---------- links ----------
  static String linkNote(String u) {
    Uri x;
    try {
      x = Uri.parse(u);
      if (!x.hasScheme || x.host.isEmpty) return 'الصق رابطًا صحيحًا يبدأ بـ http.';
    } catch (_) {
      return 'الصق رابطًا صحيحًا يبدأ بـ http.';
    }
    if (RegExp(r'(^|\.)(t\.me|telegram\.me|telegram\.org)$', caseSensitive: false).hasMatch(x.host)) {
      return 'روابط تيليجرام لا يمكن تنزيلها من داخل التطبيق (لا توجد واجهة مفتوحة بلا حساب). نزّل الملف من تيليجرام إلى هاتفك ثم أضفه من الجهاز.';
    }
    return '';
  }

  static String directUrl(String u) {
    try {
      final x = Uri.parse(u);
      if (RegExp(r'(^|\.)dropbox\.com$', caseSensitive: false).hasMatch(x.host)) {
        final q = Map<String, String>.from(x.queryParameters)..['dl'] = '1'..['raw'] = '1';
        return x.replace(queryParameters: q).toString();
      }
    } catch (e) { quietCatch(e); }
    return u;
  }

  static Future<({Uint8List bytes, String name, String type})> fetchLink(String u) async {
    final r = await http.get(Uri.parse(directUrl(u))).timeout(const Duration(minutes: 5));
    if (r.statusCode != 200) throw Exception('رد الخادم برمز ${r.statusCode}');
    if (r.bodyBytes.isEmpty) throw Exception('الملف فارغ');
    final type = r.headers['content-type'] ?? '';
    if (RegExp(r'text/html', caseSensitive: false).hasMatch(type)) throw Exception('الرابط يفتح صفحة ويب وليس ملفًا مباشرًا');
    var name = '';
    final cd = r.headers['content-disposition'] ?? '';
    final m = RegExp('filename\\*?=(?:UTF-8\'\')?"?([^";]+)', caseSensitive: false).firstMatch(cd);
    if (m != null) {
      try {
        name = Uri.decodeComponent(m.group(1)!);
      } catch (_) {
        name = m.group(1)!;
      }
    }
    if (name.isEmpty) {
      try {
        final segs = Uri.parse(u).pathSegments.where((s) => s.isNotEmpty);
        if (segs.isNotEmpty) name = Uri.decodeComponent(segs.last);
      } catch (e) { quietCatch(e); }
    }
    return (bytes: r.bodyBytes, name: name.isEmpty ? 'ملف' : name, type: type);
  }

  static String linkFail(Object e) {
    final s = e.toString().replaceFirst('Exception: ', '');
    return 'تعذر التنزيل من الرابط: ${e is SocketException || e is http.ClientException ? 'لا يوجد اتصال أو الموقع لا يسمح بالتنزيل. نزّل الملف على الهاتف ثم أضفه من الجهاز.' : s}';
  }

  // ---------- archives: zip, tar, tar.gz/tgz, gz, plus 7z/rar via koni_archive (xz/bz2 refused with a message) ----------
  static Future<ArchiveResult> readArchive(Uint8List u8, String fileName, RegExp accept) async {
    final nm = fileName.replaceFirst(RegExp(r'\.(zip|tar|tgz|gz|cbz)$', caseSensitive: false), '').replaceFirst(RegExp(r'\.tar$', caseSensitive: false), '');
    bool is_(List<int> b) => u8.length >= b.length && [for (var i = 0; i < b.length; i++) u8[i] == b[i]].every((x) => x);
    if (is_([0x50, 0x4b])) return _stripRoot(_unzip(u8, accept, nm));
    var data = u8;
    if (is_([0x1f, 0x8b])) data = Uint8List.fromList(gzip.decode(u8));
    if (data.length > 512 && utf8.decode(data.sublist(257, 262), allowMalformed: true) == 'ustar') return _stripRoot(_untar(data, accept, nm));
    if (is_([0x37, 0x7a, 0xbc, 0xaf]) || is_([0x52, 0x61, 0x72, 0x21])) {
      return _stripRoot(await _koniRead(u8, accept, nm));
    }
    if (is_([0xfd, 0x37, 0x7a, 0x58]) || is_([0x42, 0x5a, 0x68])) {
      throw Exception('صيغة الأرشيف (xz أو bz2) غير مدعومة. المدعوم: zip وtar وtar.gz وgz و7z وrar');
    }
    if (is_([0x1f, 0x8b]) || fileName.toLowerCase().endsWith('.gz')) {
      return ArchiveResult(nm, accept.hasMatch(nm) ? [ArcFile(nm, data)] : [], 0);
    }
    throw Exception('ليس أرشيفًا معروفًا (المدعوم: zip وtar وtar.gz وgz و7z وrar)');
  }

  // Strips a single common top-level folder so a zip of "X/..." imported as "X" doesn't nest X/X.
  static ArchiveResult _stripRoot(ArchiveResult a) {
    if (a.files.isEmpty) return a;
    String? root;
    for (final f in a.files) {
      final i = f.path.indexOf('/');
      if (i <= 0) return a;
      final r = f.path.substring(0, i);
      if (root == null) {
        root = r;
      } else if (root != r) {
        return a;
      }
    }
    return ArchiveResult(a.name, [for (final f in a.files) ArcFile(f.path.substring(root!.length + 1), f.bytes)], a.skipped);
  }

  // 7z / RAR via koni_archive (pure Dart).
  static Future<ArchiveResult> _koniRead(Uint8List u8, RegExp accept, String nm) async {
    final a = await Archive.openBytes(u8);
    final out = <ArcFile>[];
    var skipped = 0;
    try {
      for (final e in a.entries) {
        if (out.length >= 2000) break;
        if (e.type != ArchiveEntryType.file) continue;
        if (e.path.endsWith('/') || _skipPath.hasMatch(e.path) || !accept.hasMatch(e.path)) continue;
        if (e.isEncrypted || e.uncompressedSize > 400 * 1024 * 1024) {
          skipped++;
          continue;
        }
        try {
          out.add(ArcFile(e.path, await a.readBytes(e)));
        } catch (_) {
          skipped++;
        }
      }
    } finally {
      await a.close();
    }
    return ArchiveResult(nm, out, skipped);
  }

  static final _skipPath = RegExp(r'(^|/)(__MACOSX|\.)');

  static ArchiveResult _unzip(Uint8List u8, RegExp accept, String nm) {
    final dv = ByteData.sublistView(u8);
    var e = -1;
    for (var i = u8.length - 22; i >= max(0, u8.length - 66000); i--) {
      if (dv.getUint32(i, Endian.little) == 0x06054b50) {
        e = i;
        break;
      }
    }
    if (e < 0) throw Exception('ملف zip غير صالح');
    final n = dv.getUint16(e + 10, Endian.little);
    var p = dv.getUint32(e + 16, Endian.little);
    final out = <ArcFile>[];
    var skipped = 0;
    for (var i = 0; i < n && out.length < 2000; i++) {
      if (dv.getUint32(p, Endian.little) != 0x02014b50) break;
      final flag = dv.getUint16(p + 8, Endian.little), meth = dv.getUint16(p + 10, Endian.little);
      final csz = dv.getUint32(p + 20, Endian.little), usz = dv.getUint32(p + 24, Endian.little);
      final nl = dv.getUint16(p + 28, Endian.little), xl = dv.getUint16(p + 30, Endian.little), cl = dv.getUint16(p + 32, Endian.little);
      final off = dv.getUint32(p + 42, Endian.little);
      final name = utf8.decode(u8.sublist(p + 46, p + 46 + nl), allowMalformed: true);
      p += 46 + nl + xl + cl;
      if (name.endsWith('/') || _skipPath.hasMatch(name) || !accept.hasMatch(name)) continue;
      if ((flag & 1) != 0 || usz > 400e6 || (meth != 0 && meth != 8)) {
        skipped++;
        continue;
      }
      final ds = off + 30 + dv.getUint16(off + 26, Endian.little) + dv.getUint16(off + 28, Endian.little);
      final raw = u8.sublist(ds, ds + csz);
      try {
        out.add(ArcFile(name, meth == 0 ? raw : Uint8List.fromList(ZLibCodec(raw: true).decode(raw))));
      } catch (_) {
        skipped++;
      }
    }
    return ArchiveResult(nm, out, skipped);
  }

  static ArchiveResult _untar(Uint8List u8, RegExp accept, String nm) {
    final out = <ArcFile>[];
    var p = 0, skipped = 0;
    String cstr(List<int> b) {
      final z = b.indexOf(0);
      return utf8.decode(z < 0 ? b : b.sublist(0, z), allowMalformed: true);
    }

    while (p + 512 <= u8.length && out.length < 2000) {
      final h = u8.sublist(p, p + 512);
      if (h[0] == 0) break;
      var name = cstr(h.sublist(0, 100));
      final pre = cstr(h.sublist(345, 500));
      if (pre.isNotEmpty) name = '$pre/$name';
      final size = int.tryParse(cstr(h.sublist(124, 136)).trim(), radix: 8) ?? 0;
      final type = h[156] == 0 ? '0' : String.fromCharCode(h[156]);
      p += 512;
      if (type == '0' && accept.hasMatch(name) && !_skipPath.hasMatch(name)) {
        out.add(ArcFile(name, u8.sublist(p, min(u8.length, p + size))));
      } else if (type == '0' && !name.endsWith('/')) {
        skipped++;
      }
      p += ((size + 511) ~/ 512) * 512;
    }
    return ArchiveResult(nm, out, skipped);
  }

  /// First image (by path) of a cbz, shrunk for a cover; null for other formats.
  static Future<Uint8List?> coverOf(Uint8List bytes, String extension) async {
    if (extension != 'cbz') return null;
    final r = _unzip(bytes, imgRe, '');
    if (r.files.isEmpty) return null;
    r.files.sort((a, b) => a.path.compareTo(b.path));
    return shrinkImage(r.files.first.bytes, 360);
  }
}

class ArcFile {
  final String path;
  final Uint8List bytes;
  ArcFile(this.path, this.bytes);
}

class ArchiveResult {
  final String name;
  final List<ArcFile> files;
  final int skipped;
  ArchiveResult(this.name, this.files, this.skipped);
}
