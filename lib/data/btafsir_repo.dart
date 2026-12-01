import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'btafsir_parse.dart';

const _upstream = 'https://bible.helloao.org/api';
const _mirror = 'https://mustafa7310.github.io/asfar-content/api';

class BProgress {
  final int done, total;
  const BProgress(this.done, this.total);
}

/// Bible commentaries from HelloAO (the page's GitHub mirror first, as the page does, then upstream).
/// Read online chapter by chapter, or from a full download kept on the device.
class BTafsirRepo {
  static Set<String>? _mirrored;
  static final _books = <String, List<BBook>>{};
  static final _chapters = <String, BChapter>{};
  static final _cancel = <String, bool>{};

  static Future<String> _base(String id) async {
    if (_mirrored == null) {
      try {
        final r = await http.get(Uri.parse('$_mirror/mirrored.json')).timeout(const Duration(seconds: 6));
        final j = jsonDecode(r.body);
        _mirrored = {for (final x in (j['commentaries'] as List? ?? [])) '$x'};
      } catch (_) {
        _mirrored = {};
      }
    }
    return _mirrored!.contains(id) ? _mirror : _upstream;
  }

  static Future<dynamic> _get(String id, String path) async {
    Object? last;
    for (final base in {await _base(id), _upstream}) {
      for (var a = 0; a < 2; a++) {
        try {
          final r = await http.get(Uri.parse('$base/c/${Uri.encodeComponent(id)}/$path')).timeout(const Duration(seconds: 30));
          if (r.statusCode == 404) { last = null; break; }
          if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
          return jsonDecode(utf8.decode(r.bodyBytes));
        } catch (e) {
          last = e;
          await Future.delayed(const Duration(seconds: 1));
        }
      }
      if (base == _upstream) break;
    }
    if (last != null) throw last;
    return null;
  }

  Future<List<BBook>> books(String id) async {
    final c = _books[id];
    if (c != null) return c;
    final j = await _get(id, 'books.json');
    return _books[id] = parseBooks(j);
  }

  static Future<Directory> _dir(String id) async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory('${d.path}/downloads/btafsir_$id');
    await dir.create(recursive: true);
    return dir;
  }

  static Future<bool> has(String id) async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/downloads/btafsir_$id/.done').exists();
  }

  static Future<int> savedBytes(String id) async {
    final d = await getApplicationSupportDirectory();
    final f = File('${d.path}/downloads/btafsir_$id/.done');
    if (!await f.exists()) return 0;
    return int.tryParse(await f.readAsString()) ?? 0;
  }

  Future<BChapter> chapter(String id, String book, int ch) async {
    final key = '$id/$book/$ch';
    final c = _chapters[key];
    if (c != null) return c;
    if (await has(id)) {
      final dir = await _dir(id);
      final f = File('${dir.path}/$book.json');
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        final x = m['$ch'];
        return _chapters[key] = x == null ? const BChapter('', {}) : BChapter.fromJson(x as Map<String, dynamic>);
      }
    }
    final j = await _get(id, '$book/$ch.json');
    return _chapters[key] = parseChapter(j);
  }


  static final _est = <String, int>{};

  /// Approximate full size in bytes, from three sampled chapters (same idea as the page's estimate).
  Future<int?> estimate(String id) async {
    final c = _est[id];
    if (c != null) return c;
    try {
      final bs = await books(id);
      if (bs.isEmpty) return null;
      final total = bs.fold<int>(0, (n, b) => n + (b.last - b.first + 1));
      final picks = <(BBook, int)>[
        (bs.first, bs.first.first),
        (bs[bs.length ~/ 2], (bs[bs.length ~/ 2].first + bs[bs.length ~/ 2].last) ~/ 2),
        (bs.last, bs.last.last),
      ];
      var bytes = 0, n = 0;
      for (final p in picks) {
        try {
          final r = await http.get(Uri.parse('${await _base(id)}/c/${Uri.encodeComponent(id)}/${p.$1.code}/${p.$2}.json')).timeout(const Duration(seconds: 25));
          if (r.statusCode == 200) { bytes += r.bodyBytes.length; n++; }
        } catch (_) {}
      }
      if (n == 0) return null;
      return _est[id] = (bytes / n * total).round();
    } catch (_) {
      return null;
    }
  }

  static void stop(String id) => _cancel[id] = true;

  /// Downloads every chapter of every book, three at a time, one file per book (so an interrupted run resumes at the next book).
  Future<void> download(String id, {void Function(BProgress p)? onProgress}) async {
    _cancel[id] = false;
    final books = await BTafsirRepo().books(id);
    if (books.isEmpty) throw Exception('no books');
    final dir = await _dir(id);
    final total = books.fold<int>(0, (n, b) => n + (b.last - b.first + 1));
    var done = 0;
    var bytes = 0;
    for (final b in books) {
      final f = File('${dir.path}/${b.code}.json');
      final n = b.last - b.first + 1;
      if (await f.exists()) {
        done += n;
        bytes += await f.length();
        onProgress?.call(BProgress(done, total));
        continue;
      }
      final out = <String, dynamic>{};
      var next = b.first;
      Future<void> worker() async {
        while (true) {
          if (_cancel[id] == true) return;
          final ch = next++;
          if (ch > b.last) return;
          final j = await _get(id, '${b.code}/$ch.json');
          final c = parseChapter(j);
          if (c.verses.isNotEmpty || c.intro.isNotEmpty) out['$ch'] = c.toJson();
          done++;
          onProgress?.call(BProgress(done, total));
        }
      }
      await Future.wait([worker(), worker(), worker()]);
      if (_cancel[id] == true) throw Exception('stopped');
      if (b.intro.isNotEmpty) out['0'] = BChapter(b.intro, const {}).toJson();
      final body = jsonEncode(out);
      await f.writeAsString(body);
      bytes += utf8.encode(body).length;
    }
    await File('${dir.path}/.done').writeAsString('$bytes');
    final p = await SharedPreferences.getInstance();
    await p.setBool('asfar_btafsir_$id', true);
  }

  static Future<void> delete(String id) async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory('${d.path}/downloads/btafsir_$id');
    if (await dir.exists()) await dir.delete(recursive: true);
    _chapters.removeWhere((k, _) => k.startsWith('$id/'));
    final p = await SharedPreferences.getInstance();
    await p.remove('asfar_btafsir_$id');
  }
}
