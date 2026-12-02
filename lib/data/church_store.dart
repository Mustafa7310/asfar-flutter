import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'church_extract.dart';

/// One edition (a work in one language/source) from the church catalogue shipped in assets/church/catalog.json.gz.
class ChEdition {
  final Map<String, dynamic> j;
  ChEdition(this.j);
  String get id => j['e'];
  String get card => j['c'];
  String get title => j['t'];
  String get author => j['a'];
  String get lang => j['l'];
  bool get rtl => j['dr'] == 'rtl';
  String get source => j['s'];
  String get license => j['lic'];
  String get kind => j['k'];
  int get size => (j['sz'] ?? 0) as int;
  int? get packed => j['pk'] as int?;
  int? get recipe => j['rk'] as int?;
  String get sourceUrl => j['su'];
  String get licenseUrl => j['lu'];
  String get attribution => j['at'] ?? '';
  String get coverage => j['cv'] ?? '';
  List<(String, String)> get parts => [for (final p in j['p'] as List) (p[0] as String, p[1] as String)];
}

class ChHeld {
  final Map<String, dynamic> j;
  ChHeld(this.j);
  String get title => j['t'];
  String get author => j['a'];
  String get reason => j['r'];
}

class ChCatalog {
  final List<ChEdition> items;
  final List<ChHeld> held;
  ChCatalog(this.items, this.held);
  static ChCatalog? _c;
  static Future<ChCatalog> load() async {
    if (_c != null) return _c!;
    final data = await rootBundle.load('assets/church/catalog.json.gz');
    final m = await compute(_decodeCatalog, data.buffer.asUint8List());
    _c = ChCatalog([for (final x in m['items']) ChEdition(Map<String, dynamic>.from(x))], [for (final x in m['held']) ChHeld(Map<String, dynamic>.from(x))]);
    return _c!;
  }
}

Map<String, dynamic> _decodeCatalog(Uint8List b) => jsonDecode(utf8.decode(gzip.decode(b))) as Map<String, dynamic>;

class ChPart {
  final String id, title;
  final List<ChPara> paras;
  ChPart(this.id, this.title, this.paras);
}

const chLangNames = {
  'en': 'الإنجليزية', 'la': 'اللاتينية', 'grc': 'اليونانية', 'syr': 'السريانية', 'cop': 'القبطية', 'xcl': 'الأرمنية القديمة', 'de': 'الألمانية', 'mul': 'متعددة',
};
const chSourceNames = {
  'ccel-batch1': 'آباء ما قبل نيقية · المجموعة الأساسية', 'church-batch2': 'التراث المسيحي بالإنجليزية · مكتبة CCEL', 'church-batch3': 'نصوص الآباء والتراث · مجموعة روجر بيرس',
  'church-batch4': 'النصوص اللاتينية · مجموعة CSEL', 'church-batch5': 'النصوص اللاتينية · آباء الكنيسة ١', 'church-batch6': 'النصوص اللاتينية · آباء الكنيسة ٢',
  'church-batch7': 'النصوص اللاتينية · آباء الكنيسة ٣', 'church-batch8': 'النصوص اللاتينية · آباء الكنيسة ٤', 'church-batch9': 'التراث اليوناني والقبطي',
  'church-batch10': 'التراث السرياني والصلوات', 'church-pta': 'أرشيف النصوص الآبائية · Patristic Text Archive', 'church-batch11': 'نصوص إضافية موثقة من مصادر متعددة',
  'hcf': 'نصوص الآباء · مستودع HCF', 'st-takla': 'تراث الكنيسة القبطية · الأنبا تكلا', 'takla': 'تراث الكنيسة القبطية · الأنبا تكلا',
  'pl': 'الآباء اللاتينيون · فهرس النصوص', 'coptic': 'نصوص التراث القبطي', 'syriac': 'نصوص التراث السرياني', 'New Advent': 'نصوص الآباء · فهرس نيو أدفنت',
  'liturgy:CCEL': 'الصلوات والكتب الطقسية · CCEL', 'liturgy:Archive.org': 'الصلوات والكتب الطقسية · أرشيف الإنترنت', 'ecw': 'الكتابات المسيحية المبكرة',
};
/// Reading-group order of the 0.11.0 page (batches first, then the older source keys).
int chSourceRank(String k) {
  final i = chSourceNames.keys.toList().indexOf(k);
  return i < 0 ? 999 : i;
}

