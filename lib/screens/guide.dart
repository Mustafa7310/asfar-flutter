import 'package:flutter/material.dart';

import 'home.dart' show svgIcon;
import 'package:url_launcher/url_launcher.dart';
import '../core/theme.dart';
import '../data/sources_log.dart';
import '../data/guide_data.dart';
import 'guide_mentor_sheet.dart';

/// دليل الاستخدام: the 0.11.0 guide. A home (intro + section directory) and one
/// panel per section, like the page's section-guide with data-guide-panel panes.
class GuideScreen extends StatefulWidget {
   const GuideScreen({super.key});
  @override
  State<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends State<GuideScreen> {
  String? open;

  Widget _block(GuideBlock b) {
    switch (b.k) {
      case 'h1':
        return Padding(padding:  EdgeInsets.only(bottom: 6), child: Text(b.t, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, fontWeight: FontWeight.w700, color: AsfarPalette.text)));
      case 'h2':
        return Padding(padding:  EdgeInsets.only(top: 16, bottom: 6), child: Text(b.t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)));
      case 'h3':
      case 'h4':
        return Padding(padding:  EdgeInsets.only(top: 12, bottom: 4), child: Text(b.t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)));
      case 'li':
        return Padding(
          padding:  EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: EdgeInsets.only(top: 7), child: Icon(Icons.circle, size: 5, color: AsfarPalette.accentText)),
             SizedBox(width: 8),
            Expanded(child: Text(b.t, style: TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.text))),
          ]),
        );
      default:
        return Padding(padding:  EdgeInsets.only(bottom: 6), child: Text(b.t, style: TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.text)));
    }
  }

  static final _h2 = TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 25.2 / 18, color: AsfarPalette.text);
  static final _body = TextStyle(fontSize: 14, height: 27.3 / 14, color: AsfarPalette.text);
  static final _muted = TextStyle(fontSize: 14, height: 27.3 / 14, color: AsfarPalette.muted);
  static final _eyebrow = TextStyle(fontSize: 12, height: 1.6, fontWeight: FontWeight.w700, color: AsfarPalette.accentText);

  BoxDecoration _cardDeco({bool inset = false}) => BoxDecoration(
        color: inset ? AsfarPalette.inset : AsfarPalette.card,
        borderRadius: BorderRadius.circular(inset ? 14 : 18),
        border: Border.all(color: AsfarPalette.border),
      );

  /// اسم أيقونة القسم من أصول التطبيق نفسها (assets/icons).
  static String _guideIcon(String key) => switch (key) {
        'ai' => 'home_ai',
        'compare' => 'home_compare',
        'bible' => 'rd_bible',
        'quran' => 'rd_quran',
        'jewish' => 'rd_jewish',
        'church' => 'rd_church',
        'notes' => 'home_notes',
        'saved' => 'home_saved',
        'downloads' => 'dr_downloads',
        'search' => 'search',
        'database' => 'dr_database',
        'concepts' => 'home_concepts',
        'library' => 'home_library',
        'tools' => 'settings_menu',
        'sources' => 'dr_sources',
        _ => 'home_read',
      };

  Widget _tile(GuideTile t) => GestureDetector(
        onTap: () => setState(() => open = t.key),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(15),
          decoration: _cardDeco(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 44, height: 40, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
              // أيقونة القسم الخطية نفسها المستعملة في الرئيسية والقراءة، لا رمز نصي.
              child: svgIcon(_guideIcon(t.key), AsfarPalette.accentText, 24),
            ),
            const SizedBox(height: 9),
            Text(t.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 9),
            Text(t.sub, style: TextStyle(fontSize: 12, height: 21.6 / 12, color: AsfarPalette.muted)),
          ]),
        ),
      );

  Widget _home() {
    // guideHome: h1, p, then [h2 + paragraphs] groups: what is Asfar / reading to research (3 steps) / before you start.
    final what = guideHome[3], steps = guideHome.sublist(5, 8), before = guideHome[9];
    const stepTitles = ['١ · اقرأ وقارن', '٢ · علّم واربط', '٣ · احفظ وراجع'];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 28), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: _cardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('أسفار · دليل المستخدم', style: _eyebrow),
          const SizedBox(height: 10),
          Text(guideHome[0].t, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 24, fontWeight: FontWeight.w800, height: 37.2 / 24, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Text(guideHome[1].t, style: _muted),
        ]),
      ),
      const SizedBox(height: 20),
      Container(
        width: double.infinity, padding: const EdgeInsets.all(18), decoration: _cardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(guideHome[2].t, style: _h2),
          const SizedBox(height: 10),
          Text(what.t, style: _body),
        ]),
      ),
      const SizedBox(height: 20),
      Container(
        width: double.infinity, padding: const EdgeInsets.all(18), decoration: _cardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(guideHome[4].t, style: _h2),
          const SizedBox(height: 12),
          for (var i = 0; i < steps.length; i++)
            Container(
              width: double.infinity,
              margin: EdgeInsets.only(bottom: i == steps.length - 1 ? 0 : 10),
              padding: const EdgeInsets.all(14),
              decoration: _cardDeco(inset: true),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(stepTitles[i], style: TextStyle(fontSize: 13, height: 20.8 / 13, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                const SizedBox(height: 9),
                Text(steps[i].t, style: _body),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 20),
      Container(
        width: double.infinity, padding: const EdgeInsets.all(18), decoration: _cardDeco(inset: true),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(guideHome[8].t, style: _h2),
          const SizedBox(height: 10),
          Text(before.t, style: _body),
        ]),
      ),
      const SizedBox(height: 20),
      Container(
        width: double.infinity, padding: const EdgeInsets.all(16), decoration: _cardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('مُرشد الدليل', style: _h2),
          const SizedBox(height: 8),
          Text('اسأل عن أي شاشة أو زر في التطبيق، فيشرح الخطوات من دليل التطبيق نفسه، ويقول «لا أعرف» لما ليس في الدليل.',
              style: _body),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => showGuideMentor(context),
            child: Container(
              height: 40, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(12)),
              child: Text('اسأل المُرشد', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.onAccent)),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 20),
      Text('أدلة الأقسام', style: _eyebrow),
      const SizedBox(height: 4),
      Text('لكل قسم دليله', style: _h2),
      const SizedBox(height: 4),
      Text('اختر قسمًا لشرح مستقل يجمع خطواته وأدواته وتفاصيله الصغيرة.', style: _muted),
      const SizedBox(height: 12),
      for (var i = 0; i < guideTiles.length; i += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: _tile(guideTiles[i])),
              const SizedBox(width: 12),
              Expanded(child: i + 1 < guideTiles.length ? _tile(guideTiles[i + 1]) : const SizedBox()),
            ]),
          ),
        ),
      const SizedBox(height: 8),
      Container(
        width: double.infinity, padding: const EdgeInsets.all(16), decoration: _cardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('اختصارات الاقتباس والمحْفوظات', style: _h2),
          const SizedBox(height: 8),
          for (final t in guideUpdate28) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(t, style: _body)),
        ]),
      ),
      const SizedBox(height: 20),
      Text(guideCredit, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.8, color: AsfarPalette.muted)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final key = open;
    if (key == null) return _home();
    if (key == 'sources') {
      return ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 28), children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: GestureDetector(
            onTap: () => setState(() => open = null),
            child: IntrinsicWidth(child: Container(
              height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('رجوع', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
            )),
          ),
        ),
        const SizedBox(height: 10),
        Text('التراخيص والمصادر', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 10),
        ...sourceCards(),
      ]);
    }
    final blocks = guidePanels[key] ?? const <GuideBlock>[];
    return ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 28), children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: GestureDetector(
          onTap: () => setState(() => open = null),
          child: IntrinsicWidth(child: Container(
            height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
            child: Text('رجوع', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
          )),
        ),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final b in blocks) _block(b)]),
      ),
    ]);
  }
}

