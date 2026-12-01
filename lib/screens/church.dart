import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/notify.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../data/church_extract.dart' show ChPara;
import '../data/church_store.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;

const _kPurple = Color(0xFFA855F7);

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
            style: const TextStyle(fontSize: 14, color: AsfarPalette.text),
            cursorColor: AsfarPalette.accent,
            decoration: InputDecoration(border: InputBorder.none, isCollapsed: true, hintText: hint, hintStyle: const TextStyle(fontSize: 14, color: AsfarPalette.muted)),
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

  Future<void> _init() async {
    try {
      final c = await ChCatalog.load();
      final s = await ChurchStore.saved();
      if (mounted) setState(() { cat = c; saved = s; });
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر فتح فهرس التقليد الكنسي.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (open != null) {
      return ChurchReader(key: ValueKey(open!.id), edition: open!, hooks: widget.hooks, onBack: () => setState(() => open = null));
    }
    final items = cat == null ? <ChEdition>[] : (cat!.items.where((e) => saved.contains(e.id) && _match(e, q, lang)).toList()..sort(_cmp));
    final langs = {for (final e in cat?.items ?? <ChEdition>[]) if (saved.contains(e.id)) e.lang};
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      SizedBox(
        height: 36,
        child: Row(children: [
          GestureDetector(
            onTap: widget.onSourceBack,
            child: Container(
              width: 135, height: 36,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('اختيار المصدر', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                const SizedBox(width: 8),
                svgIcon('back', AsfarPalette.text, 16),
              ]),
            ),
          ),
          const Text('التقليد الكنسي', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 14),
      if (error != null) Text(error!, style: const TextStyle(color: AsfarPalette.muted)),
      if (cat == null && error == null) const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
      if (cat != null && saved.isEmpty)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('لا توجد أعمال محفوظة بعد', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 17, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            const Text('احفظ الأعمال التي تريد قراءتها من التنزيلات ← التقليد الكنسي. بعد الحفظ تُقرأ بدون اتصال.', style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 14),
            GestureDetector(
              onTap: widget.onDownloads,
              child: Container(
                height: 40, padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('فتح التنزيلات', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                ]),
              ),
            ),
          ]),
        ),
      if (cat != null && saved.isNotEmpty) ...[
        _search('ابحث في العنوان أو المؤلف', (v) => setState(() { q = v.trim(); shown = 30; })),
        const SizedBox(height: 10),
        SizedBox(
          height: 32,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            _chip('الكل', on: lang.isEmpty, tap: () => setState(() { lang = ''; shown = 30; })),
            for (final l in langs) ...[const SizedBox(width: 6), _chip(chLangNames[l] ?? l, on: lang == l, tap: () => setState(() { lang = l; shown = 30; }))],
          ]),
        ),
        const SizedBox(height: 12),
        for (final e in items.take(shown))
          GestureDetector(
            onTap: () => setState(() => open = e),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14), decoration: _card(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text, height: 1.5)),
                const SizedBox(height: 4),
                Text(e.author, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  _tag(chLangNames[e.lang] ?? e.lang, c: _kPurple),
                  _tag(chSourceNames[e.source] ?? e.source),
                ]),
              ]),
            ),
          ),
        if (items.length > shown)
          GestureDetector(
            onTap: () => setState(() => shown += 30),
            child: Container(height: 40, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Text('عرض المزيد (${arabicDigits(items.length - shown)})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
          ),
        if (items.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('لا نتائج.', style: TextStyle(color: AsfarPalette.muted))),
      ],
    ]);
  }
}

/// Reader for one saved work: part picker, text size, paragraphs, licence and source.
class ChurchReader extends StatefulWidget {
  final ChEdition edition;
  final VoidCallback onBack;
  final ChurchHooks? hooks;
  const ChurchReader({super.key, required this.edition, required this.onBack, this.hooks});
  @override
  State<ChurchReader> createState() => _ChurchReaderState();
}

