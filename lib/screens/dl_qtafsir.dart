import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/downloader.dart' show dlErrorText;
import '../data/qtafsir.g.dart';
import '../data/qtafsir_repo.dart';
import 'dl_ui.dart';

/// Downloads tab "تفاسير القرآن الكريم": the page's p90 panel — 28 available tafsirs
/// in 7 groups with full-book download, and 24 unavailable ones with their reasons.
class QTafsirDownloadsTab extends StatefulWidget {
  const QTafsirDownloadsTab({super.key});
  @override
  State<QTafsirDownloadsTab> createState() => _QTafsirDownloadsTabState();
}

class _QTafsirDownloadsTabState extends State<QTafsirDownloadsTab> {
  final repo = QTafsirRepo();
  final open = <int>{};
  final counts = <String, int>{};
  final busy = <String>{};
  String msg = '';
  String q = '';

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

  /// The page's dlAll: loops the 114 surahs, reporting "تنزيل X: السورة n من 114" in the
  /// intro message line; on failure "توقف التنزيل عند السورة n: err"; on success "اكتمل تنزيل X".
  Future<void> _dlAll((String, String, String, int?, int, String) b) async {
    setState(() => busy.add(b.$1));
    var last = 0;
    try {
      await repo.downloadAll(b.$1, onProgress: (d) {
        last = d;
        if (mounted) setState(() { counts[b.$1] = d; msg = 'تنزيل ${b.$2}: السورة $d من 114'; });
      });
      if (mounted) setState(() => msg = 'اكتمل تنزيل ${b.$2}');
    } catch (e) {
      if (mounted) setState(() => msg = 'توقف التنزيل عند السورة ${last + 1}: ${dlErrorText(e)}');
    }
    if (mounted) setState(() => busy.remove(b.$1));
    _refresh();
  }

  Future<void> _rm((String, String, String, int?, int, String) b) async {
    await repo.deleteAll(b.$1);
    _refresh();
  }

  Widget _card((String, String, String, int?, int, String) b) {
    final n = counts[b.$1] ?? 0;
    return DlCard(
      pad: const EdgeInsets.all(12),
      lineGap: 4,
      actionsAlign: AlignmentDirectional.centerStart,
      title: [TextSpan(text: b.$2)],
      lines: [
        dlLine(b.$3),
        dlLine(n > 0 ? 'السور المحفوظة: $n من 114' : 'غير محفوظ بعد'),
      ],
      actions: [
        DlBtn('تنزيل', accent: true, icon: true, fontSize: 12.5, onTap: busy.contains(b.$1) ? null : () => _dlAll(b)),
        if (n > 0) DlBtn('حذف', fontSize: 12.5, onTap: () => _rm(b)),
      ],
    );
  }

  Widget _ucard((String, String, int, String) u) => Opacity(
        opacity: .55,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: dlCardDeco(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(u.$1, style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 4),
            dlLine(u.$2.isEmpty ? u.$4 : '${u.$2} · ${u.$4}'),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('غير متوفر حالياً', style: TextStyle(fontSize: 12.5, height: 1.65, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return DlColumn([
      DlIntro('تنزيلات تفاسير القرآن الكريم', [
        dlBadges([
          dlBadge('${qTafsirBooks.length} تفسيرًا متاحًا'),
          dlBadge('${qTafsirUnavailable.length} غير متوفر حالياً'),
        ]),
        dlPara('تُحمَّل عند الطلب سورة سورة أثناء القراءة، أو نزّل الكتاب كله من هنا. التفاصيل في القائمة الجانبية ← التراخيص والمصادر.'),
        DlInput('ابحث عن تفسير أو مؤلف...', (v) => setState(() => q = v.trim())),
        Text(msg, style: TextStyle(fontSize: 12, height: 1.65, color: AsfarPalette.muted)),
      ], titleWeight: 700),
      for (final g in qTafsirGroups.entries)
        Builder(builder: (context) {
          final books = qTafsirBooks.where((b) => b.$5 == g.key && (q.isEmpty || '${b.$2} ${b.$3}'.contains(q))).toList();
          final unav = qTafsirUnavailable.where((u) => u.$3 == g.key && (q.isEmpty || '${u.$1} ${u.$2}'.contains(q))).toList();
          if (books.isEmpty && unav.isEmpty) return const SizedBox.shrink();
          final isOpen = open.contains(g.key) || q.isNotEmpty;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DlGroupHead(
              title: g.value,
              count: '${books.length + unav.length} تفسير',
              open: isOpen,
              chevron: false,
              onToggle: () => setState(() => open.contains(g.key) ? open.remove(g.key) : open.add(g.key)),
            ),
            if (isOpen)
              DlGroupBody([
                for (final b in books) _card(b),
                for (final u in unav) _ucard(u),
              ]),
          ]);
        }),
    ]);
  }
}
