import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/theme.dart';
import '../data/refs.dart';
import 'home.dart' show svgIcon;

/// Shared pieces for the parallels, concepts and timeline pages. Colours come from AsfarPalette only;
/// accent is read through [pcAccent] so a theme-aware accent is a one-line change.
Color get pcAccent => AsfarPalette.accent;

const pcCorpusColor = {'bible': Color(0xFF6FD39A), 'quran': Color(0xFFFFB45C), 'sefaria': Color(0xFF8FA9FF), 'external': Color(0xFFD39CF5), 'hadith': Color(0xFFFFB45C)};
const pcMarkColors = [Color(0x6BFFC400), Color(0x6140C478), Color(0x5C508CFF), Color(0x57F05A78)];

BoxDecoration pcCardDeco() => BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border));

class PcTitle extends StatelessWidget {
  final String title;
  final String? back;
  final VoidCallback? onBack;
  final List<Widget> actions;
  const PcTitle(this.title, {super.key, this.back, this.onBack, this.actions = const []});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (back != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GestureDetector(
              onTap: onBack,
              child: Container(
                height: 36, padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(back!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                  const SizedBox(width: 8),
                  svgIcon('back', AsfarPalette.text, 16),
                ]),
              ),
            ),
          ),
        Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.5)),
        if (actions.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Wrap(spacing: 8, runSpacing: 8, children: actions)),
      ]);
}

class PcBtn extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool accent;
  final double h;
  const PcBtn(this.text, this.onTap, {super.key, this.accent = false, this.h = 36});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: h, padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: accent ? pcAccent : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Center(widthFactor: 1, child: Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: accent ? Colors.white : (onTap == null ? AsfarPalette.muted : AsfarPalette.text)))),
        ),
      );
}

class PcField extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const PcField(this.text, this.onTap, {super.key});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            const Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
          ]),
        ),
      );
}

InputDecoration pcInput(String hint) => InputDecoration(
      hintText: hint, hintStyle: const TextStyle(color: AsfarPalette.muted, fontSize: 13),
      filled: true, fillColor: AsfarPalette.inset, isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pcAccent)),
    );

Future<T?> pcSheet<T>(BuildContext context, List<(String, T)> items) => showModalBottomSheet<T>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
          child: ListView(shrinkWrap: true, children: [
            for (final i in items) ListTile(title: Text(i.$1, style: const TextStyle(color: AsfarPalette.text, fontSize: 14)), onTap: () => Navigator.pop(c, i.$2)),
          ]),
        ),
      ),
    );

Future<bool> pcConfirm(BuildContext context, String msg, {String ok = 'تأكيد'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (d) => Dialog(
      backgroundColor: AsfarPalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AsfarPalette.border)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(msg, style: const TextStyle(fontSize: 15, height: 1.8, color: AsfarPalette.text)),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [PcBtn('إلغاء', () => Navigator.pop(d, false)), const SizedBox(width: 8), PcBtn(ok, () => Navigator.pop(d, true), accent: true)]),
        ]),
      ),
    ),
  );
  return r ?? false;
}

void pcToast(BuildContext context, String msg) {
  final o = Overlay.maybeOf(context);
  if (o == null) return;
  late OverlayEntry e;
  e = OverlayEntry(
    builder: (_) => Positioned(
      bottom: 90, left: 24, right: 24,
      child: IgnorePointer(
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border)),
            child: Text(msg, style: const TextStyle(fontSize: 13, color: AsfarPalette.text, decoration: TextDecoration.none, fontWeight: FontWeight.w600)),
          ),
        ),
      ),
    ),
  );
  o.insert(e);
  Future.delayed(const Duration(milliseconds: 1800), () => e.remove());
}

