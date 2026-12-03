import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Shared pieces of the web's Downloads page (css block U9 "Download cards"): one card, one button,
/// one badge, one accordion header for every tab. Sizes are the ones measured in headless Chrome at 412 px.

class DlIconPainter extends CustomPainter {
  final Color color;
  final List<String> kind;
  const DlIconPainter(this.color, this.kind);
  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 24;
    final p = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2 * k..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    final path = Path();
    if (kind.first == 'dl') {
      path.moveTo(12 * k, 3 * k); path.lineTo(12 * k, 15 * k);
      path.moveTo(7 * k, 10 * k); path.lineTo(12 * k, 15 * k); path.lineTo(17 * k, 10 * k);
      path.moveTo(5 * k, 21 * k); path.lineTo(19 * k, 21 * k);
    } else {
      p.strokeWidth = 2.5 * k;
      path.moveTo(6 * k, 9 * k); path.lineTo(12 * k, 15 * k); path.lineTo(18 * k, 9 * k);
    }
    c.drawPath(path, p);
  }
  @override
  bool shouldRepaint(covariant DlIconPainter o) => o.color != color;
}

Widget dlIcon(Color c, {double size = 16, String kind = 'dl'}) => SizedBox(width: size, height: size, child: CustomPaint(painter: DlIconPainter(c, [kind])));

/// `neu-btn-accent` / `neu-btn-sm` inside a download card: min 104x38, padding 6/16, pill, 13.5 w700, icon 16 gap 6.
class DlBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool accent, icon;
  final double fontSize;
  final double height;
  const DlBtn(this.label, {super.key, this.onTap, this.accent = false, this.icon = false, this.fontSize = 13.5, this.height = 38});
  @override
  Widget build(BuildContext context) {
    final fg = accent ? AsfarPalette.onAccent : AsfarPalette.text;
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: Container(
          constraints: BoxConstraints(minWidth: 104, minHeight: height),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          decoration: BoxDecoration(color: accent ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon) ...[dlIcon(fg), const SizedBox(width: 6)],
            Flexible(child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: fontSize, height: 1.65, fontWeight: FontWeight.w700, color: fg))),
          ]),
        ),
      ),
    );
  }
}

/// `neu-badge` / `asfar-kind-tag` inside a card: 11 w700, padding 1/8, pill.
class DlTag extends StatelessWidget {
  final String text;
  const DlTag(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(fontSize: 11, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
      );
}

BoxDecoration dlCardDeco() => BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border));

/// Intro badge row item: `neu-badge` (1/8, 11.5, lh 20) or `neu-badge-accent` (3/10, radius 50, accent 12%).
Widget dlBadge(String t, {bool accent = false}) => Container(
      padding: accent ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3) : const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(color: accent ? AsfarPalette.accent.withValues(alpha: .12) : AsfarPalette.inset, borderRadius: BorderRadius.circular(accent ? 50 : 999)),
      child: Text(t, style: TextStyle(fontSize: 11.52, height: 20 / 11.52, fontWeight: FontWeight.w700, color: accent ? AsfarPalette.accentText : AsfarPalette.muted)),
    );

/// `neu-card p-4 sm:p-5 space-y-2`: padding 16 (+1 border), children 8 apart.
class DlIntro extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final double gap;
  final double titleWeight;
  final double topGap;
  final double? firstGap;
  const DlIntro(this.title, this.children, {super.key, this.gap = 8, this.titleWeight = 800, this.topGap = 0, this.firstGap});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: dlCardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (topGap > 0) SizedBox(height: topGap),
          Text(title, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, height: 1.4, fontWeight: FontWeight.values[(titleWeight ~/ 100) - 1], color: AsfarPalette.text)),
          for (var i = 0; i < children.length; i++) ...[SizedBox(height: i == 0 ? (firstGap ?? gap) : gap), children[i]],
        ]),
      );
}

Widget dlBadges(List<Widget> b) => Wrap(spacing: 8, runSpacing: 8, children: b);

Widget dlPara(String t, {double size = 12, double lh = 20, EdgeInsets? pad}) =>
    Text(t, style: TextStyle(fontSize: size, height: lh / size, color: AsfarPalette.muted));

