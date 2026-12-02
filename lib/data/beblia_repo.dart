import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Beblia Holy-Bible-XML-Format source, the same files the page (0.11.0) uses:
/// https://raw.githubusercontent.com/Beblia/Holy-Bible-XML-Format/master/<file>
/// The XML (several MB) is cached on disk after the first fetch.
class BebliaRepo {
  static const base = 'https://raw.githubusercontent.com/Beblia/Holy-Bible-XML-Format/master/';
  static const _base = base;
  static final _mem = <String, String>{};

  Future<String> _doc(String file) async {
    final hit = _mem[file];
    if (hit != null) return hit;
    final dir = await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/beblia_$file');
    if (await f.exists()) return _mem[file] = await f.readAsString();
    final r = await http.get(Uri.parse('$_base$file')).timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final raw = utf8.decode(r.bodyBytes);
    try {
      await f.writeAsString(raw);
    } catch (_) {}
    return _mem[file] = raw;
  }

  /// Whole translation document (downloaded once, cached on disk): used by online search.
  Future<String> raw(String file) => _doc(file);

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  /// Whole-file parse: {bookNumber: {chapter: {verse: text}}}, for full-translation downloads.
  static Map<int, Map<int, Map<int, String>>> parseAll(String doc) {
    final out = <int, Map<int, Map<int, String>>>{};
    for (final bm in RegExp(r'<BIBLEBOOK bnumber="(\d+)"[^>]*>([\s\S]*?)</BIBLEBOOK>').allMatches(doc)) {
      final b = int.parse(bm.group(1)!);
      final chs = <int, Map<int, String>>{};
      for (final cm in RegExp(r'<CHAPTER cnumber="(\d+)"[^>]*>([\s\S]*?)</CHAPTER>').allMatches(bm.group(2)!)) {
        final vs = <int, String>{};
        for (final vm in RegExp(r'<VERSE vnumber="(\d+)"[^>]*>([\s\S]*?)</VERSE>').allMatches(cm.group(2)!)) {
          final t = _unescape(vm.group(2)!.replaceAll(RegExp(r'<[^>]+>'), '')).replaceAll(RegExp(r'\s+'), ' ').trim();
          if (t.isNotEmpty) vs[int.parse(vm.group(1)!)] = t;
        }
        if (vs.isNotEmpty) chs[int.parse(cm.group(1)!)] = vs;
      }
      if (chs.isNotEmpty) out[b] = chs;
    }
    return out;
  }

  /// Verse number -> text for one chapter of one Beblia XML file. [bnumber] is 1..66.
  Future<Map<int, String>> chapter(String file, int bnumber, int ch) async {
    final doc = await _doc(file);
    final bi = doc.indexOf('<BIBLEBOOK bnumber="$bnumber"');
    if (bi < 0) return {};
    final bend = doc.indexOf('</BIBLEBOOK>', bi);
    final book = doc.substring(bi, bend < 0 ? doc.length : bend);
    final ci = book.indexOf('<CHAPTER cnumber="$ch"');
    if (ci < 0) return {};
    final cend = book.indexOf('</CHAPTER>', ci);
    final chap = book.substring(ci, cend < 0 ? book.length : cend);
    final out = <int, String>{};
    for (final m in RegExp(r'<VERSE vnumber="(\d+)"[^>]*>([\s\S]*?)</VERSE>').allMatches(chap)) {
      final t = _unescape(m.group(2)!.replaceAll(RegExp(r'<[^>]+>'), '')).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty) out[int.parse(m.group(1)!)] = t;
    }
    return out;
  }
}
