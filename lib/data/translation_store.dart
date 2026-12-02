import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'beblia_repo.dart';
import 'bible_repo.dart';
import 'bolls_repo.dart';
import 'dl_catalog.dart';
import 'downloader.dart' show dlErrorText;

/// Offline store for downloaded Bible translations, mirroring the page's IndexedDB
/// translation records: {id, name, source, downloadedAt, complete, chapters, emptyChapters}.
/// chapters is {bookNumber: {chapter: {verse: text}}} with 1-based book numbers (BOOKS order).
class TranslationStore {
  TranslationStore._();

  static Future<Directory> _dir() async =>
      Directory('${(await getApplicationDocumentsDirectory()).path}/asfar_tr').create(recursive: true);

  static Future<File> _file(String id) async => File('${(await _dir()).path}/$id.json');

  /// Downloaded translation ids (complete or partial), like state.downloadedVersions.
  static Future<Set<String>> downloadedIds() async {
    final d = await _dir();
    return {
      await for (final f in d.list())
        if (f is File && f.path.endsWith('.json')) f.uri.pathSegments.last.replaceAll('.json', ''),
    };
  }

  static Future<Map<String, dynamic>?> record(String id) async {
    final f = await _file(id);
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isComplete(String id) async => (await record(id))?['complete'] == true;

  /// Verses of one chapter from the offline copy; null when not downloaded.
  static Future<Map<int, String>?> chapter(String id, int book, int ch) async {
    final rec = await record(id);
    if (rec == null) return null;
    final m = (rec['chapters'] as Map?)?['$book']?['$ch'];
    if (m is! Map || m.isEmpty) return null;
    return {for (final e in m.entries) int.tryParse('${e.key}') ?? 0: '${e.value}'}..remove(0);
  }

  static Future<void> save(String id, Map<String, dynamic> rec) async =>
      (await _file(id)).writeAsString(jsonEncode(rec));

  static Future<void> delete(String id) async {
    final f = await _file(id);
    if (f.existsSync()) await f.delete();
  }
}

class DlProgress {
  int done = 0;
  int total = 0;
  String message = 'تهيئة التنزيل';
  bool cancelled = false;
  String? error;
}

/// Downloads whole translations like the page's downloadWholeTranslation:
/// beblia XML in one file, reviewed full bundles with sha256, and per-chapter
/// HelloAO/bolls fetching with partial saves so an interrupted download resumes.
class TranslationDownloader {
  TranslationDownloader._();

  static final progress = ValueNotifier<Map<String, DlProgress>>({});
  static final _cancelled = <String>{};

  /// Last failure reason per translation id (shown on its card until the next attempt).
  static final errors = ValueNotifier<Map<String, String>>({});

  static void _setError(String id, String? msg) {
    final m = {...errors.value};
    if (msg == null) {
      m.remove(id);
    } else {
      m[id] = msg;
    }
    errors.value = m;
  }

  static bool running(String id) => progress.value.containsKey(id);

  static void cancel(String id) => _cancelled.add(id);

  static void _set(String id, DlProgress p) {
    progress.value = {...progress.value, id: p};
  }

  static void _clear(String id) {
    final m = {...progress.value}..remove(id);
    progress.value = m;
  }

  static Future<void> download(DlVersion v) async {
    if (running(v.id)) return;
    _cancelled.remove(v.id);
    _setError(v.id, null);
    final p = DlProgress();
    _set(v.id, p);
    try {
      if (v.bundle != null) {
        await _bundle(v, p);
      } else if (v.source == 'beblia') {
        await _beblia(v, p);
      } else if (v.source == 'helloao' || v.source == 'ebible') {
        await _perChapter(v, p, mode: 'helloao');
      } else if (v.source == 'getbible') {
        await _perChapter(v, p, mode: 'getbible');
      } else if (v.source == 'bolls') {
        await _perChapter(v, p, mode: 'bolls');
      } else {
        throw Exception('مصدر غير مدعوم للتنزيل (${v.source})');
      }
      _clear(v.id);
    } catch (e) {
      final reason = e is _Cancelled ? null : dlErrorText(e);
      p.error = reason;
      if (reason != null) {
        _setError(v.id, reason);
        _cancelled.add(v.id); // stop the other parallel workers
      }
      _clear(v.id);
      if (e is! _Cancelled) rethrow;
    }
  }

  static void _checkCancel(String id) {
    if (_cancelled.contains(id)) throw _Cancelled();
  }

  static Future<http.Response> _get(String url, {int secs = 60}) async {
    final r = await http.get(Uri.parse(url)).timeout(Duration(seconds: secs));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    return r;
  }

