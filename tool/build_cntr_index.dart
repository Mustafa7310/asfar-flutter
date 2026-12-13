// مولّد فهرس المخطوطات من نسخ CNTR الإلكترونية (CC BY-SA 4.0).
//
// الاستعمال:
//   git clone --depth 1 https://github.com/Center-for-New-Testament-Restoration/transcriptions.git /tmp/cntr
//   dart run tool/build_cntr_index.dart /tmp/cntr /tmp/ms-index.json.gz
//
// الناتج: JSON مضغوط فيه لكل آية جدول «القراءة → الشهود»، مع أسماء الشهود وطبقاتهم،
// ونصّ الرخصة والنسبة. الفهرس المشتق يبقى تحت CC BY-SA 4.0 كما تشترط رخصة المصدر.
import 'dart:convert';
import 'dart:io';

/// تنظيف ترميز MES: حذف علامات الترميز والفواصل، وإبقاء الحروف اليونانية وحدها.
String normGreek(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if ((r >= 0x0370 && r <= 0x03FF) || (r >= 0x1F00 && r <= 0x1FFF)) {
      b.writeCharCode(r);
    } else if (r == 0x20 || r == 0x09) {
      b.writeCharCode(0x20);
    }
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

void main(List<String> args) {
  final src = Directory(args.isNotEmpty ? args[0] : '/tmp/cntr');
  final outPath = args.length > 1 ? args[1] : '/tmp/ms-index.json.gz';
  if (!src.existsSync()) {
    stderr.writeln('مجلد CNTR غير موجود: ${src.path}');
    exit(2);
  }

  final witnessClass = <String, int>{};
  // آية → قراءة → شهود
  final verses = <int, Map<String, Set<String>>>{};

  void readDir(String dirName, int cls) {
    final d = Directory('${src.path}/$dirName');
    if (!d.existsSync()) return;
    for (final f in d.listSync().whereType<File>().where((f) => f.path.endsWith('.txt'))) {
      final w = f.uri.pathSegments.last.replaceAll('.txt', '');
      witnessClass[w] = cls;
      final text = f.readAsStringSync();
      for (final line in const LineSplitter().convert(text)) {
        final m = RegExp(r'^(\d{8})\s+(.*)$').firstMatch(line.trim());
        if (m == null) continue;
        final vid = int.parse(m.group(1)!);
        final reading = normGreek(m.group(2)!);
        if (reading.isEmpty) continue;
        (verses[vid] ??= {}).putIfAbsent(reading, () => <String>{}).add(w);
      }
    }
  }

  readDir('class 1', 1); // برديات
  readDir('class 2', 2); // خطوط كبيرة
  readDir('class 3', 3); // خطوط صغيرة
  readDir('critical texts', 9); // نصوص نقدية حديثة (CNTR SR وغيره)

  final kept = <int, List<List<Object>>>{};
  verses.forEach((vid, readings) {
    if (readings.length < 2) return; // لا اختلاف = لا فائدة
    final list = [
      for (final e in readings.entries) [e.key, (e.value.toList()..sort())],
    ]..sort((a, b) => (b[1] as List).length.compareTo((a[1] as List).length));
    kept[vid] = list;
  });

  final payload = {
    'v': 1,
    'license': 'CC BY-SA 4.0',
    'attribution': 'Electronic transcriptions: Center for New Testament Restoration (CNTR), Alan Bunning — CC BY-SA 4.0. الفهرس المشتق من هذه النسخ يبقى تحت الرخصة نفسها.',
    'source': 'https://github.com/Center-for-New-Testament-Restoration/transcriptions',
    'witnesses': witnessClass,
    'verses': {for (final e in kept.entries) '${e.key}': e.value},
  };
  final raw = utf8.encode(jsonEncode(payload));
  final gz = gzip.encode(raw);
  File(outPath).writeAsBytesSync(gz);
  final readings = kept.values.fold<int>(0, (a, l) => a + l.length);
  print('شهود: ${witnessClass.length} · آيات فيها اختلاف: ${kept.length} · قراءات: $readings');
  print('JSON خام: ${(raw.length / 1e6).toStringAsFixed(2)} م.ب · مضغوط: ${(gz.length / 1e6).toStringAsFixed(2)} م.ب → $outPath');
}
