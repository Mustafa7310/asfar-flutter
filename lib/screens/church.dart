import 'dart:async';
import 'package:flutter/material.dart';
import '../data/downloader.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/notify.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../core/reader_marks.dart';
import '../core/reading_positions.dart';
import '../data/church_extract.dart' show ChPara;
import '../data/church_store.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;

const _kPurple = Color(0xFFA855F7);

/// Focus mode (وضع التركيز) shared by the Jewish and church readers. The app shell can listen to this to hide its
/// own header, drawer and bubbles, like body.asfar39-focus on the page.
final ValueNotifier<bool> asfarFocusMode = ValueNotifier(false);

Widget focusButton() => GestureDetector(
      onTap: () => asfarFocusMode.value = true,
      child: Tooltip(
        message: 'وضع التركيز',
        child: Container(
          width: 36, height: 36,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Icon(Icons.center_focus_strong_outlined, size: 20, color: AsfarPalette.text),
        ),
      ),
    );

/// Wraps a reader so the floating «إنهاء وضع التركيز» button shows while focus mode is on.
Widget focusScope(Widget child) => ValueListenableBuilder<bool>(
      valueListenable: asfarFocusMode,
      builder: (_, on, c) => Stack(children: [
        Positioned.fill(child: c!),
        if (on)
          PositionedDirectional(
            top: 12, end: 12,
            child: GestureDetector(
              onTap: () => asfarFocusMode.value = false,
              child: Container(
                height: 34, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border)),
                child: Text('إنهاء وضع التركيز', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              ),
            ),
          ),
      ]),
      child: child,
    );

Widget _search(String hint, ValueChanged<String> onChanged) => Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        svgIcon('search', AsfarPalette.muted, 18),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            onChanged: onChanged,
            style: TextStyle(fontSize: 14, color: AsfarPalette.text),
            cursorColor: AsfarPalette.accent,
            decoration: InputDecoration(border: InputBorder.none, isCollapsed: true, hintText: hint, hintStyle: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
          ),
        ),
      ]),
    );

Widget _chip(String t, {bool on = false, VoidCallback? tap}) => GestureDetector(
      onTap: tap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? AsfarPalette.text : null,
          borderRadius: BorderRadius.circular(999),
          border: on ? null : Border.all(color: AsfarPalette.border),
        ),
        child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? AsfarPalette.bg : AsfarPalette.muted)),
      ),
    );

Widget _tag(String t, {Color? c}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: (c ?? AsfarPalette.muted).withValues(alpha: .14), borderRadius: BorderRadius.circular(999)),
      child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c ?? AsfarPalette.muted)),
    );


Widget _dd(String t, VoidCallback tap) => GestureDetector(
      onTap: tap,
      child: Container(
        height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
          Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
        ]),
      ),
    );

Future<T?> _sheet<T>(BuildContext context, List<(String, T)> items, T? current) => showModalBottomSheet<T>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: items.length,
            itemBuilder: (_, i) => ListTile(
              title: Text(items[i].$1, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 14, color: items[i].$2 == current ? AsfarPalette.accent : AsfarPalette.text)),
              onTap: () => Navigator.pop(c, items[i].$2),
            ),
          ),
        ),
      ),
    );

Widget _pill(String t, {bool on = false, VoidCallback? tap, double w = 0}) => GestureDetector(
      onTap: tap,
      child: Container(
        height: 40, width: w == 0 ? null : w, padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
        child: Center(widthFactor: 1, child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: on ? AsfarPalette.accent : AsfarPalette.text))),
      ),
    );

BoxDecoration _card() => BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border));

bool _match(ChEdition e, String q, String lang) {
  if (lang.isNotEmpty && e.lang != lang) return false;
  if (q.isEmpty) return true;
  final s = q.toLowerCase();
  return e.title.toLowerCase().contains(s) || e.author.toLowerCase().contains(s);
}

int _cmp(ChEdition a, ChEdition b) {
  final c = a.author.toLowerCase().compareTo(b.author.toLowerCase());
  return c != 0 ? c : a.title.toLowerCase().compareTo(b.title.toLowerCase());
}