  static Future<void> _bundle(DlVersion v, DlProgress p) async {
    final b = v.bundle!;
    p.message = 'تنزيل الحزمة الكاملة والتحقق منها';
    _set(v.id, p);
    final raw = (await _get(b.url, secs: 120)).bodyBytes;
    if (b.sha.isNotEmpty) {
      final h = await Sha256().hash(raw);
      if (hex(h.bytes) != b.sha) throw Exception('بصمة الحزمة غير مطابقة.');
    }
    final root = jsonDecode(utf8.decode(raw));
    final chapters = <String, Map<String, Map<String, String>>>{};
    var count = 0;
    for (final book in (root['books'] as List? ?? [])) {
      final bIdx = osisIndex('${book['id']}');
      if (bIdx <= 0) continue;
      final bc = <String, Map<String, String>>{};
      for (final ch in (book['chapters'] as List? ?? [])) {
        final map = <String, String>{};
        for (final row in (ch['content'] as List? ?? [])) {
          if (row is Map && row['type'] == 'verse' && '${row['text'] ?? ''}'.trim().isNotEmpty) {
            map['${row['number']}'] = '${row['text']}'.trim();
          }
        }
        if (map.isNotEmpty) {
          bc['${ch['chapter'] ?? ch['number']}'] = map;
          count++;
        }
      }
      if (bc.isNotEmpty) chapters['$bIdx'] = bc;
    }
    if (b.books > 0 && chapters.length != b.books) throw Exception('الحزمة غير مكتملة.');
    p.done = p.total = count;
    _set(v.id, p);
    await TranslationStore.save(v.id, {
      'id': v.id, 'name': v.name, 'source': v.source,
      'downloadedAt': DateTime.now().millisecondsSinceEpoch, 'complete': true, 'chapters': chapters,
    });
  }

  static Future<void> _beblia(DlVersion v, DlProgress p) async {
    p.message = 'تنزيل ملف الترجمة الكامل';
    _set(v.id, p);
    final xml = utf8.decode((await _get('${BebliaRepo.base}${v.file}')).bodyBytes);
    final parsed = BebliaRepo.parseAll(xml);
    if (parsed.isEmpty) throw Exception('ملف الترجمة فارغ أو تعذر تحليله');
    final chapters = <String, Map<String, Map<String, String>>>{};
    var count = 0;
    parsed.forEach((b, chs) {
      final bc = <String, Map<String, String>>{};
      chs.forEach((c, map) {
        if (map.isNotEmpty) {
          bc['$c'] = {for (final e in map.entries) '${e.key}': e.value};
          count++;
        }
      });
      if (bc.isNotEmpty) chapters['$b'] = bc;
    });
    p.done = p.total = count;
    _set(v.id, p);
    await TranslationStore.save(v.id, {
      'id': v.id, 'name': v.name, 'source': v.source,
      'downloadedAt': DateTime.now().millisecondsSinceEpoch, 'complete': true, 'chapters': chapters,
    });
  }

