import 'package:asfar/data/web_fetch.dart';

/// فحص حقيقي لمسار الجلب: بحث ثم قراءة صفحتين ثم طباعة ما سيصل للنموذج.
Future<void> main(List<String> args) async {
  final q = args.isEmpty ? 'أرامكو سعر السهم' : args.join(' ');
  final hits = await WebFetch.search(q, limit: 3);
  print('نتائج البحث: ${hits.length}');
  for (final h in hits) {
    print('  - ${h.title} → ${h.url}');
  }
  final pages = await WebFetch.research(q, pages: 2);
  print('صفحات قُرئت: ${pages.length}');
  for (final p in pages) {
    print('  * ${p.title} (${p.text.length} حرفاً) ${p.url}');
    print('    ${p.text.substring(0, p.text.length > 160 ? 160 : p.text.length)}');
  }
  final block = WebFetch.contextBlock(pages);
  print('حجم كتلة السياق: ${block.length} حرفاً');
}