/// Optional hooks so highlights and notes (built elsewhere) can attach to the church reader.
/// [markColor] returns a highlight colour for a paragraph (null = none); [onParagraphAction] is called when the
/// small note button next to a paragraph is tapped; [refresh] makes the reader rebuild when marks change.
class ChurchHooks {
  final Color? Function(String editionId, String partId, String paraId)? markColor;
  final void Function(ChEdition edition, ChPart part, ChPara para)? onParagraphAction;
  final Listenable? refresh;
  const ChurchHooks({this.markColor, this.onParagraphAction, this.refresh});
}

/// Church tradition reading section (التقليد الكنسي): lists saved works and reads them.
class ChurchScreen extends StatefulWidget {
  final VoidCallback onSourceBack;
  final VoidCallback onDownloads;
  final ChurchHooks? hooks;
  const ChurchScreen({super.key, required this.onSourceBack, required this.onDownloads, this.hooks});
  @override
  State<ChurchScreen> createState() => _ChurchScreenState();
}

class _ChurchScreenState extends State<ChurchScreen> {
  final _srcStripCtl = ScrollController();
  ChCatalog? cat;
  Set<String> saved = {};
  String q = '', lang = '';
  int shown = 30;
  ChEdition? open;
  String? error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    asfarFocusMode.value = false;
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final c = await ChCatalog.load();
      final s = await ChurchStore.saved();
      if (mounted) setState(() { cat = c; saved = s; });
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر فتح فهرس التقليد الكنسي.');
    }
  }

  Future<void> _restoreLast() async {
    final p = await SharedPreferences.getInstance();
    final id = p.getString('asfar_church_last');
    // 0.11.0 parity: every catalogue work opens here; unsaved ones are fetched online (kept in memory only).
    final all = cat?.items.toList() ?? [];
    if (all.isEmpty) return;
    final e = all.where((x) => x.id == id).isEmpty ? (all..sort(_cmp)).first : all.firstWhere((x) => x.id == id);
    if (mounted) setState(() => open = e);
  }

  Future<void> _pickWork(List<ChEdition> list) async {
    final v = await _sheet<String>(context, [for (final e in list) (saved.contains(e.id) ? e.title : '${e.title} · عبر الإنترنت', e.id)], open?.id);
    if (v == null) return;
    _select(list.firstWhere((e) => e.id == v));
  }

  Future<void> _select(ChEdition e) async {
    setState(() => open = e);
    (await SharedPreferences.getInstance()).setString('asfar_church_last', e.id);
  }

  Widget _header() => SizedBox(
        height: 36,
        child: Row(children: [
          GestureDetector(
            onTap: widget.onSourceBack,
            child: Container(
              width: 135, height: 36,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('اختيار المصدر', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                const SizedBox(width: 8),
                svgIcon('back', AsfarPalette.text, 16),
              ]),
            ),
          ),
          Text('التقليد الكنسي', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final savedItems = cat == null ? <ChEdition>[] : (cat!.items.toList()..sort(_cmp));
    if (cat != null && savedItems.isNotEmpty && open == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && open == null) _restoreLast(); });
    }
    if (open != null) {
      final src = open!.source;
      final sources = <String>{for (final e in savedItems) e.source}.toList()..sort((a, b) => chSourceRank(a).compareTo(chSourceRank(b)));
      // One entry per work (card) in this group; the open edition stands for its own card.
      final seen = <String>{};
      final works = <ChEdition>[
        for (final e in savedItems)
          if (e.source == src && seen.add(e.card)) (e.card == open!.card ? open! : e),
      ];
      final editions = [for (final e in savedItems) if (e.card == open!.card && e.lang == open!.lang) e];
      final langs = <String>[for (final e in savedItems) if (e.card == open!.card) e.lang].toSet().toList();
      String edLabel(ChEdition e) => '${chSourceNames[e.source] ?? e.source} · ${chLangNames[e.lang] ?? e.lang}';
      final top = <Widget>[
        SizedBox(
          height: 32,
          child: ListView(controller: _srcStripCtl, scrollDirection: Axis.horizontal, children: [
            for (final sc in sources) ...[
              _chip(chSourceNames[sc] ?? sc, on: sc == src, tap: () => _select(savedItems.firstWhere((e) => e.source == sc))),
              const SizedBox(width: 8),
            ],
          ]),
        ),
        const SizedBox(height: 10),
        _dd(saved.contains(open!.id) ? open!.title : '${open!.title} · عبر الإنترنت', () => _pickWork(works)),
        const SizedBox(height: 10),
        _dd(edLabel(open!), () async {
          final v = await _sheet<String>(context, [for (final e in editions) (edLabel(e), e.id)], open!.id);
          if (v != null) _select(editions.firstWhere((e) => e.id == v));
        }),
      ];
      final langChips = <Widget>[
        // Segmented language toggle matching the jewish page (the page hides English).
        Container(
          height: 40,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final l in langs.where((l) => l != 'en'))
              GestureDetector(
                onTap: () => _select(savedItems.firstWhere((e) => e.card == open!.card && e.lang == l)),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: l == open!.lang ? AsfarPalette.text : null, borderRadius: BorderRadius.circular(999)),
                  child: Text(chLangNames[l] ?? l, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: l == open!.lang ? AsfarPalette.bg : AsfarPalette.muted)),
                ),
              ),
          ]),
        ),
      ];
      return ChurchReader(key: ValueKey(open!.id), edition: open!, hooks: widget.hooks, header: _header(), pickerTop: top, langChips: langChips);
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      _header(),
      const SizedBox(height: 14),
      if (error != null) Text(error!, style: TextStyle(color: AsfarPalette.muted)),
      if (cat == null && error == null) Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
      if (cat != null && cat!.items.isEmpty)
        Padding(padding: EdgeInsets.all(20), child: Text('لا نتائج.', style: TextStyle(color: AsfarPalette.muted))),
    ]);
  }
}

