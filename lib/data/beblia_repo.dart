import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/log.dart';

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
    } catch (e) { quietCatch(e); }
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

  // The Beblia repo served <BIBLEBOOK bnumber>/<CHAPTER cnumber>/<VERSE vnumber> until 2026,
  // then converted every file to <book number>/<chapter number>/<verse number>. Accept both.
  static final _bookRe = RegExp(r'<(BIBLEBOOK|book)\b[^>]*\b(?:bnumber|number)="(\d+)"[^>]*>([\s\S]*?)</\1>');
  static final _chRe = RegExp(r'<(CHAPTER|chapter)\b[^>]*\b(?:cnumber|number)="(\d+)"[^>]*>([\s\S]*?)</\1>');
  static final _vRe = RegExp(r'<(VERSE|verse)\b[^>]*\b(?:vnumber|number)="(\d+)"[^>]*>([\s\S]*?)</\1>');

  /// Whole-file parse: {bookNumber: {chapter: {verse: text}}}, for full-translation downloads.
  static Map<int, Map<int, Map<int, String>>> parseAll(String doc) {
    final out = <int, Map<int, Map<int, String>>>{};
    for (final bm in _bookRe.allMatches(doc)) {
      final b = (int.tryParse(bm.group(2)!) ?? 0);
      final chs = <int, Map<int, String>>{};
      for (final cm in _chRe.allMatches(bm.group(3)!)) {
        final vs = <int, String>{};
        for (final vm in _vRe.allMatches(cm.group(3)!)) {
          final t = _unescape(vm.group(3)!.replaceAll(RegExp(r'<[^>]+>'), '')).replaceAll(RegExp(r'\s+'), ' ').trim();
          if (t.isNotEmpty) vs[(int.tryParse(vm.group(2)!) ?? 0)] = t;
        }
        if (vs.isNotEmpty) chs[(int.tryParse(cm.group(2)!) ?? 0)] = vs;
      }
      if (chs.isNotEmpty) out[b] = chs;
    }
    return out;
  }

  /// Verse number -> text for one chapter of one Beblia XML file. [bnumber] is 1..66.
  Future<Map<int, String>> chapter(String file, int bnumber, int ch) async {
    final doc = await _doc(file);
    final bm = RegExp('<(?:BIBLEBOOK|book)\\b[^>]*\\b(?:bnumber|number)="$bnumber"[^>]*>([\\s\\S]*?)</(?:BIBLEBOOK|book)>').firstMatch(doc);
    if (bm == null) return {};
    final cm = RegExp('<(?:CHAPTER|chapter)\\b[^>]*\\b(?:cnumber|number)="$ch"[^>]*>([\\s\\S]*?)</(?:CHAPTER|chapter)>').firstMatch(bm.group(1)!);
    if (cm == null) return {};
    final out = <int, String>{};
    for (final m in _vRe.allMatches(cm.group(1)!)) {
      final t = _unescape(m.group(3)!.replaceAll(RegExp(r'<[^>]+>'), '')).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty) out[(int.tryParse(m.group(2)!) ?? 0)] = t;
    }
    return out;
  }
}
