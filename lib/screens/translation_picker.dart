import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/dl_service.dart';

/// ترجمة واحدة في منتقي القراءة: نفس مدخلات فهرس التنزيلات الذي تبني عليه صفحة
/// المقارنة قائمتها، فالقائمتان تعرضان الترجمات نفسها بالترتيب نفسه.
class TranslationEntry {
  final String id, name, shortName, group, lang;
  final bool rtl;
  final BibleVersion? version;
  const TranslationEntry({required this.id, required this.name, required this.shortName, required this.group, required this.lang, required this.rtl, this.version});

  /// ترجمة جاهزة للتحميل من BibleRepo: من القائمة الثابتة إن وُجدت، وإلا تُبنى
  /// من معرّف الفهرس كما تفعل صفحة المقارنة مع الترجمات غير المنزَّلة.
  BibleVersion get asVersion =>
      version ?? BibleVersion(id.startsWith('HELLOAO_') ? id.substring(8) : id, name, shortName, rtl);
}

/// ترتيب مجموعات اللغات كما في صفحة المقارنة بالحرف.
const kTranslationGroupOrder = ['العربية', 'اللهجات العربية', 'الإنجليزية', 'الفرنسية', 'الألمانية', 'اليونانية', 'العبرية', 'اللاتينية', 'السريانية', 'المخطوطات', 'الهندية', 'الصينية', 'الإيطالية', 'الروسية'];

/// كل الترجمات بلا استثناء: فهرس التنزيلات كاملًا، ثم ما في القائمة الثابتة
/// ولم يرد في الفهرس. لا تصفية بمنزَّل أو غير منزَّل.
Future<List<TranslationEntry>> loadTranslationCatalog() async {
  final known = {for (final b in bibleVersions) b.api: b};
  final out = <TranslationEntry>[];
  try {
    for (final d in await DlCatalogService.all()) {
      final b = known[d.id];
      final lang = d.lang ?? '';
      out.add(TranslationEntry(
        id: d.id,
        name: d.name,
        shortName: (d.shortName ?? '').isEmpty ? d.id : d.shortName!,
        group: d.group.isEmpty ? 'أخرى' : d.group,
        lang: lang,
        rtl: b?.rtl ?? (lang.startsWith('ar') || lang.startsWith('he') || lang.startsWith('syr')),
        version: b,
      ));
    }
  } catch (_) {
    // فهرس الشبكة غير متاح: تبقى القائمة الثابتة وحدها بدل شاشة فارغة.
  }
  for (final b in bibleVersions) {
    if (out.any((x) => x.id == b.api)) continue;
    out.add(TranslationEntry(id: b.api, name: b.name, shortName: b.shortName, group: 'العربية', lang: 'ar', rtl: b.rtl, version: b));
  }
  return out;
}

/// منتقي ترجمة واحدة، ببطاقات المقارنة نفسها: مجموعة لكل لغة بترتيبها، وبطاقة
/// لكل ترجمة بحدّ التمييز عند الاختيار، مع بحث فوري.
Future<TranslationEntry?> pickTranslation(BuildContext context, List<TranslationEntry> catalog, {String? selectedId}) {
  return showDialog<TranslationEntry>(
    context: context,
    builder: (c) => _TranslationDialog(catalog: catalog, selectedId: selectedId),
  );
}

class _TranslationDialog extends StatefulWidget {
  final List<TranslationEntry> catalog;
  final String? selectedId;
  const _TranslationDialog({required this.catalog, this.selectedId});
  @override
  State<_TranslationDialog> createState() => _TranslationDialogState();
}

class _TranslationDialogState extends State<_TranslationDialog> {
  String q = '';
  final open = <String>{};

  int _ix(String g) => kTranslationGroupOrder.contains(g) ? kTranslationGroupOrder.indexOf(g) : 99;

  @override
  Widget build(BuildContext context) {
    final acc = AsfarPalette.accent;
    final filtered = q.trim().isEmpty
        ? widget.catalog
        : [for (final v in widget.catalog) if (v.name.toLowerCase().contains(q.toLowerCase()) || v.shortName.toLowerCase().contains(q.toLowerCase()) || v.lang.toLowerCase().contains(q.toLowerCase())) v];
    final groups = <String, List<TranslationEntry>>{};
    for (final v in filtered) {
      groups.putIfAbsent(v.group, () => []).add(v);
    }
    final keys = groups.keys.toList()..sort((a, b) => _ix(a).compareTo(_ix(b)));
    return Dialog(
      backgroundColor: AsfarPalette.card,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('اختر ترجمة للقراءة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          const SizedBox(height: 6),
          Text('كل الترجمات تظهر هنا، منزَّلة أو غير منزَّلة، بالترتيب نفسه الذي في صفحة المقارنة.', style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted)),
          const SizedBox(height: 10),
          TextField(
            style: TextStyle(color: AsfarPalette.text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'ابحث عن ترجمة أو لغة…', hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13), isDense: true, prefixIcon: const Icon(Icons.search, size: 18),
              filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
            ),
            onChanged: (t) => setState(() => q = t),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              for (final g in keys) ...[
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => open.contains(g) ? open.remove(g) : open.add(g)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Text(g, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                        child: Text('${groups[g]!.length}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                      ),
                      const Spacer(),
                      Icon(q.isNotEmpty || open.contains(g) ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: AsfarPalette.muted),
                    ]),
                  ),
                ),
                if (q.isNotEmpty || open.contains(g))
                  for (final v in groups[g]!)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.pop(context, v),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: v.id == widget.selectedId ? acc : AsfarPalette.border)),
                        child: Row(children: [
                          Container(
                            width: 22, height: 22,
                            decoration: BoxDecoration(color: v.id == widget.selectedId ? acc : Colors.transparent, borderRadius: BorderRadius.circular(6), border: Border.all(color: v.id == widget.selectedId ? acc : AsfarPalette.muted)),
                            child: v.id == widget.selectedId ? Icon(Icons.check, size: 16, color: AsfarPalette.onAccent) : null,
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(v.name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                          if (v.shortName.isNotEmpty && v.shortName != v.name)
                            Text(v.shortName, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
                        ]),
                      ),
                    ),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}
