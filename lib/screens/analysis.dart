import '../data/downloader.dart';
import 'package:flutter/material.dart';
import '../core/notify.dart';
import '../core/theme.dart';
import '../data/analysis_catalog.g.dart';
import '../data/analysis_store.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'dl_ui.dart';
import 'interlinear.dart';

String _mb(int bytes) => (bytes / 1e6).toStringAsFixed(2);
String _count(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

const _tbeshReason =
    'غير متوفر حاليًا: رأس الملف يشترط إذن Online Bible لإعادة استخدام تعريفات Meaning؛ لم نحصل على الإذن، ولا نخلط الرخصة العامة بهذا القيد.';

const _tanzilNotice = 'Tanzil Quran Text \n'
    '  Copyright (C) 2007-2021 Tanzil Project\n'
    '  License: Creative Commons Attribution 3.0 \n\n'
    '  This copy of the Quran text is carefully produced, highly \n'
    '  verified and continuously monitored by a group of specialists \n'
    '  in Tanzil Project.\n\n'
    '  TERMS OF USE:\n \n'
    '  - Permission is granted to copy and distribute verbatim copies \n'
    '    of this text, but CHANGING IT IS NOT ALLOWED.\n\n'
    '  - This Quran text can be used in any website or application, \n'
    '    provided that its source (Tanzil Project) is clearly indicated, \n'
    '    and a link is made to tanzil.net to enable users to keep\n'
    '    track of changes.\n\n'
    '  - This copyright notice shall be included in all verbatim copies \n'
    '    of the text, and shall be reproduced appropriately in all files \n'
    '    derived from or containing substantial portion of this text.\n\n'
    '  Please check updates at: http://tanzil.net/updates/';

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
  final failMsg = <String, String>{};
  final cancelReq = <String>{};
  bool originalHave = false;
  double? originalProg;
  bool originalFail = false;
  String originalFailMsg = '';
  String q = '';

  // Held packs (TBESH) stay listed, shown disabled with their reason like the web.
  List<AnalysisPack> get _packs => analysisPacks;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    for (final p in _packs) {
      if (p.bytes == 0) continue;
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
    var cancelled = false;
    try {
      await AnalysisStore.download(p.files, isCancelled: () => cancelReq.contains(p.id), onProgress: (f) {
        if (mounted) setState(() => prog[p.id] = f);
        final pct = (f * 100).round();
        if (pct != last && pct % 5 == 0) { last = pct; Notify.downloadProgress(nid, p.title, f); }
      });
      Notify.downloadDone(nid, p.title);
    } catch (e) {
      cancelled = cancelReq.contains(p.id);
      if (cancelled) {
        // Web parity: cancel removes the partially downloaded pack.
        await AnalysisStore.delete(p.files);
      } else {
        Notify.downloadFailed(nid, p.title);
        if (mounted) setState(() { fail.add(p.id); failMsg[p.id] = dlErrorText(e); });
      }
    }
    if (mounted) setState(() { prog.remove(p.id); cancelReq.remove(p.id); });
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
    } catch (e) {
      Notify.downloadFailed(nid, title);
      if (mounted) setState(() { originalFail = true; originalFailMsg = dlErrorText(e); });
    }
    if (mounted) setState(() => originalProg = null);
    _refresh();
  }

  Future<void> _delete(AnalysisPack p) async {
    // Web parity: pack delete has no confirmation dialog.
    await AnalysisStore.delete(p.files);
    _refresh();
  }

  Future<void> _deleteOriginal() async {
    // Web parity: the original pack delete asks once ("حذف حزمة اللغة الأصلية من هذا الجهاز؟").
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: AsfarPalette.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('حذف حزمة اللغة الأصلية من هذا الجهاز؟', style: TextStyle(fontSize: 15, height: 1.7, color: AsfarPalette.text)),
            const SizedBox(height: 16),
            Row(children: [
              DlBtn('حذف', accent: true, onTap: () => Navigator.pop(c, true)),
              const SizedBox(width: 8),
              DlBtn('إلغاء', onTap: () => Navigator.pop(c, false)),
            ]),
          ]),
        ),
      ),
    );
    if (r != true) return;
    await AnalysisStore.delete(originalPackFiles());
    _refresh();
  }

  void _openInterlinear() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(child: InterlinearScreen(key: UniqueKey(), code: 'Gen', chapter: 1, verse: null, onBack: () => Navigator.of(context).pop())),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final op = originalBytesLabel();
    final visible = _packs.where((p) {
      if (q.isEmpty) return true;
      final s = '${p.title} ${p.credit}'.toLowerCase();
      return s.contains(q);
    }).toList();
    final children = <Widget>[
      DlIntro('تنزيلات التحليل اللغوي', [
        Align(alignment: AlignmentDirectional.centerStart, child: dlBadge('تم تنزيلها: ${arabicDigits(have.length + (originalHave ? 1 : 0))} / ${arabicDigits(_packs.length + 1)}', accent: true)),
        dlPara('الحزم اختيارية، تُنزّل من المصدر أو المرآة المثبتة وتُحفظ على هذا الجهاز فقط. لا بيانات لغوية مضمّنة ولا ضغط إضافي. الفحص لا ينزّل حزمًا تلقائيًا. النسخة الاحتياطية الشاملة تشمل الحزم المحفوظة. ويمكن إعادة تنزيلها هنا. حذف بيانات المتصفح يحذفها.', size: 12.5, lh: 20.6),
        dlPara('تغييرات البيانات المحلية: استخراج الحقول وتحويل الصيغة وإزالة تنسيق HTML الآمن. BDB من OpenScriptures غير مكتمل؛ النسخة البديلة غير المختصرة منفصلة. صفوف TAHOT وTAGNT تتضمن قراءات بديلة وليست عدد كلمات طبعة واحدة. LSJ مختارات الكتاب المقدس وليست كل المعجم الكلاسيكي.', size: 12.5, lh: 20.6),
        DlInput('ابحث في الحزم…', (v) => setState(() => q = v.trim().toLowerCase())),
      ], gap: 12, titleWeight: 700),
      for (final p in visible) _packCard(p),
      _originalCard(op),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: i == 1 ? 16 : 12), children[i]],
      ]),
    );
  }

  Widget _packCard(AnalysisPack p) {
    final held = p.bytes == 0;
    final ready = have.contains(p.id);
    final f = prog[p.id];
    final busy = f != null;
    final content = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(p.title, style: TextStyle(fontSize: 16, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      const SizedBox(height: 6),
      Text('${_count(p.count)} سجل · ${_mb(p.bytes)} MB تنزيل أصلي', style: TextStyle(fontSize: 12.5, height: 1.65, color: AsfarPalette.muted)),
      if (p.id == 'quran') ...[
        const SizedBox(height: 6),
        Text(_tanzilNotice, style: TextStyle(fontSize: 10, height: 1.7, color: AsfarPalette.text)),
      ],
      if (held) ...[
        const SizedBox(height: 6),
        Text(_tbeshReason, style: TextStyle(fontSize: 12.5, height: 1.65, color: AsfarPalette.muted)),
      ],
      if (fail.contains(p.id)) ...[
        const SizedBox(height: 6),
        Text('تعذر التنزيل: ${failMsg[p.id] ?? 'تحقق من الاتصال وأعد المحاولة.'}', style: const TextStyle(fontSize: 12.5, color: Color(0xFFEF4444))),
      ],
      if (busy) ...[
        const SizedBox(height: 6),
        Text(f == 0 ? 'جارٍ التنزيل…' : 'جارٍ التنزيل ${(f * 100).floor()}% · ${(f * p.bytes / 1e6).toStringAsFixed(2)} MB',
            style: TextStyle(fontSize: 14, height: 1.65, color: AsfarPalette.text)),
        dlProgress(f),
      ],
    ]);
    final btn = held
        ? const DlBtn('غير متوفر حاليًا', fontSize: 12.5)
        : busy
            ? DlBtn('إلغاء التنزيل', accent: true, fontSize: 12.5, onTap: () => setState(() => cancelReq.add(p.id)))
            : ready
                ? DlBtn('حذف', fontSize: 12.5, onTap: () => _delete(p))
                : DlBtn('تنزيل', accent: true, icon: true, fontSize: 12.5, onTap: () => _get(p));
    return Opacity(
      opacity: held ? .55 : 1,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: dlCardDeco(),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: content),
          const SizedBox(width: 12),
          btn,
        ]),
      ),
    );
  }

  Widget _originalCard(String op) {
    final busy = originalProg != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: dlCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('حزمة اللغة الأصلية (عبري ويوناني)', style: TextStyle(fontSize: 16, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 4),
        Text(
          'بين السطور الرقمي لكل كلمة في العهدين، مع رقم سترونج والتحليل الصرفي والمعجم وعدد الورود. المصدر STEPBible.org (Tyndale House)، ترخيص CC BY 4.0. تُنزَّل من GitHub بتثبيت إصدار معيّن وتُفحص ببصمة SHA-256.',
          style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted),
        ),
        const SizedBox(height: 8),
        Text(
          originalHave ? 'منزّلة. تعمل بلا إنترنت.' : 'غير منزّلة. الحجم الإجمالي للتنزيل نحو $op ميجابايت.',
          style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted),
        ),
        if (originalFail) ...[
          const SizedBox(height: 6),
          Text('تعذر التنزيل: ${originalFailMsg.isEmpty ? 'تحقق من الاتصال وأعد المحاولة.' : originalFailMsg}', style: const TextStyle(fontSize: 12.5, color: Color(0xFFEF4444))),
        ],
        if (busy) ...[
          const SizedBox(height: 6),
          Text('جارٍ التنزيل والفحص: ${(originalProg! * 100).round()}٪', style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
          dlProgress(originalProg),
        ] else ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (!originalHave)
              DlBtn('تنزيل (~$op ميجا)', accent: true, icon: true, height: 42, onTap: _getOriginal)
            else ...[
              DlBtn('فتح بين السطور', height: 42, onTap: _openInterlinear),
              DlBtn('حذف الحزمة', height: 42, onTap: _deleteOriginal),
            ],
          ]),
        ],
      ]),
    );
  }

  String originalBytesLabel() => (originalPackBytes() / 1048576).toStringAsFixed(0);
}