  /// Per-chapter download with 5 parallel workers, partial checkpoint saves, resume of
  /// chapters already stored (the page's helloao/bolls path).
  static Future<void> _perChapter(DlVersion v, DlProgress p, {required String mode}) async {
    List<(int, int)> bookChapters;
    final osisOf = <int, String>{};
    if (mode == 'helloao') {
      final api = v.apiId ?? v.id;
      final books = (jsonDecode((await _get('${BibleRepo.base}/$api/books.json')).body)['books'] as List);
      bookChapters = [
        for (final bk in books)
          if (osisIndex('${bk['id']}') > 0 && ((bk['numberOfChapters'] as num?) ?? 0) > 0)
            (osisIndex('${bk['id']}'), (bk['numberOfChapters'] as num).toInt()),
      ];
      for (final bk in books) {
        final i = osisIndex('${bk['id']}');
        if (i > 0) osisOf[i] = '${bk['id']}';
      }
    } else if (mode == 'getbible') {
      final api = v.apiId ?? v.id;
      final root = jsonDecode((await _get('https://api.getbible.net/v2/$api.json', secs: 120)).body);
      bookChapters = [
        for (final bk in (root['books'] as List? ?? []))
          if (bk is Map && (bk['nr'] as num?) != null && (bk['chapters'] as List? ?? []).isNotEmpty)
            ((bk['nr'] as num).toInt(), (bk['chapters'] as List).length),
      ];
    } else {
      final start = v.ntOnly ? 40 : 1;
      bookChapters = [for (var b = start; b <= 66; b++) (b, dlBookChapters[b - 1])];
    }
    if (bookChapters.isEmpty) throw Exception('لا أسفار متاحة لهذه الترجمة.');

    final rec = await TranslationStore.record(v.id);
    final chapters = <String, Map<String, Map<String, String>>>{};
    if (rec?['chapters'] is Map) {
      (rec!['chapters'] as Map).forEach((b, chs) {
        chapters['$b'] = {
          for (final ce in (chs as Map).entries)
            ce.key.toString(): {for (final ve in (ce.value as Map).entries) ve.key.toString(): ve.value.toString()},
        };
      });
    }
    final realJobs = <(int, int)>[];
    for (final bc in bookChapters) {
      for (var c = 1; c <= bc.$2; c++) {
        if ((chapters['${bc.$1}']?['$c'] ?? {}).isEmpty) realJobs.add((bc.$1, c));
      }
    }
    p.total = realJobs.length + chapters.values.fold<int>(0, (n, x) => n + x.length);
    p.done = p.total - realJobs.length;
    p.message = 'تنزيل الإصحاحات';
    _set(v.id, p);

    var jobIndex = 0;
    var pending = 0;
    Future<void> savePartial() async {
      await TranslationStore.save(v.id, {
        'id': v.id, 'name': v.name, 'source': v.source,
        'downloadedAt': DateTime.now().millisecondsSinceEpoch, 'complete': false, 'chapters': chapters,
      });
      pending = 0;
    }

    Future<void> worker() async {
      while (true) {
        _checkCancel(v.id);
        final i = jobIndex++;
        if (i >= realJobs.length) return;
        final job = realJobs[i];
        Map<int, String> map = {};
        Object? err;
        for (var attempt = 0; attempt < 3; attempt++) {
          _checkCancel(v.id);
          try {
            if (mode == 'helloao') {
              final api = v.apiId ?? v.id;
              map = await BibleRepo().chapter(api, osisOf[job.$1] ?? '${job.$1}', job.$2);
            } else if (mode == 'getbible') {
              final api = v.apiId ?? v.id;
              final body = jsonDecode((await _get('https://api.getbible.net/v2/$api/${job.$1}/${job.$2}.json')).body);
              map = {
                for (final row in (body['verses'] as List? ?? []))
                  if (row is Map && ((row['verse'] as num?) ?? 0) > 0 && '${row['text'] ?? ''}'.trim().isNotEmpty)
                    (row['verse'] as num).toInt(): '${row['text']}'.replaceAll(RegExp(r'<[^>]+>'), '').replaceAll(RegExp(r'\s+'), ' ').trim(),
              };
            } else {
              map = await BollsRepo().chapter(v.id, job.$1, job.$2);
            }
            if (map.isNotEmpty) break;
          } catch (e) {
            err = e;
            await Future.delayed(const Duration(milliseconds: 400));
          }
        }
        _checkCancel(v.id);
        if (map.isEmpty) throw Exception('تعذر تنزيل سفر ${job.$1} إصحاح ${job.$2}${err != null ? ' ($err)' : ''}');
        chapters.putIfAbsent('${job.$1}', () => {})['${job.$2}'] = {for (final e in map.entries) '${e.key}': e.value};
        p.done++;
        pending++;
        if (pending >= 8) await savePartial();
        _set(v.id, p);
      }
    }

    await Future.wait([for (var w = 0; w < 5; w++) worker()]);
    _checkCancel(v.id);
    await TranslationStore.save(v.id, {
      'id': v.id, 'name': v.name, 'source': v.source,
      'downloadedAt': DateTime.now().millisecondsSinceEpoch, 'complete': true, 'chapters': chapters,
    });
  }

  static String hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

class _Cancelled implements Exception {}

/// OSIS book codes in the page's BOOKS order (1-based index = book number).
const osisCodes = [
  'GEN', 'EXO', 'LEV', 'NUM', 'DEU', 'JOS', 'JDG', 'RUT', '1SA', '2SA', '1KI', '2KI', '1CH', '2CH', 'EZR', 'NEH', 'EST', 'JOB', 'PSA', 'PRO', 'ECC', 'SNG', 'ISA', 'JER', 'LAM', 'EZK', 'DAN', 'HOS', 'JOL', 'AMO', 'OBA', 'JON', 'MIC', 'NAM', 'HAB', 'ZEP', 'HAG', 'ZEC', 'MAL',
  'MAT', 'MRK', 'LUK', 'JHN', 'ACT', 'ROM', '1CO', '2CO', 'GAL', 'EPH', 'PHP', 'COL', '1TH', '2TH', '1TI', '2TI', 'TIT', 'PHM', 'HEB', 'JAS', '1PE', '2PE', '1JN', '2JN', '3JN', 'JUD', 'REV',
];

/// OSIS code for a 1-based book number; '' when out of range.
String osisCode(int book) => book >= 1 && book <= osisCodes.length ? osisCodes[book - 1] : '';

/// 1-based index of an OSIS book code in the page's BOOKS order; 0 when unknown.
int osisIndex(String code) {
  return osisCodes.indexOf(code.toUpperCase()) + 1;
}
