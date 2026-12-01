import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/qtafsir.g.dart';
import '../data/qtafsir_repo.dart';
import '../data/quran_repo.dart' show arabicDigits;

/// Downloads tab "تفاسير القرآن الكريم": the page's p92 panel — 28 available tafsirs
/// in 7 schools with full-book download, and 24 unavailable ones with their reasons.
class QTafsirDownloadsTab extends StatefulWidget {
  const QTafsirDownloadsTab({super.key});
  @override
  State<QTafsirDownloadsTab> createState() => _QTafsirDownloadsTabState();
}

class _QTafsirDownloadsTabState extends State<QTafsirDownloadsTab> {
  final repo = QTafsirRepo();
  final open = <int>{};
  final counts = <String, int>{};
  final progress = <String, int>{};
  final cancelled = <String>{};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    for (final b in qTafsirBooks) {
      final n = await repo.cachedSurahCount(b.$1);
      if (mounted) setState(() => counts[b.$1] = n);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${arabicDigits(qTafsirBooks.length)} تفسيرًا متاحًا · ${arabicDigits(qTafsirUnavailable.length)} غير متوفر حاليًا',
            style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        const SizedBox(height: 4),
        const Text('تُحمَّل عند الطلب سورة سورة أثناء القراءة، أو نزّل الكتاب كله من هنا. التفاصيل في القائمة الجانبية ← التراخيص والمصادر.',
            style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 12),
        for (final g in qTafsirGroups.entries) ...[
          Builder(builder: (context) {
            final books = qTafsirBooks.where((b) => b.$5 == g.key).toList();
            final unav = qTafsirUnavailable.where((u) => u.$3 == g.key).toList();
            if (books.isEmpty && unav.isEmpty) return const SizedBox.shrink();
            final isOpen = open.contains(g.key);
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
              child: Column(children: [
                GestureDetector(
                  onTap: () => setState(() => isOpen ? open.remove(g.key) : open.add(g.key)),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: Row(children: [
                      Expanded(child: Text(g.value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                      Text('${arabicDigits(books.length + unav.length)} تفسير', style: const TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                      const SizedBox(width: 8),
                      Icon(isOpen ? Icons.remove : Icons.add, size: 18, color: AsfarPalette.muted),
                    ]),
                  ),
                ),
                if (isOpen) ...[
                  const Divider(height: 1, color: AsfarPalette.border),
                  for (final b in books) _row(b),
                  for (final u in unav)
                    ListTile(
                      dense: true,
                      title: Text(u.$2.isEmpty ? u.$1 : '${u.$1} · ${u.$2}', style: const TextStyle(fontSize: 14, color: AsfarPalette.muted)),
                      subtitle: Text(u.$4, style: const TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    ),
                ],
              ]),
            );
          }),
        ],
        const SizedBox(height: 8),
      ]),
    );
  }

  Widget _row((String, String, String, int?, int, String) b) {
    final slug = b.$1;
    final n = counts[slug] ?? 0;
    final full = n >= 114;
    final p = progress[slug];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${b.$2} · ${b.$3}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        const SizedBox(height: 2),
        Text(full ? 'محمّل بالكامل' : n > 0 ? '${arabicDigits(n)} من ١١٤ سورة على الجهاز' : 'يُجلب سورة سورة أثناء القراءة',
            style: const TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 8),
        if (p != null) ...[
          LinearProgressIndicator(value: p / 114, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('تنزيل الكتاب · ${arabicDigits(p)}/١١٤', style: const TextStyle(fontSize: 12, color: AsfarPalette.muted))),
            GestureDetector(
              onTap: () => cancelled.add(slug),
              child: const Text('إلغاء', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            ),
          ]),
        ] else
          Row(children: [
            const Spacer(),
            if (full || n > 0)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 14),
                child: GestureDetector(
                  onTap: () async {
                    await repo.deleteAll(slug);
                    _refresh();
                  },
                  child: const Text('حذف', style: TextStyle(fontSize: 13, color: Colors.redAccent)),
                ),
              ),
            if (!full)
              GestureDetector(
                onTap: () async {
                  setState(() { progress[slug] = n; cancelled.remove(slug); });
                  await repo.downloadAll(slug,
                      onProgress: (d) { if (mounted) setState(() => progress[slug] = d); },
                      cancelled: () => cancelled.contains(slug));
                  if (mounted) setState(() => progress.remove(slug));
                  _refresh();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.accent.withValues(alpha: .35))),
                  child: const Text('تنزيل الكتاب كله', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
                ),
              ),
          ]),
      ]),
    );
  }
}
