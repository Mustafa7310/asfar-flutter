import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'pack_schema.dart';
import '../core/log.dart';

/// قراءة واحدة في آية: نصها اليوناني والشهود الذين يقرأونها.
class MsReading {
  final String text;
  final List<String> witnesses;
  const MsReading(this.text, this.witnesses);
}

/// فهرس شواهد المخطوطات (CNTR): آية → قراءات → شهود.
///
/// البيانات تُنزَّل مرة واحدة من رابط حزمة `msdata` (فهرس مضغوط ١.٦ م.ب) وتُخزَّن
/// على الجهاز، فتُقرأ بعدها بلا إنترنت. الرخصة CC BY-SA 4.0 والنسبة محفوظتان
/// في الحزمة نفسها وتظهران في «التراخيص والمصادر».
class MsIndex {
  MsIndex._();
  static final instance = MsIndex._();

  static const _fileName = 'asfar_ms_index_v1.json.gz';
  static const _cacheVersion = 1;

  Map<int, List<MsReading>> verses = {};
  Map<String, int> witnessClass = {};
  String license = '';
  String attribution = '';
  bool loaded = false;
  String? error;

  int get verseCount => verses.length;
  int get witnessCount => witnessClass.length;

  /// مفتاح الآية كما في CNTR: book*1000000 + chapter*1000 + verse.
  static int key(int book, int chapter, int verse) => book * 1000000 + chapter * 1000 + verse;

  Future<File> _cacheFile() async {
    final d = await getApplicationDocumentsDirectory();
    return File('${d.path}/$_fileName');
  }

  /// يحمّل الفهرس من الجهاز، وينزّله من الحزمة أول مرة. يعيد false عند التعذر
  /// ويضع السبب في [error].
  Future<bool> ensureLoaded(AbdPack pack, {bool force = false}) async {
    if (loaded && !force) return true;
    error = null;
    try {
      final f = await _cacheFile();
      if (!force && f.existsSync()) {
        final ok = await _parse(f.readAsBytesSync());
        if (ok) return true;
      }
      if (pack.indexUrl.isEmpty) {
        error = 'الحزمة لا تحمل رابط فهرس.';
        return false;
      }
      final r = await http.get(Uri.parse(pack.indexUrl)).timeout(const Duration(seconds: 90));
      if (r.statusCode != 200) {
        error = 'تعذر تنزيل فهرس المخطوطات (رمز ${r.statusCode}).';
        return false;
      }
      await f.writeAsBytes(r.bodyBytes);
      final ok = await _parse(r.bodyBytes);
      if (!ok && error == null) error = 'ملف الفهرس غير صالح.';
      return ok;
    } catch (e) {
      quietCatch(e);
      error = 'تعذر تنزيل فهرس المخطوطات: $e';
      return false;
    }
  }

  Future<bool> _parse(List<int> bytes) async {
    try {
      final raw = gzip.decode(bytes);
      final j = jsonDecode(utf8.decode(raw));
      if (j is! Map || j['v'] != _cacheVersion && j['v'] != 1) {
        error = 'نسخة فهرس غير معروفة.';
        return false;
      }
      license = '${j['license'] ?? ''}';
      attribution = '${j['attribution'] ?? ''}';
      witnessClass = {
        for (final e in (j['witnesses'] as Map? ?? const {}).entries) '${e.key}': (e.value as num).toInt(),
      };
      final vs = <int, List<MsReading>>{};
      (j['verses'] as Map? ?? const {}).forEach((k, v) {
        final id = int.tryParse('$k');
        if (id == null || v is! List) return;
        final list = <MsReading>[];
        for (final e in v) {
          if (e is List && e.length >= 2 && e[0] is String && e[1] is List) {
            list.add(MsReading(e[0] as String, [for (final w in e[1] as List) '$w']));
          }
        }
        if (list.isNotEmpty) vs[id] = list;
      });
      verses = vs;
      loaded = true;
      return true;
    } catch (e) {
      quietCatch(e);
      error = 'تعذر قراءة فهرس المخطوطات.';
      return false;
    }
  }

  List<MsReading> forVerse(int book, int chapter, int verse) => verses[key(book, chapter, verse)] ?? const [];

  Future<void> clearCache() async {
    verses = {};
    witnessClass = {};
    loaded = false;
    try {
      final f = await _cacheFile();
      if (f.existsSync()) f.deleteSync();
    } catch (e) {
      quietCatch(e);
    }
  }
}

/// مرجع آية مستخرج من كلام المستخدم: اسم سفر عربي (مع أو بلا «ال») ثم رقمان،
/// بأرقام عربية أو لاتينية، وبفواصل «:» أو «،» أو مسافة.
class VerseRef {
  final int book, chapter, verse;
  const VerseRef(this.book, this.chapter, this.verse);
  @override
  String toString() => '$book:$chapter:$verse';
}

const _arDigits = {'٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9'};

String _latinDigits(String s) {
  final b = StringBuffer();
  for (final ch in s.split('')) {
    b.write(_arDigits[ch] ?? ch);
  }
  return b.toString();
}

/// يبحث عن أول مرجع آية في النص. [bookNames] أسماء الأسفار بالعربية (١..٦٦).
VerseRef? parseVerseRef(String text, List<String> bookNames) {
  final t = _latinDigits(text);
  for (var i = 0; i < bookNames.length; i++) {
    final name = bookNames[i].trim();
    if (name.isEmpty) continue;
    // «متى» أو «إنجيل متى» أو «سفر التكوين»: نبحث الاسم وحده.
    final idx = t.indexOf(name);
    if (idx < 0) continue;
    final after = t.substring(idx + name.length);
    final m = RegExp(r'^[^\d]{0,6}(\d{1,3})\s*[:،.\-]?\s*(\d{1,3})').firstMatch(after);
    if (m == null) continue;
    final ch = int.tryParse(m.group(1)!) ?? 0;
    final v = int.tryParse(m.group(2)!) ?? 0;
    if (ch > 0 && v > 0) return VerseRef(i + 1, ch, v);
  }
  return null;
}

/// نص الشواهد الذي يُمرَّر للنموذج: كل قراءة في سطر ومعها شهودها.
String msEvidenceText(List<MsReading> readings, {int maxReadings = 6, int maxWitnesses = 10}) {
  if (readings.isEmpty) return '';
  final b = StringBuffer();
  var n = 0;
  for (final r in readings) {
    if (n >= maxReadings) break;
    final ws = r.witnesses.take(maxWitnesses).join('، ');
    final more = r.witnesses.length > maxWitnesses ? ' وآخرون (${r.witnesses.length})' : '';
    b.writeln('- «${r.text}» ← $ws$more');
    n++;
  }
  return b.toString();
}