String chSize(int bytes) {
  if (bytes <= 0) return '';
  final mb = bytes / 1048576;
  return mb >= 1 ? '${mb.toStringAsFixed(1)} MB' : '${(bytes / 1024).ceil()} KB';
}

/// Saved editions live as gzip JSON files under app storage (church/<editionId>.json.gz).
class ChurchStore {
  static Future<Directory> _dir() async {
    final d = await getApplicationSupportDirectory();
    final c = Directory('${d.path}/church');
    if (!await c.exists()) await c.create(recursive: true);
    return c;
  }

  static Future<File> _file(String id) async => File('${(await _dir()).path}/$id.json.gz');

  static Future<Set<String>> saved() async {
    final d = await _dir();
    return {
      await for (final f in d.list())
        if (f.path.endsWith('.json.gz')) f.uri.pathSegments.last.replaceAll('.json.gz', ''),
    };
  }

  static Future<void> delete(ChEdition e) async {
    final f = await _file(e.id);
    if (await f.exists()) await f.delete();
  }

  /// Reads a saved edition; parts get their titles from the catalogue.
  static Future<List<ChPart>> read(ChEdition e) async {
    final f = await _file(e.id);
    final bytes = await f.readAsBytes();
    final raw = await compute(_decodeParts, bytes);
    final titles = {for (final p in e.parts) p.$1: p.$2};
    return [
      for (final p in raw)
        ChPart(p['id'], titles[p['id']] ?? p['id'], [for (final x in p['p'] as List) ChPara.fromJson(x)]),
    ];
  }

  static Future<void> _write(ChEdition e, List<Map<String, dynamic>> parts) async {
    final order = [for (final p in e.parts) p.$1];
    parts.sort((a, b) => order.indexOf(a['id']).compareTo(order.indexOf(b['id'])));
    final f = await _file(e.id);
    final tmp = File('${f.path}.part');
    await tmp.writeAsBytes(gzip.encode(utf8.encode(jsonEncode(parts))));
    await tmp.rename(f.path);
  }

  /// Fetches and converts an edition's parts without saving them: the page's online reading
  /// (0.11.0 churchOnlineLoad), same fetch + SHA-256 checks + conversion as [save].
  static Future<List<ChPart>> fetchParts(ChEdition e, {void Function(double)? onProgress}) async {
    final raw = await _fetchRawParts(e, onProgress: onProgress);
    final titles = {for (final p in e.parts) p.$1: p.$2};
    return [
      for (final p in raw)
        ChPart('${p['id']}', titles['${p['id']}'] ?? '${p['id']}', [for (final x in p['p'] as List) ChPara.fromJson(x)]),
    ];
  }

  /// Saves an edition: bundled ones are copied from assets (no network); the rest are fetched,
  /// checked against the pinned SHA-256 of every source file, then converted to paragraphs.
  static Future<void> save(ChEdition e, {void Function(double)? onProgress}) async {
    final parts = await _fetchRawParts(e, onProgress: onProgress);
    await _write(e, parts);
    onProgress?.call(1);
  }