/// `neu-input w-full text-sm`: 40 high, padding 8/15, radius 14.
class DlInput extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;
  const DlInput(this.hint, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 40,
        child: TextField(
          onChanged: onChanged,
          style: TextStyle(fontSize: 14, color: AsfarPalette.text),
          decoration: InputDecoration(
            hintText: hint, hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 14),
            filled: true, fillColor: AsfarPalette.inset, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          ),
        ),
      );
}

/// A download card (`article.neu-card`): details column (gap 3) then the action row (gap 8, at the end), 12 apart.
class DlCard extends StatelessWidget {
  final List<InlineSpan> title;
  final List<Widget> lines;
  final List<Widget> actions;
  final double opacity;
  final Widget? extra;
  final EdgeInsets pad;
  final double lineGap;
  final AlignmentDirectional actionsAlign;
  const DlCard({super.key, required this.title, this.lines = const [], this.actions = const [], this.opacity = 1, this.extra,
      this.pad = const EdgeInsets.symmetric(horizontal: 16, vertical: 14), this.lineGap = 3, this.actionsAlign = AlignmentDirectional.centerEnd});
  @override
  Widget build(BuildContext context) {
    final w = Container(
      width: double.infinity,
      padding: pad,
      decoration: dlCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text.rich(TextSpan(children: title), style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        for (final l in lines) ...[SizedBox(height: lineGap), l],
        if (extra != null) extra!,
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 12),
          Align(alignment: actionsAlign, child: Wrap(spacing: 8, runSpacing: 8, children: actions)),
        ],
      ]),
    );
    return opacity < 1 ? Opacity(opacity: opacity, child: w) : w;
  }
}

/// A muted line in a card (`text-xs neu-muted`, 12.5 / 1.65).
Widget dlLine(String t) => Text(t, style: TextStyle(fontSize: 12.5, height: 1.65, color: AsfarPalette.muted));

InlineSpan dlTagSpan(String t) => WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsetsDirectional.only(start: 4), child: DlTag(t)));

/// Progress line of the web (`h-2` rounded bar over the inset background).
Widget dlProgress(double? v) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: ClipRRect(borderRadius: BorderRadius.circular(999), child: SizedBox(height: 8, child: LinearProgressIndicator(value: v, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset))),
    );

/// An unavailable card in a neu-card shell: faded, the badge below stretched over the width (flex-col, stretch).
class DlUnavailable extends StatelessWidget {
  final String title, reason, badge;
  const DlUnavailable(this.title, this.reason, {super.key, this.badge = 'غير متوفر حالياً'});
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: .55,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: dlCardDeco(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            if (reason.isNotEmpty) ...[const SizedBox(height: 4), dlLine(reason)],
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              margin: const EdgeInsetsDirectional.only(start: 4),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text(badge, style: TextStyle(fontSize: 12.5, height: 1.65, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
          ]),
        ),
      );
}

/// Accordion header: title (with its own bottom line), count badge, toggle; 10/2 padding and a bottom line.
class DlGroupHead extends StatelessWidget {
  final String title, count;
  final bool open;
  final VoidCallback onToggle;
  final bool chevron; // translations/commentary: chevron in a 34 circle; others: "+"/"−" in a 41x42 pill
  const DlGroupHead({super.key, required this.title, required this.count, required this.open, required this.onToggle, this.chevron = true});
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onToggle,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
          child: Row(children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 2.4, vertical: 5.6),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
                child: Text(title, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, height: 1.4, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text(count, style: TextStyle(fontSize: 11.5, height: 1.6, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
            const SizedBox(width: 10),
            if (chevron)
              Container(
                width: 34, height: 34, alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Transform.rotate(angle: open ? 3.14159265 : 0, child: dlIcon(AsfarPalette.text, kind: 'chev')),
              )
            else
              Container(
                width: 41, height: 42, alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Text(open ? '−' : '+', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
              ),
          ]),
        ),
      );
}

/// Layout of one Downloads tab: horizontal gutters 16, [gap] between direct children.
class DlColumn extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  const DlColumn(this.children, {super.key, this.gap = 16});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
        ]),
      );
}

/// Items inside an open group: 8 apart, 8 below the header.
class DlGroupBody extends StatelessWidget {
  final List<Widget> children;
  const DlGroupBody(this.children, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 8), children[i]],
        ]),
      );
}