/// Reader for one saved work: part picker, text size, paragraphs, licence and source.
class ChurchReader extends StatefulWidget {
  final ChEdition edition;
  final Widget header;
  final List<Widget> pickerTop;
  final List<Widget> langChips;
  final ChurchHooks? hooks;
  const ChurchReader({super.key, required this.edition, required this.header, this.pickerTop = const [], this.langChips = const [], this.hooks});
  @override
  State<ChurchReader> createState() => _ChurchReaderState();
}

class _ChurchReaderState extends State<ChurchReader> {
  List<ChPart> parts = [];
  int idx = 0;
  double fs = 16;
  bool showMarks = true;
  // تمييز الكلمات (نظام المقارنة نفسه): زر تمييز ثم نقر الكلمات، وملاحظة مرتبطة بكل مدى.
  final rmarks = ReaderMarks('church');
  bool hlMode = false;
  String hlColor = 'yellow';
  bool loading = true;
  bool online = false;
  double prog = 0;
  String? error;
  final scroll = ScrollController();
  Timer? _posDebounce;
  late final ReadingPositionSaver _pos = ReadingPositionSaver(
    section: 'church',
    controller: scroll,
    label: () => widget.edition.title,
    state: () => {'e': widget.edition.id, 'i': idx},
  );

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      _posDebounce?.cancel();
      _posDebounce = Timer(const Duration(milliseconds: 600), _pos.saveNow);
    });
    rmarks.load().then((_) { if (mounted) setState(() {}); });
    _load();
  }

  @override
  void dispose() {
    _posDebounce?.cancel();
    _pos.dispose();
    scroll.dispose();
    super.dispose();
  }

  Widget _swatch(String c) => GestureDetector(
        onTap: () => setState(() => hlColor = c),
        child: Container(
          width: 28, height: 28,
          decoration: BoxDecoration(
            color: ReaderMarks.hlColors[c],
            shape: BoxShape.circle,
            border: Border.all(color: hlColor == c ? AsfarPalette.text : Colors.transparent, width: 2),
          ),
        ),
      );

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final isSaved = (await ChurchStore.saved()).contains(widget.edition.id);
      // Not saved: fetch online into memory, like the page (0.11.0 churchOnlineLoad).
      if (!isSaved && mounted) setState(() => online = true);
      final ps = isSaved
          ? await ChurchStore.read(widget.edition)
          : await ChurchStore.fetchParts(widget.edition, onProgress: (f) {
              if (mounted) setState(() => prog = f);
            });
      if (!mounted) return;
      setState(() {
        parts = ps;
        idx = (p.getInt('asfar_church_pos_${widget.edition.id}') ?? 0).clamp(0, ps.isEmpty ? 0 : ps.length - 1);
        fs = p.getDouble('asfar_church_fs') ?? 16;
        loading = false;
      });
      _pos.restore();
      Reminders.setLastReading('التقليد الكنسي: ${widget.edition.title}');
    } catch (_) {
      if (mounted) setState(() {
        loading = false;
        error = online ? 'تعذر الجلب عبر الإنترنت. تحقق من الاتصال، أو نزّل العمل من التنزيلات ← التقليد الكنسي.' : 'تعذر فتح هذا العمل. احذفه من التنزيلات ثم نزّله مرة أخرى.';
      });
    }
  }

  Future<void> _go(int i) async {
    if (i < 0 || i >= parts.length) return;
    setState(() => idx = i);
    if (scroll.hasClients) scroll.jumpTo(0);
    (await SharedPreferences.getInstance()).setInt('asfar_church_pos_${widget.edition.id}', i);
  }

  Future<void> _size(double d) async {
    setState(() => fs = (fs + d).clamp(12, 28));
    (await SharedPreferences.getInstance()).setDouble('asfar_church_fs', fs);
  }

  Future<void> _pick() async {
    final v = await _sheet<int>(context, [for (var i = 0; i < parts.length; i++) (parts[i].title, i)], idx);
    if (v != null) _go(v);
  }

  Widget _btn(String t, VoidCallback? f) => Expanded(
        child: GestureDetector(
          onTap: f,
          child: Container(
            height: 40, alignment: Alignment.center,
            decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
            child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
          ),
        ),
      );

  String _passage(ChEdition e, ChPart part, ChPara p) => 'church|${e.id}|${part.id}|${p.id}';

  Widget _para(ChEdition e, ChPart part, ChPara p) {
    final h = widget.hooks;
    final mark = showMarks ? h?.markColor?.call(e.id, part.id, p.id) : null;
    final style = p.type == 'heading'
        ? TextStyle(fontSize: fs + 2, fontWeight: FontWeight.w800, height: 1.7, color: AsfarPalette.accent)
        : p.type == 'footnote'
            ? TextStyle(fontSize: fs - 3, height: 1.7, color: AsfarPalette.muted)
            : TextStyle(fontSize: fs, height: 1.9, color: AsfarPalette.text);
    final canAct = h?.onParagraphAction != null && p.type != 'footnote';
    return Container(
      margin: EdgeInsets.only(bottom: p.type == 'heading' ? 10 : 12, top: p.type == 'heading' ? 8 : 0),
      padding: mark == null ? null : const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: mark == null ? null : BoxDecoration(color: mark.withValues(alpha: .22), borderRadius: BorderRadius.circular(10)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: p.type != 'footnote' && (hlMode || rmarks.of(_passage(e, part, p)).isNotEmpty)
              ? readerMarkText(
                  text: p.text,
                  style: style,
                  passage: _passage(e, part, p),
                  store: rmarks,
                  highlightMode: hlMode,
                  activeColor: hlColor,
                  rtl: e.rtl,
                  refLabel: '${e.title} · ${part.title}',
                  onChanged: () async {
                    setState(() {});
                    await rmarks.pruneNotes(_passage(e, part, p));
                  },
                  onOpenNote: (k, label) async {
                    await showReaderMarkNote(context, noteKey: k, refLabel: label, verseText: p.text);
                    if (mounted) setState(() {});
                  },
                )
              : SelectableText(p.text, style: style),
        ),
        if (canAct)
          GestureDetector(
            onTap: () => h!.onParagraphAction!(e, part, p),
            child: SizedBox(width: 32, height: 32, child: Icon(Icons.edit_note, size: 18, color: AsfarPalette.muted)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.hooks?.refresh;
    return r == null ? _build(context) : ListenableBuilder(listenable: r, builder: (c, _) => _build(c));
  }

  Widget _build(BuildContext context) {
    final e = widget.edition;
    final dir = e.rtl ? TextDirection.rtl : TextDirection.ltr;
    final part = parts.isEmpty ? null : parts[idx];
    return focusScope(ValueListenableBuilder<bool>(valueListenable: asfarFocusMode, builder: (ctx, focus, _) => ListView(controller: scroll, padding: EdgeInsets.fromLTRB(16, focus ? 56 : 23, 16, 20), children: [
      if (!focus) widget.header,
      if (!focus) const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _pill('تمييز', on: hlMode, tap: () => setState(() => hlMode = !hlMode)),
        if (hlMode)
          for (final c in ReaderMarks.colorOrder) _swatch(c),
        _pill('−', w: 52, tap: () => _size(-1)),
        Text(arabicDigits(fs.round()), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        _pill('+', w: 52, tap: () => _size(1)),
        ...widget.langChips,
        if (!focus) focusButton(),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14), decoration: _card(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...widget.pickerTop,
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 10),
            _dd(part?.title ?? '', _pick),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      if (loading)
        Center(
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: Column(children: [
              CircularProgressIndicator(color: AsfarPalette.accent),
              if (online) ...[
                const SizedBox(height: 12),
                Text('جارٍ الجلب عبر الإنترنت ${arabicDigits((prog * 100).round())}٪', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
              ],
            ]),
          ),
        ),
      if (error != null) Text(error!, style: TextStyle(color: AsfarPalette.muted)),
      if (part != null)
        Container(
          padding: const EdgeInsets.all(18), decoration: _card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(e.title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.muted, height: 1.5)),
            const SizedBox(height: 4),
            Text(e.author, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            const SizedBox(height: 6),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                GestureDetector(onTap: () => launchUrl(Uri.parse(e.sourceUrl), mode: LaunchMode.externalApplication), child: Text('المصدر والإسناد', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, decoration: TextDecoration.underline))),
                Text(' · ', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                GestureDetector(onTap: () => launchUrl(Uri.parse(e.licenseUrl), mode: LaunchMode.externalApplication), child: Text(e.license, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, decoration: TextDecoration.underline))),
              ]),
            ),
            if (e.attribution.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(e.attribution, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
            ],
            if (e.coverage.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(e.coverage, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
            ],
            const SizedBox(height: 14),
            Directionality(
              textDirection: dir,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final p in part.paras) _para(e, part, p),
              ]),
            ),
            if (parts.length > 1) ...[
              const SizedBox(height: 6),
              Row(children: [
                _btn('السابق', idx > 0 ? () => _go(idx - 1) : null),
                const SizedBox(width: 10),
                _btn('التالي', idx < parts.length - 1 ? () => _go(idx + 1) : null),
              ]),
            ],
          ]),
        ),
    ])));
  }
}

