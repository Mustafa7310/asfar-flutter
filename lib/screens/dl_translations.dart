import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/dl_catalog.dart';
import '../data/dl_service.dart';
import '../data/quran_repo.dart' show arabicDigits;
import '../data/translation_store.dart';

/// Downloads tab "الترجمات": the page's grouped accordion of all Bible translations
/// (static catalog + live HelloAO editions), with download/cancel/delete per row.
class TranslationsDownloadsTab extends StatefulWidget {
  const TranslationsDownloadsTab({super.key});
  @override
  State<TranslationsDownloadsTab> createState() => _TranslationsDownloadsTabState();
}

class _TranslationsDownloadsTabState extends State<TranslationsDownloadsTab> {
  List<DlVersion>? versions;
  Set<String> downloaded = {};
  final open = <String>{};
  String q = '';
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
    TranslationDownloader.progress.addListener(_onProgress);
  }

  @override
  void dispose() {
    TranslationDownloader.progress.removeListener(_onProgress);
    super.dispose();
  }

  void _onProgress() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final v = await DlCatalogService.all();
      final ids = await TranslationStore.downloadedIds();
      if (mounted) setState(() { versions = v; downloaded = ids; });
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر تحميل قائمة الترجمات.');
    }
  }

  String _coverage(DlVersion v) {
    if (v.ntOnly) return 'العهد الجديد فقط';
    if (v.bundle != null && v.bundle!.books > 0 && v.bundle!.books < 66) return '٤٤ سفرًا منشورًا';
    if (v.bundle != null || v.source == 'beblia') return 'الكتاب كاملًا';
    return 'التغطية حسب الكتالوج';
  }

  String? _size(DlVersion v) {
    if (v.bundle != null && v.bundle!.bytes > 0) {
      final mb = (v.bundle!.bytes / 1048576).toStringAsFixed(1);
      const en = ['0','1','2','3','4','5','6','7','8','9'];
      const ar = ['٠','١','٢','٣','٤','٥','٦','٧','٨','٩'];
      var s = mb;
      for (var i = 0; i < 10; i++) { s = s.replaceAll(en[i], ar[i]); }
      return 'الحجم المتوقع: ≈$s م.ب';
    }
    if (v.source == 'beblia') return 'الحجم المتوقع: ≈٢٫٥ م.ب';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) return Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: const TextStyle(color: AsfarPalette.muted)));
    final vs = versions;
    if (vs == null) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent)));
    final groups = <String>[];
    for (final v in vs) {
      if (!groups.contains(v.group)) groups.add(v.group);
    }
    for (final p in dlPlaceholders) {
      if (!groups.contains(p.group)) groups.add(p.group);
    }
    final prog = TranslationDownloader.progress.value;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('تنزيلات الترجمات', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, height: 1.4, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            const Text('نزّل الترجمة كاملة مرة واحدة. بعد اكتمال التنزيل ستظهر في المقارنة والقراءة وإعدادات البحث، وستُقرأ النصوص من ذاكرة الجهاز بدل طلبها من الإنترنت مع كل تغيير.',
                style: TextStyle(fontSize: 14, height: 1.6, color: AsfarPalette.muted)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              _pill('كل الترجمات: ${arabicDigits(vs.length + dlPlaceholders.length)}', AsfarPalette.muted, AsfarPalette.inset),
              _pill('تم تنزيلها: ${arabicDigits(downloaded.length)}', AsfarPalette.accent, AsfarPalette.accent.withValues(alpha: .12)),
            ]),
            const SizedBox(height: 10),
            SizedBox(
              height: 40,
              child: TextField(
                onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                style: const TextStyle(fontSize: 14, color: AsfarPalette.text),
                decoration: InputDecoration(
                  hintText: 'ابحث عن ترجمة أو لغة...', hintStyle: const TextStyle(color: AsfarPalette.muted, fontSize: 14),
                  filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(horizontal: 15),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        for (final g in groups) ...[
          Builder(builder: (context) {
            final items = vs.where((v) => v.group == g && (q.isEmpty || '${v.name} ${v.group} ${v.id}'.toLowerCase().contains(q))).toList()..sort((a, b) => a.name.compareTo(b.name));
            final phs = dlPlaceholders.where((p) => p.group == g && (q.isEmpty || '${p.name} ${p.group}'.toLowerCase().contains(q))).toList();
            if (items.isEmpty && phs.isEmpty) return const SizedBox.shrink();
            final isOpen = open.contains(g) || q.isNotEmpty;
            return Column(children: [
                GestureDetector(
                  onTap: () => setState(() => open.contains(g) ? open.remove(g) : open.add(g)),
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
                    child: Row(children: [
                      Expanded(child: Text(g, style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                        child: Text('${arabicDigits(items.length + phs.length)} ترجمة', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted, height: 1.6)),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 34, height: 34, alignment: Alignment.center,
                        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                        child: Text(isOpen ? '−' : '+', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AsfarPalette.text, height: 1.1)),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 10),
                if (isOpen) ...[
                  for (final v in items) _row(v, prog[v.id]),
                  for (final ph in phs)
                    ListTile(
                      dense: true,
                      title: Text(ph.name, style: const TextStyle(fontSize: 14, color: AsfarPalette.muted)),
                      subtitle: Text('${dlKindLabels[ph.kind] ?? ph.kind} · ${ph.reason}', style: const TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    ),
                ],
              ]);
          }),
        ],
        const SizedBox(height: 8),
      ]),
    );
  }

  Widget _pill(String t, Color c, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
      );

  Widget _row(DlVersion v, DlProgress? p) {
    final isDl = downloaded.contains(v.id);
    final subtitle = [dlKindLabels[v.kind] ?? v.kind, _coverage(v), _size(v)].whereType<String>().join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(v.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        const SizedBox(height: 2),
        Text(subtitle, style: const TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 8),
        if (p != null) ...[
          LinearProgressIndicator(value: p.total > 0 ? p.done / p.total : null, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('${p.message} · ${arabicDigits(p.done)}/${arabicDigits(p.total)}', style: const TextStyle(fontSize: 12, color: AsfarPalette.muted))),
            GestureDetector(
              onTap: () => TranslationDownloader.cancel(v.id),
              child: const Text('إلغاء', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            ),
          ]),
        ] else
          Row(children: [
            const Spacer(),
            if (isDl)
              GestureDetector(
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      backgroundColor: AsfarPalette.card,
                      content: const Text('حذف النسخة المحمّلة من هذا الجهاز؟', style: TextStyle(color: AsfarPalette.text)),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
                        TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف', style: TextStyle(color: Colors.redAccent))),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await TranslationStore.delete(v.id);
                    setState(() => downloaded.remove(v.id));
                  }
                },
                child: const Text('حذف', style: TextStyle(fontSize: 13, color: Colors.redAccent)),
              )
            else
              GestureDetector(
                onTap: () async {
                  try {
                    await TranslationDownloader.download(v);
                  } catch (_) {}
                  final ids = await TranslationStore.downloadedIds();
                  if (mounted) setState(() => downloaded = ids);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.accent.withValues(alpha: .35))),
                  child: const Text('تنزيل الترجمة كاملة', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
                ),
              ),
          ]),
      ]),
    );
  }
}
