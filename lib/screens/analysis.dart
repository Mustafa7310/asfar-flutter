import 'package:flutter/material.dart';
import '../core/notify.dart';
import '../core/theme.dart';
import '../data/analysis_catalog.g.dart';
import '../data/analysis_store.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;

String _mb(int bytes) => (bytes / 1048576).toStringAsFixed(2);
String _count(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// Content of the Downloads tab "التحليل اللغوي". Put it in the tab body list:
///   if (tab == 7) const AnalysisTab()
class AnalysisTab extends StatefulWidget {
  const AnalysisTab({super.key});
  @override
  State<AnalysisTab> createState() => _AnalysisTabState();
}

class _AnalysisTabState extends State<AnalysisTab> {
  final have = <String>{};
  final prog = <String, double>{};
  final fail = <String>{};
  bool originalHave = false;
  double? originalProg;
  bool originalFail = false;

  // Held packs have no verified source yet; the web page does not list them.
  List<AnalysisPack> get _packs => analysisPacks.where((p) => p.bytes > 0).toList();

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    for (final p in _packs) {
      final h = await AnalysisStore.hasFiles(p.files);
      if (!mounted) return;
      setState(() { if (h) { have.add(p.id); } else { have.remove(p.id); } });
    }
    final o = await AnalysisStore.hasFiles(originalPackFiles());
    if (mounted) setState(() => originalHave = o);
  }

  Future<void> _get(AnalysisPack p) async {
    final nid = 300 + _packs.indexOf(p);
    setState(() { prog[p.id] = 0; fail.remove(p.id); });
    await Notify.init();
    var last = -1;
    try {
      await AnalysisStore.download(p.files, onProgress: (f) {
        if (mounted) setState(() => prog[p.id] = f);
        final pct = (f * 100).round();
        if (pct != last && pct % 5 == 0) { last = pct; Notify.downloadProgress(nid, p.title, f); }
      });
      Notify.downloadDone(nid, p.title);
    } catch (_) {
      Notify.downloadFailed(nid, p.title);
      if (mounted) setState(() => fail.add(p.id));
    }
    if (mounted) setState(() => prog.remove(p.id));
    _refresh();
  }

  Future<void> _getOriginal() async {
    const nid = 399;
    const title = 'حزمة اللغة الأصلية (عبري ويوناني)';
    setState(() { originalProg = 0; originalFail = false; });
    await Notify.init();
    var last = -1;
    try {
      await AnalysisStore.download(originalPackFiles(), onProgress: (f) {
        if (mounted) setState(() => originalProg = f);
        final pct = (f * 100).round();
        if (pct != last && pct % 5 == 0) { last = pct; Notify.downloadProgress(nid, title, f); }
      });
      Notify.downloadDone(nid, title);
    } catch (_) {
      Notify.downloadFailed(nid, title);
      if (mounted) setState(() => originalFail = true);
    }
    if (mounted) setState(() => originalProg = null);
    _refresh();
  }

  Future<bool> _confirm(String msg) async {
    final acc = Theme.of(context).colorScheme.primary;
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: AsfarPalette.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: AsfarPalette.border)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(msg, style: const TextStyle(fontSize: 15, height: 1.7, color: AsfarPalette.text)),
            const SizedBox(height: 16),
            Row(children: [
              _Pill('حذف', acc, Colors.white, () => Navigator.pop(c, true)),
              const SizedBox(width: 8),
              _Pill('إلغاء', AsfarPalette.inset, AsfarPalette.text, () => Navigator.pop(c, false)),
            ]),
          ]),
        ),
      ),
    );
    return r == true;
  }

  Future<void> _delete(AnalysisPack p) async {
    if (!await _confirm('حذف «${p.title}» من هذا الجهاز؟')) return;
    await AnalysisStore.delete(p.files);
    _refresh();
  }

  Future<void> _deleteOriginal() async {
    if (!await _confirm('حذف حزمة اللغة الأصلية من هذا الجهاز؟')) return;
    await AnalysisStore.delete(originalPackFiles());
    _refresh();
  }

  void _license(AnalysisPack p) {
    showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: AsfarPalette.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: AsfarPalette.border)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.title, style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 17, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 10),
            Text('الترخيص: ${p.license}', style: const TextStyle(fontSize: 14, color: AsfarPalette.text)),
            const SizedBox(height: 6),
            Text(p.credit, style: const TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 16),
            _Pill('إغلاق', AsfarPalette.inset, AsfarPalette.text, () => Navigator.pop(c)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final acc = Theme.of(context).colorScheme.primary;
    final op = originalBytesLabel();
    return Column(children: [
      // Combined original-language pack
      _Card(children: [
        const Text('حزمة اللغة الأصلية (عبري ويوناني)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        const Text(
          'بين السطور الرقمي لكل كلمة في العهدين، مع رقم سترونج والتحليل الصرفي والمعجم وعدد الورود. المصدر STEPBible.org (Tyndale House)، ترخيص CC BY 4.0. تُنزَّل من GitHub بتثبيت إصدار معيّن وتُفحص ببصمة SHA-256.',
          style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted),
        ),
        const SizedBox(height: 12),
        _Actions(
          acc: acc,
          progress: originalProg,
          failed: originalFail,
          have: originalHave,
          label: 'تنزيل (~$op ميجا)',
          onGet: _getOriginal,
          onDelete: _deleteOriginal,
        ),
      ]),
      for (final p in _packs)
        _Card(children: [
          Text(p.title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 6),
          Text('${_count(p.count)} سجل · ${_mb(p.bytes)} MB تنزيل أصلي', style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
          const SizedBox(height: 12),
          _Actions(
            acc: acc,
            progress: prog[p.id],
            failed: fail.contains(p.id),
            have: have.contains(p.id),
            label: 'تنزيل',
            onGet: () => _get(p),
            onDelete: () => _delete(p),
            extra: _Pill('نص الترخيص', AsfarPalette.inset, AsfarPalette.text, () => _license(p)),
          ),
        ]),
    ]);
  }

  String originalBytesLabel() => (originalPackBytes() / 1048576).toStringAsFixed(0);
}

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );
}

class _Pill extends StatelessWidget {
  final String t;
  final Color bg, fg;
  final VoidCallback onTap;
  const _Pill(this.t, this.bg, this.fg, this.onTap);
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 33,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
        ),
      );
}

class _Actions extends StatelessWidget {
  final Color acc;
  final double? progress;
  final bool failed, have;
  final String label;
  final VoidCallback onGet, onDelete;
  final Widget? extra;
  const _Actions({required this.acc, required this.progress, required this.failed, required this.have, required this.label, required this.onGet, required this.onDelete, this.extra});

  @override
  Widget build(BuildContext context) {
    final p = progress;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (failed)
        const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('تعذر التنزيل. تحقق من الاتصال وأعد المحاولة.', style: TextStyle(fontSize: 12.5, color: Color(0xFFEF4444)))),
      if (p != null)
        Row(children: [
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: p, minHeight: 8, color: acc, backgroundColor: AsfarPalette.inset))),
          const SizedBox(width: 10),
          Text('${arabicDigits((p * 100).round())}٪', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
        ])
      else
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (have) ...[
            Text('تم التنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: acc)),
            _Pill('حذف', AsfarPalette.inset, AsfarPalette.text, onDelete),
          ] else
            GestureDetector(
              onTap: onGet,
              child: Container(
                height: 33,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: acc, borderRadius: BorderRadius.circular(999)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                  const SizedBox(width: 8),
                  svgIcon('dr_downloads', Colors.white, 16),
                ]),
              ),
            ),
          if (extra != null) extra!,
        ]),
    ]);
  }
}