/// Downloads tab "التقليد الكنسي": every catalogue work with save/delete, plus the held ones shown faded.
class ChurchDownloadsTab extends StatefulWidget {
  const ChurchDownloadsTab({super.key});
  @override
  State<ChurchDownloadsTab> createState() => _ChurchDownloadsTabState();
}

class _ChurchDownloadsTabState extends State<ChurchDownloadsTab> {
  ChCatalog? cat;
  Set<String> saved = {};
  final prog = <String, double>{};
  final failed = <String>{};
  final failMsg = <String, String>{};
  String q = '', lang = '';
  bool onlySaved = false, showHeld = false;
  int shown = 30;
  String? error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final c = await ChCatalog.load();
      final s = await ChurchStore.saved();
      if (mounted) setState(() { cat = c; saved = s; });
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر فتح فهرس التقليد الكنسي.');
    }
  }

  Future<void> _save(ChEdition e) async {
    setState(() { prog[e.id] = 0; failed.remove(e.id); });
    final nid = 3000 + (e.id.hashCode.abs() % 5000);
    await Notify.init();
    var last = -1;
    try {
      await ChurchStore.save(e, onProgress: (f) {
        if (!mounted) return;
        setState(() => prog[e.id] = f);
        final pct = (f * 100).round();
        if (pct != last && pct % 10 == 0) { last = pct; Notify.downloadProgress(nid, e.title, f); }
      });
      Notify.downloadDone(nid, e.title);
      if (mounted) setState(() { prog.remove(e.id); saved.add(e.id); });
    } catch (err) {
      Notify.downloadFailed(nid, e.title);
      if (mounted) setState(() { prog.remove(e.id); failed.add(e.id); failMsg[e.id] = dlErrorText(err); });
    }
  }

  Future<void> _delete(ChEdition e) async {
    await ChurchStore.delete(e);
    if (mounted) setState(() => saved.remove(e.id));
  }

  Widget _row(ChEdition e) {
    final p = prog[e.id];
    final sz = chSize(e.size);
    return Container(
      margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14), decoration: _card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e.title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text, height: 1.5)),
        const SizedBox(height: 4),
        Text(e.author, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _tag(chLangNames[e.lang] ?? e.lang, c: _kPurple),
          _tag(chSourceNames[e.source] ?? e.source),
          if (sz.isNotEmpty) _tag(sz),
        ]),
        const SizedBox(height: 12),
        if (failed.contains(e.id)) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('تعذر التنزيل: ${failMsg[e.id] ?? 'تحقق من الاتصال وأعد المحاولة.'}', style: const TextStyle(fontSize: 12.5, color: Color(0xFFEF4444)))),
        if (p != null)
          Row(children: [
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: p, minHeight: 8, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset))),
            const SizedBox(width: 10),
            Text('${arabicDigits((p * 100).round())}٪', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
          ])
        else if (saved.contains(e.id))
          Row(children: [
            Text('تم التنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
            const Spacer(),
            GestureDetector(
              onTap: () => _delete(e),
              child: Container(height: 33, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text('حذف', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
            ),
          ])
        else
          GestureDetector(
            onTap: () => _save(e),
            child: Container(
              width: 90, height: 33, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('تنزيل', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(width: 8),
                svgIcon('dr_downloads', Colors.white, 16),
              ]),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (error != null) return Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: TextStyle(color: AsfarPalette.muted)));
    if (cat == null) return Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent)));
    final all = cat!.items;
    final items = all.where((e) => _match(e, q, lang) && (!onlySaved || saved.contains(e.id))).toList()..sort(_cmp);
    final langs = {for (final e in all) e.lang}.toList()..sort((a, b) => all.where((e) => e.lang == b).length.compareTo(all.where((e) => e.lang == a).length));
    final held = cat!.held.where((h) => q.isEmpty || h.title.toLowerCase().contains(q.toLowerCase()) || h.author.toLowerCase().contains(q.toLowerCase())).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(15), decoration: _card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('التقليد الكنسي', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 19, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [
              _tag('${arabicDigits(all.length)} عملًا قابلًا للتنزيل', c: AsfarPalette.accent),
              _tag('محفوظ: ${arabicDigits(saved.length)}'),
              _tag('غير متاح حاليًا: ${arabicDigits(cat!.held.length)}'),
            ]),
            const SizedBox(height: 10),
             Text('نصوص الآباء والمجامع والليتورجيات من CCEL وPatrologia Latina وPatristic Text Archive وغيرها، بلغاتها (الإنجليزية واللاتينية واليونانية والسريانية والقبطية). كل ملف يُفحص بـ SHA-256 قبل الحفظ ولا يُحفظ نص ناقص.',
                style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
          ]),
        ),
        const SizedBox(height: 12),
        _search('ابحث في العنوان أو المؤلف', (v) => setState(() { q = v.trim(); shown = 30; })),
        const SizedBox(height: 10),
        SizedBox(
          height: 32,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _chip('الكل', on: lang.isEmpty && !onlySaved, tap: () => setState(() { lang = ''; onlySaved = false; shown = 30; })),
            const SizedBox(width: 6),
            _chip('المحفوظ', on: onlySaved, tap: () => setState(() { onlySaved = !onlySaved; shown = 30; })),
            for (final l in langs) ...[const SizedBox(width: 6), _chip(chLangNames[l] ?? l, on: lang == l, tap: () => setState(() { lang = lang == l ? '' : l; shown = 30; }))],
          ]),
        ),
        const SizedBox(height: 12),
        for (final e in items.take(shown)) _row(e),
        if (items.length > shown)
          GestureDetector(
            onTap: () => setState(() => shown += 30),
            child: Container(height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Text('عرض المزيد (${arabicDigits(items.length - shown)})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
          ),
        if (items.isEmpty) Padding(padding: EdgeInsets.all(20), child: Text('لا نتائج.', style: TextStyle(color: AsfarPalette.muted))),
        const SizedBox(height: 14),
        GestureDetector(
          onTap: () => setState(() => showHeld = !showHeld),
          child: Container(
            height: 44, padding: const EdgeInsets.symmetric(horizontal: 14), decoration: _card(),
            child: Row(children: [
              Text('غير متاح حاليًا (${arabicDigits(held.length)})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
              const Spacer(),
              Icon(showHeld ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 18, color: AsfarPalette.muted),
            ]),
          ),
        ),
        if (showHeld)
          for (final h in held.take(60))
            Opacity(
              opacity: .5,
              child: Container(
                margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(14), decoration: _card(),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(h.title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const SizedBox(height: 4),
                  Text(h.author, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                  const SizedBox(height: 6),
                  Text(h.reason, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 12, height: 1.5, color: AsfarPalette.muted)),
                ]),
              ),
            ),
      ]),
    );
  }
}