Future<void> pcOpenUrl(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

/// One source column: corpus chip, reference (tap to open), note, the loaded text and its source.
class RefColumn extends StatefulWidget {
  final Ref item;
  final List<String> marks;
  final void Function(Ref) onOpen;
  final bool showNote;
  const RefColumn({super.key, required this.item, required this.onOpen, this.marks = const [], this.showNote = true});
  @override
  State<RefColumn> createState() => _RefColumnState();
}

class _RefColumnState extends State<RefColumn> {
  RefText? text;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.item.c == 'external') {
      setState(() => loading = false);
      return;
    }
    setState(() { loading = true; error = null; });
    try {
      final t = await loadRefText(widget.item);
      if (!mounted) return;
      setState(() { text = t; loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { error = e.toString(); loading = false; });
    }
  }

  List<InlineSpan> _spans(String s, TextStyle st) {
    final rx = [for (final m in widget.marks) markRegex(m)];
    if (rx.isEmpty) return [TextSpan(text: s, style: st)];
    final hits = <(int, int, int)>[];
    for (var k = 0; k < rx.length; k++) {
      for (final m in rx[k].allMatches(s)) {
        if (m.end > m.start) hits.add((m.start, m.end, k));
      }
    }
    hits.sort((a, b) => a.$1.compareTo(b.$1));
    final out = <InlineSpan>[];
    var pos = 0;
    for (final h in hits) {
      if (h.$1 < pos) continue;
      if (h.$1 > pos) out.add(TextSpan(text: s.substring(pos, h.$1), style: st));
      out.add(TextSpan(text: s.substring(h.$1, h.$2), style: st.copyWith(backgroundColor: pcMarkColors[h.$3 % 4])));
      pos = h.$2;
    }
    if (pos < s.length) out.add(TextSpan(text: s.substring(pos), style: st));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final corpusColor = pcCorpusColor[it.c] ?? AsfarPalette.muted;
    final canOpen = it.c != 'external' || it.url.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: pcCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.only(bottom: 8),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text(corpusNames[it.c] ?? '', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: corpusColor)),
            ),
            const SizedBox(height: 4),
            GestureDetector(
              onTap: canOpen ? () => widget.onOpen(it) : null,
              child: Text('${refLabel(it)}${canOpen ? ' ↗' : ''}', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            ),
          ]),
        ),
        if (widget.showNote && it.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(it.note, style: const TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.6))),
        const SizedBox(height: 8),
        if (it.c == 'external') Text(it.summary, style: const TextStyle(fontSize: 14.5, height: 1.9, color: AsfarPalette.text)),
        if (loading && it.c != 'external') const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('جاري تحميل النص…', style: TextStyle(fontSize: 13, color: AsfarPalette.muted))),
        if (error != null)
          Row(children: [
            Expanded(child: Text(error!, style: const TextStyle(fontSize: 13, color: AsfarPalette.muted, height: 1.7))),
            const SizedBox(width: 8),
            PcBtn('أعد المحاولة', _load),
          ]),
        if (text != null)
          for (final l in text!.lines) _line(l, it),
        if (text != null && text!.source.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(text!.source, style: const TextStyle(fontSize: 11, color: AsfarPalette.muted))),
      ]),
    );
  }

  Widget _line(RefLine l, Ref it) {
    final isEn = l.lang == 'en', isHe = l.lang == 'he';
    final st = TextStyle(
      fontSize: isEn ? 13.8 : (it.c == 'quran' ? 18 : 15.5),
      height: isEn ? 1.7 : 2,
      color: isEn ? AsfarPalette.muted : AsfarPalette.text,
      fontFamily: it.c == 'quran' ? 'AsfarQuranUnicode' : (isHe ? 'AsfarHebrew' : null),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Directionality(
        textDirection: isEn ? TextDirection.ltr : TextDirection.rtl,
        child: Text.rich(
          TextSpan(children: [
            if (it.c != 'sefaria') TextSpan(text: '${arNum(l.n)} ', style: TextStyle(fontSize: 11, color: pcAccent, fontWeight: FontWeight.w700)),
            ..._spans(l.text, st),
          ]),
          textAlign: isEn ? TextAlign.left : TextAlign.start,
        ),
      ),
    );
  }
}