class _ChurchReaderState extends State<ChurchReader> {
  List<ChPart> parts = [];
  int idx = 0;
  double fs = 16;
  bool loading = true;
  String? error;
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final ps = await ChurchStore.read(widget.edition);
      if (!mounted) return;
      setState(() {
        parts = ps;
        idx = (p.getInt('asfar_church_pos_${widget.edition.id}') ?? 0).clamp(0, ps.isEmpty ? 0 : ps.length - 1);
        fs = p.getDouble('asfar_church_fs') ?? 16;
        loading = false;
      });
      Reminders.setLastReading('التقليد الكنسي: ${widget.edition.title}');
    } catch (_) {
      if (mounted) setState(() { loading = false; error = 'تعذر فتح هذا العمل. احذفه من التنزيلات ثم نزّله مرة أخرى.'; });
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
    final v = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: parts.length,
            itemBuilder: (_, i) => ListTile(
              title: Text(parts[i].title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: TextStyle(fontSize: 14, color: i == idx ? AsfarPalette.accent : AsfarPalette.text)),
              onTap: () => Navigator.pop(c, i),
            ),
          ),
        ),
      ),
    );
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

  Widget _para(ChEdition e, ChPart part, ChPara p) {
    final h = widget.hooks;
    final mark = h?.markColor?.call(e.id, part.id, p.id);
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
        Expanded(child: SelectableText(p.text, style: style)),
        if (canAct)
          GestureDetector(
            onTap: () => h!.onParagraphAction!(e, part, p),
            child: const SizedBox(width: 32, height: 32, child: Icon(Icons.edit_note, size: 18, color: AsfarPalette.muted)),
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
    return ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      SizedBox(
        height: 36,
        child: Row(children: [
          GestureDetector(
            onTap: widget.onBack,
            child: Container(
              width: 110, height: 36,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('الأعمال', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                const SizedBox(width: 8),
                svgIcon('back', AsfarPalette.text, 16),
              ]),
            ),
          ),
          const Spacer(),
          GestureDetector(onTap: () => _size(-1), child: const SizedBox(width: 40, height: 36, child: Center(child: Text('أ-', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text))))),
          GestureDetector(onTap: () => _size(1), child: const SizedBox(width: 40, height: 36, child: Center(child: Text('أ+', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text))))),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14), decoration: _card(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.5)),
          const SizedBox(height: 4),
          Text(e.author, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
          if (parts.length > 1) ...[
            const SizedBox(height: 12),
            GestureDetector(
              onTap: _pick,
              child: Container(
                height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text(part?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
                  const Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              _btn('السابق', idx > 0 ? () => _go(idx - 1) : null),
              const SizedBox(width: 10),
              _btn('التالي', idx < parts.length - 1 ? () => _go(idx + 1) : null),
            ]),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      if (loading) const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
      if (error != null) Text(error!, style: const TextStyle(color: AsfarPalette.muted)),
      if (part != null)
        Container(
          padding: const EdgeInsets.all(18), decoration: _card(),
          child: Directionality(
            textDirection: dir,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final p in part.paras) _para(e, part, p),
            ]),
          ),
        ),
      if (part != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14), decoration: _card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('المصدر والترخيص', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            Text(e.license, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            if (e.attribution.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(e.attribution, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
            ],
            if (e.coverage.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(e.coverage, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
            ],
            const SizedBox(height: 10),
            Row(children: [
              GestureDetector(onTap: () => launchUrl(Uri.parse(e.sourceUrl), mode: LaunchMode.externalApplication), child: const Text('المصدر', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent))),
              const SizedBox(width: 18),
              GestureDetector(onTap: () => launchUrl(Uri.parse(e.licenseUrl), mode: LaunchMode.externalApplication), child: const Text('الترخيص', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent))),
            ]),
          ]),
        ),
      ],
    ]);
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
    } catch (_) {
      Notify.downloadFailed(nid, e.title);
      if (mounted) setState(() { prog.remove(e.id); failed.add(e.id); });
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
        Text(e.title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text, height: 1.5)),
        const SizedBox(height: 4),
        Text(e.author, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _tag(chLangNames[e.lang] ?? e.lang, c: _kPurple),
          _tag(chSourceNames[e.source] ?? e.source),
          if (sz.isNotEmpty) _tag(sz),
        ]),
        const SizedBox(height: 12),
        if (failed.contains(e.id)) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('تعذر التنزيل. تحقق من الاتصال وأعد المحاولة.', style: TextStyle(fontSize: 12.5, color: Color(0xFFEF4444)))),
        if (p != null)
          Row(children: [
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: p, minHeight: 8, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset))),
            const SizedBox(width: 10),
            Text('${arabicDigits((p * 100).round())}٪', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
          ])
        else if (saved.contains(e.id))
          Row(children: [
            const Text('تم التنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
            const Spacer(),
            GestureDetector(
              onTap: () => _delete(e),
              child: Container(height: 33, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: const Text('حذف', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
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
    if (error != null) return Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: const TextStyle(color: AsfarPalette.muted)));
    if (cat == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent)));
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
            const Text('التقليد الكنسي', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 19, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [
              _tag('${arabicDigits(all.length)} عملًا قابلًا للتنزيل', c: AsfarPalette.accent),
              _tag('محفوظ: ${arabicDigits(saved.length)}'),
              _tag('غير متاح حاليًا: ${arabicDigits(cat!.held.length)}'),
            ]),
            const SizedBox(height: 10),
            const Text('نصوص الآباء والمجامع والليتورجيات من CCEL وPatrologia Latina وPatristic Text Archive وغيرها، بلغاتها (الإنجليزية واللاتينية واليونانية والسريانية والقبطية). كل ملف يُفحص بـ SHA-256 قبل الحفظ ولا يُحفظ نص ناقص.',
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
                child: Text('عرض المزيد (${arabicDigits(items.length - shown)})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
          ),
        if (items.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('لا نتائج.', style: TextStyle(color: AsfarPalette.muted))),
        const SizedBox(height: 14),
        GestureDetector(
          onTap: () => setState(() => showHeld = !showHeld),
          child: Container(
            height: 44, padding: const EdgeInsets.symmetric(horizontal: 14), decoration: _card(),
            child: Row(children: [
              Text('غير متاح حاليًا (${arabicDigits(held.length)})', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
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
                  Text(h.title, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const SizedBox(height: 4),
                  Text(h.author, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                  const SizedBox(height: 6),
                  Text(h.reason, textDirection: TextDirection.ltr, textAlign: TextAlign.start, style: const TextStyle(fontSize: 12, height: 1.5, color: AsfarPalette.muted)),
                ]),
              ),
            ),
      ]),
    );
  }
}