  static Future<List<Map<String, dynamic>>> _fetchRawParts(ChEdition e, {void Function(double)? onProgress}) async {
    if (e.packed != null) {
      final d = await rootBundle.load('assets/church/p${e.packed}.json.gz');
      final parts = await compute(_unpack, d.buffer.asUint8List());
      onProgress?.call(1);
      return parts;
    }
    final j = e.j;
    final kind = e.kind;
    if (e.recipe != null) {
      final rd = await rootBundle.load('assets/church/r${e.recipe}.json.gz');
      final texts = <Uint8List>[];
      var got = 0;
      final total = e.size > 0 ? e.size : 1;
      final client = http.Client();
      try {
        for (final i in j['in'] as List) {
          final res = await client.send(http.Request('GET', Uri.parse(i['u']))).timeout(const Duration(seconds: 40));
          if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
          final buf = BytesBuilder(copy: false);
          await for (final c in res.stream) {
            buf.add(c);
            got += c.length;
            onProgress?.call((got / total).clamp(0, 0.9).toDouble());
          }
          final bytes = buf.takeBytes();
          if (sha256.convert(bytes).toString() != i['h']) throw Exception('SHA mismatch');
          texts.add(bytes);
        }
      } finally {
        client.close();
      }
      final parts = await compute(_recipe, {'recipe': rd.buffer.asUint8List(), 'texts': texts});
      onProgress?.call(1);
      return parts;
    }
    // group the card's inputs by source file so each file is fetched and parsed once
    final byUrl = <String, Map<String, dynamic>>{};
    if (kind == 'batch1') {
      final v = j['vol'];
      byUrl[v['url']] = {'sha': v['sha'], 'inputs': const []};
    } else {
      for (final i in j['in'] as List) {
        final g = byUrl.putIfAbsent(i['u'], () => {'sha': i['h'], 'inputs': <dynamic>[]});
        (g['inputs'] as List).add(i);
      }
    }
    final total = e.size > 0 ? e.size : 1;
    var got = 0;
    final parts = <Map<String, dynamic>>[];
    final client = http.Client();
    try {
      for (final entry in byUrl.entries) {
        final res = await client.send(http.Request('GET', Uri.parse(entry.key))).timeout(const Duration(seconds: 40));
        if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
        final buf = BytesBuilder(copy: false);
        await for (final c in res.stream) {
          buf.add(c);
          got += c.length;
          onProgress?.call((got / total).clamp(0, 0.9).toDouble());
        }
        final bytes = buf.takeBytes();
        if (sha256.convert(bytes).toString() != entry.value['sha']) throw Exception('SHA mismatch');
        final r = await compute(_extract, {
          'kind': kind, 'src': j['src'] ?? '', 'bytes': bytes, 'inputs': entry.value['inputs'],
          'nd': j['nd'], 'rec': j['rec'],
        });
        parts.addAll(r);
      }
    } finally {
      client.close();
    }
    final want = {for (final p in e.parts) p.$1};
    if (want.isNotEmpty && !want.every((id) => parts.any((p) => p['id'] == id))) throw Exception('missing part');
    return parts;
  }
}

List<Map<String, dynamic>> _recipe(Map<String, dynamic> a) {
  final recipe = jsonDecode(utf8.decode(gzip.decode(a['recipe'] as Uint8List))) as List;
  return extractRecipe([for (final t in a['texts'] as List) utf8.decode(t as Uint8List, allowMalformed: true)], recipe);
}

List<dynamic> _decodeParts(Uint8List b) => jsonDecode(utf8.decode(gzip.decode(b))) as List;

List<Map<String, dynamic>> _extract(Map<String, dynamic> a) {
  final job = Map<String, dynamic>.from(a);
  job['text'] = utf8.decode(a['bytes'] as Uint8List, allowMalformed: true);
  job.remove('bytes');
  return extractFile(job);
}

/// Page payloads are [{partId, title, paragraphs:[{paragraphId,text,type}]}]; converts to the saved format.
List<Map<String, dynamic>> _unpack(Uint8List b) {
  final raw = jsonDecode(utf8.decode(gzip.decode(b))) as List;
  return [
    for (final p in raw)
      {
        'id': p['partId'],
        'p': [
          for (final x in p['paragraphs'] as List) ChPara('${x['paragraphId']}', '${x['text']}', '${x['type']}').toJson(),
        ],
      },
  ];
}
