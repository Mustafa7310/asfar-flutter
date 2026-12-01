import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/guide_data.dart';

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
        return Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(b.t, style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, fontWeight: FontWeight.w700, color: AsfarPalette.text)));
      case 'h2':
        return Padding(padding: const EdgeInsets.only(top: 16, bottom: 6), child: Text(b.t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)));
      case 'h3':
      case 'h4':
        return Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(b.t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)));
      case 'li':
        return Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.only(top: 7), child: Icon(Icons.circle, size: 5, color: AsfarPalette.accent)),
            const SizedBox(width: 8),
            Expanded(child: Text(b.t, style: const TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.text))),
          ]),
        );
      default:
        return Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(b.t, style: const TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.text)));
    }
  }

  Widget _home() {
    final intro = guideHome.sublist(2); // hero (h1+p) rendered separately
    return ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 28), children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('أسفار · دليل المستخدم', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
          const SizedBox(height: 8),
          Text(guideHome[0].t, style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 22, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 6),
          Text(guideHome[1].t, style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final b in intro) _block(b)]),
      ),
      const SizedBox(height: 20),
      const Text('أدلة الأقسام', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
      const SizedBox(height: 4),
      const Text('لكل قسم دليله', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
      const SizedBox(height: 4),
      const Text('اختر قسمًا لشرح مستقل يجمع خطواته وأدواته وتفاصيله الصغيرة.', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
      const SizedBox(height: 12),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.9,
        children: [
          for (final t in guideTiles)
            GestureDetector(
              onTap: () => setState(() => open = t.key),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.icon, style: const TextStyle(fontSize: 16, color: AsfarPalette.accent)),
                  const Spacer(),
                  Text(t.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  Text(t.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final key = open;
    if (key == null) return _home();
    final blocks = guidePanels[key] ?? const <GuideBlock>[];
    return ListView(padding: const EdgeInsets.fromLTRB(18, 12, 18, 28), children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: GestureDetector(
          onTap: () => setState(() => open = null),
          child: Container(
            height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
            child: const Text('رجوع', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
          ),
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
class SourcesScreen extends StatelessWidget {
  const SourcesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 28), children: [
      for (final r in sourceRows)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r[0], style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 6),
            if (r.length >= 4) ...[
              Text('المصدر: ${r[1]}', style: const TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.text)),
              Text('الترخيص: ${r[2]}', style: const TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.text)),
              Text(r[3], style: const TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
            ] else
              Text(r[1], style: const TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
          ]),
        ),
    ]);
  }
}