/// التراخيص والمصادر: the page's SRC cards.
/// Cards of the page's SRC list; shown inside the guide section «التراخيص والمصادر».
List<Widget> sourceCards() => [
      for (final r in sourceRows)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r[0], style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 6),
            if (r.length >= 4) ...[
              Text('المصدر: ${r[1]}', style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.text)),
              Text('الترخيص: ${r[2]}', style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.text)),
              Text(r[3], style: TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
            ] else
              Text(r[1], style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
          ]),
        ),
    ];

/// صفحة «المصادر والمراجع»: أولًا ما ورد في إجابات المساعد والإضافات (يُجمع تلقائيًا
/// من نص الإجابة)، ثم بطاقات التراخيص والمصادر الثابتة.
class SourcesScreen extends StatefulWidget {
  const SourcesScreen({super.key});
  @override
  State<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends State<SourcesScreen> {
  List<SourceRef> refs = const [];
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await SourcesLog.load();
    if (!mounted) return;
    setState(() {
      refs = r;
      loaded = true;
    });
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('مسح المراجع المجموعة؟', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        content: Text('تُمسح القائمة وحدها، ولا تُحذف المحادثات ولا بطاقات التراخيص.',
            style: TextStyle(fontSize: 12.5, height: 1.8, color: AsfarPalette.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('مسح')),
        ],
      ),
    );
    if (ok != true) return;
    await SourcesLog.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 28), children: [
        Row(children: [
          Expanded(
            child: Text('مراجع من إجابات المساعد',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
          ),
          if (refs.isNotEmpty)
            TextButton(onPressed: _clear, child: Text('مسح', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        ]),
        const SizedBox(height: 6),
        Text(
          refs.isEmpty
              ? 'كل مرجع أو رابط يظهر في إجابة المساعد أو إحدى الإضافات يُجمع هنا تلقائيًا، فتقرأه في مكان واحد بدل أن تبحث عنه في المحادثات.'
              : 'ما ورد في الإجابات من مراجع وروابط، بلا تكرار. المساعد لا يتحقق من محتواها، فارجع إلى المصدر نفسه.',
          style: TextStyle(fontSize: 12, height: 1.8, color: AsfarPalette.muted),
        ),
        const SizedBox(height: 10),
        if (!loaded)
          const Padding(padding: EdgeInsets.all(12), child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
        else
          for (final r in refs) _refRow(r),
        const SizedBox(height: 22),
        Text('التراخيص والمصادر', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
        const SizedBox(height: 10),
        ...sourceCards(),
      ]);

  Widget _refRow(SourceRef r) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: AsfarPalette.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AsfarPalette.border),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.text, style: TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.text)),
                if (r.from.isNotEmpty || r.url.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    [if (r.from.isNotEmpty) r.from, if (r.url.isNotEmpty) r.url].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted),
                  ),
                ],
              ]),
            ),
            if (r.url.isNotEmpty)
              IconButton(
                onPressed: () => launchUrl(Uri.parse(r.url), mode: LaunchMode.externalApplication),
                icon: Icon(Icons.open_in_new, size: 17, color: AsfarPalette.muted),
                tooltip: 'فتح الرابط',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              ),
          ]),
        ),
      );
}
