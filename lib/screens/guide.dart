import 'package:flutter/material.dart';
import '../core/theme.dart';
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
              child: Text(t.icon, style: TextStyle(fontSize: 23, color: AsfarPalette.accentText)),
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

/// Kept for the old route; the drawer no longer lists it (the content lives in the guide).
class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key});

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 28), children: sourceCards());
}
