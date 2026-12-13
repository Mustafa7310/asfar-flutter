// أداة قياس: كم نتيجة يجد البحث قبل تحسين التطبيع وبعده، على نص عربي حقيقي
// يشحنه التطبيق (ملفات التقليد الكنسي المضغوطة). تُشغَّل بـ`dart run tool/search_norm_check.dart`.
import 'dart:convert';
import 'dart:io';

import '../lib/data/ar_normalize.dart';

/// يستخرج النصوص العربية من JSON (أي قيمة نصية فيها حروف عربية بطول كافٍ).
void collect(dynamic v, List<String> out) {
  if (v is String) {
    if (v.runes.any((r) => r >= 0x0600 && r <= 0x06FF) && v.length > 12) out.add(v);
  } else if (v is List) {
    for (final e in v) {
      collect(e, out);
    }
  } else if (v is Map) {
    for (final e in v.values) {
      collect(e, out);
    }
  }
}

int countHits(List<String> texts, String q, {required bool improved}) {
  final norm = improved ? arNorm : arNormLegacy;
  final nq = norm(q);
  if (nq.length < 2) return 0;
  final stems = improved ? arQueryStems(q) : const <String>[];
  final variants = improved ? arQueryVariants(q) : const <String>[];
  var n = 0;
  for (final t in texts) {
    final nt = norm(t);
    if (nt.contains(nq) || stems.any(nt.contains) || variants.any(nt.contains)) n++;
  }
  return n;
}

void main(List<String> args) {
  final texts = <String>[];
  for (final f in Directory('assets/church').listSync().whereType<File>().where((f) => f.path.endsWith('.json.gz'))) {
    try {
      collect(jsonDecode(utf8.decode(gzip.decode(f.readAsBytesSync()))), texts);
    } catch (_) {}
  }
  for (final f in [File('assets/timeline/timeline_pack.json'), File('assets/commentary/quoting-passages.json')]) {
    if (f.existsSync()) {
      try {
        collect(jsonDecode(f.readAsStringSync()), texts);
      } catch (_) {}
    }
  }
  print('المشحون مع التطبيق: ${texts.length} مقطعًا عربيًا');
  final qi = args.indexOf('--quran');
  final quranTexts = <String>[];
  if (qi >= 0 && qi + 1 < args.length) {
    final f = File(args[qi + 1]);
    if (f.existsSync()) {
      try {
        collect(jsonDecode(f.readAsStringSync()), quranTexts);
      } catch (_) {}
    }
    print('القرآن العثماني: ${quranTexts.length} آية');
  }

  const queries = [
    'الانجيل', 'الإنجيل', 'موسي', 'موسى', 'صلاه', 'الصلاة', 'الزكوه', 'الزكاة',
    'ابراهيم', 'إبراهيم', 'القران', 'القرآن', 'التوراه', 'التوراة', 'عيسي', 'عيسى',
    'مسيح', 'المسيح', 'رحمه', 'الرحمة', 'خطيئه', 'الخطيئة', 'اسرائيل', 'إسرائيل',
  ];
  void table(String label, List<String> corpus) {
    print('\n### $label (${corpus.length} مقطعًا)');
    print('| السؤال | قبل | بعد |');
    print('| --- | --- | --- |');
    var before = 0, after = 0;
    final swB = Stopwatch()..start();
    final bCounts = [for (final q in queries) countHits(corpus, q, improved: false)];
    swB.stop();
    final swA = Stopwatch()..start();
    final aCounts = [for (final q in queries) countHits(corpus, q, improved: true)];
    swA.stop();
    for (var i = 0; i < queries.length; i++) {
      before += bCounts[i];
      after += aCounts[i];
      print('| ${queries[i]} | ${bCounts[i]} | ${aCounts[i]} |');
    }
    print('الإجمالي: قبل $before · بعد $after');
    print('الزمن: قبل ${swB.elapsedMilliseconds} م.ث · بعد ${swA.elapsedMilliseconds} م.ث');
  }

  table('نص مشحون مع التطبيق', texts);
  if (quranTexts.isNotEmpty) table('القرآن العثماني', quranTexts);
}
