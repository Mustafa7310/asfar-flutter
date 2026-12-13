import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/parallels_store.dart';
import '../data/refs.dart';
import 'pc_widgets.dart';

/// المواضع المتوازية. [onOpenRef] opens a Bible/Quran/hadith reference in the app's reader
/// (sefaria and external links open in the browser). [onOpenConcept] jumps to a concept page.
class ParallelsScreen extends StatefulWidget {
  final String? openId;
  final void Function(Ref ref)? onOpenRef;
  final void Function(String topic)? onOpenConcept;
  const ParallelsScreen({super.key, this.openId, this.onOpenRef, this.onOpenConcept});
  @override
  State<ParallelsScreen> createState() => _ParallelsScreenState();
}

class _ParallelsScreenState extends State<ParallelsScreen> {
  List<ParallelSet> sets = [];
  String? openId;
  String topic = 'all';
  List<String> topics = [], marks = [];
  final markCtl = TextEditingController();
  bool loaded = false;

  @override
  void initState() {
    super.initState();
    openId = widget.openId;
    _reload();
  }

  @override
  void didUpdateWidget(ParallelsScreen old) {
    super.didUpdateWidget(old);
    if (widget.openId != old.openId) setState(() => openId = widget.openId);
  }

  @override
  void dispose() {
    markCtl.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final s = await ParallelsStore.all();
    final t = await ParallelsStore.topics();
    if (!mounted) return;
    setState(() { sets = s; topics = t; loaded = true; });
  }

  void _open(Ref r) {
    if (r.c == 'sefaria') {
      pcOpenUrl('https://www.sefaria.org/${Uri.encodeComponent(r.ref.replaceAll(' ', '_'))}');
    } else if (r.c == 'external' && r.url.isNotEmpty) {
      pcOpenUrl(r.url);
    } else if (widget.onOpenRef != null) {
      widget.onOpenRef!(r);
    }
  }

  ParallelSet? get current => openId == null ? null : sets.where((s) => s.id == openId).cast<ParallelSet?>().firstWhere((_) => true, orElse: () => null);

  @override
  Widget build(BuildContext context) {
    final set = current;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: set != null ? _detail(set) : _list());
  }

  List<Widget> _list() {
    final shown = [for (final s in sets) if (topic == 'all' || s.topic == topic) s];
    return [
      const PcTitle('المواضع المتوازية'),
      const SizedBox(height: 6),
      Text('القصة أو الفكرة الواحدة من الكتاب المقدس والقرآن والتقليد اليهودي والمصادر المنحولة، جنبًا إلى جنب.', style: TextStyle(fontSize: 13.5, color: AsfarPalette.muted, height: 1.8)),
      const SizedBox(height: 12),
      Align(alignment: AlignmentDirectional.centerStart, child: IntrinsicWidth(child: PcBtn('＋ مجموعة جديدة', () => _editor(null), h: 40))),
      const SizedBox(height: 14),
      Row(children: [
        Text('الموضوع', style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
        const SizedBox(width: 12),
        Expanded(
          child: PcField(topic == 'all' ? 'كل الموضوعات' : topic, () async {
            final v = await pcSheet<String>(context, [('كل الموضوعات', 'all'), for (final t in topics) (t, t)]);
            if (v != null) setState(() => topic = v);
          }),
        ),
        const SizedBox(width: 12),
        Text('${arNum(shown.length)} مجموعة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
      ]),
      const SizedBox(height: 12),
      if (!loaded) Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
      for (final s in shown)
        GestureDetector(
          onTap: () => setState(() { openId = s.id; marks = []; }),
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: pcCardDeco(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${s.relLabel}${s.curated ? '' : ' · من إنشائك'}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pcAccent)),
              const SizedBox(height: 6),
              Text(s.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 6),
              Text(s.items.map(refLabel).join(' · '), style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.7)),
              if (s.topic.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2), decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)), child: Text(s.topic, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted))),
              ],
            ]),
          ),
        ),
       Padding(
        padding: EdgeInsets.only(top: 6),
        child: Text('المجموعات المرفقة نقطة بداية منقّحة، وليست فهرسًا شاملًا. نصوص الكتاب المقدس والقرآن تُحمَّل من مصادر التطبيق نفسها، ونصوص التقليد اليهودي من Sefaria. المصادر المنحولة غير الموجودة في التطبيق تظهر بملخص ورابط.', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.8)),
      ),
    ];
  }

  List<Widget> _detail(ParallelSet set) {
    return [
      PcTitle(set.title, back: 'كل المجموعات', onBack: () => setState(() { openId = null; marks = []; })),
      const SizedBox(height: 6),
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(set.relLabel + (set.topic.isNotEmpty ? ' · ' : ''), style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        if (set.topic.isNotEmpty)
          GestureDetector(
            onTap: widget.onOpenConcept == null ? null : () => widget.onOpenConcept!(set.topic),
            child: Text(set.topic, style: TextStyle(fontSize: 13, color: pcAccent, fontWeight: FontWeight.w700)),
          ),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        PcBtn('تعديل', () => _editor(set)),
        if (set.edited) PcBtn('استرجاع الأصل', () async {
          if (await pcConfirm(context, 'استرجاع النسخة الأصلية وحذف تعديلاتك على هذه المجموعة؟')) {
            await ParallelsStore.remove(set.id);
            await _reload();
          }
        }),
        if (!set.curated) PcBtn('حذف', () async {
          if (await pcConfirm(context, 'حذف هذه المجموعة؟', ok: 'حذف')) {
            await ParallelsStore.remove(set.id);
            setState(() { openId = null; });
            await _reload();
          }
        }),
      ]),
      const SizedBox(height: 14),
      if (set.note.isNotEmpty) Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)), child: Text(set.note, style: TextStyle(fontSize: 14, height: 1.9, color: AsfarPalette.text))),
      Text('ميّز عنصرًا مشتركًا في كل الأعمدة:', style: TextStyle(fontSize: 13, color: AsfarPalette.text)),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: markCtl, style: TextStyle(color: AsfarPalette.text, fontSize: 14), decoration: pcInput('مثال: النار، الأصنام، الغراب'), onSubmitted: (_) => _addMark())),
        const SizedBox(width: 8),
        PcBtn('تمييز', _addMark, h: 44),
        const SizedBox(width: 6),
        PcBtn('مسح', () => setState(() => marks = []), h: 44),
      ]),
      if (marks.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < marks.length; i++) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: pcMarkColors[i % 4], borderRadius: BorderRadius.circular(6)), child: Text(marks[i], style: TextStyle(fontSize: 12.5, color: AsfarPalette.text))),
          ]),
        ),
      const SizedBox(height: 14),
      for (final it in set.items) RefColumn(key: ValueKey('${set.id}-${refLabel(it)}-${it.c}-${set.items.indexOf(it)}'), item: it, marks: marks, onOpen: _open),
    ];
  }

  void _addMark() {
    final v = markCtl.text.trim();
    if (v.isNotEmpty && !marks.contains(v)) setState(() => marks = [...marks, v]);
    markCtl.clear();
  }

  Future<void> _editor(ParallelSet? existing, {String prefill = ''}) async {
    final res = await showDialog<ParallelSet>(context: context, builder: (c) => _SetEditor(existing: existing, topics: topics, prefill: prefill));
    if (res == null) return;
    await ParallelsStore.save(res);
    await _reload();
    if (mounted) setState(() { openId = res.id; });
  }

  /// Opens the "new set" editor with a first reference filled in (used from a verse's action menu).
  Future<void> newWithRef(String ref) => _editor(null, prefill: ref);
}

/// Shows the "new parallel set" editor prefilled with one reference
/// (the verse action menu's «＋ مجموعة توازٍ» button, as on the page).
Future<void> showParallelSetEditor(BuildContext context, String prefillRef) async {
  final topics = await ParallelsStore.topics();
  if (!context.mounted) return;
  final res = await showDialog<ParallelSet>(context: context, builder: (c) => _SetEditor(existing: null, topics: topics, prefill: prefillRef));
  if (res != null) await ParallelsStore.save(res);
}

class _SetEditor extends StatefulWidget {
  final ParallelSet? existing;
  final List<String> topics;
  final String prefill;
  const _SetEditor({required this.existing, required this.topics, required this.prefill});
  @override
  State<_SetEditor> createState() => _SetEditorState();
}

class _SetEditorState extends State<_SetEditor> {
  late final title = TextEditingController(text: widget.existing?.title ?? '');
  late final items = TextEditingController(text: widget.existing == null ? widget.prefill : widget.existing!.items.where((i) => i.c != 'external').map(refEditorText).join('\n'));
  late final texts = TextEditingController(text: widget.existing == null ? '' : widget.existing!.items.where((i) => i.c == 'external').map((i) => '${i.label} | ${i.summary}').join('\n'));
  late final note = TextEditingController(text: widget.existing?.note ?? '');
  late String topic = widget.existing?.topic ?? '';
  String error = '';

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(t, style: TextStyle(fontSize: 13, color: AsfarPalette.text)));

  void _save() {
    if (title.text.trim().isEmpty) return setState(() => error = 'اكتب عنوانًا للمجموعة.');
    final lines = items.text.split(RegExp(r'\n+')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final parsed = [for (final l in lines) (l, parseRef(l))];
    final bad = [for (final p in parsed) if (p.$2 == null) p.$1];
    final oldExt = widget.existing?.items.where((i) => i.c == 'external').toList() ?? [];
    final ext = <Ref>[];
    for (final l in texts.text.split(RegExp(r'\n+')).map((s) => s.trim()).where((s) => s.isNotEmpty)) {
      final k = l.indexOf('|');
      final label = (k < 0 ? (l.length > 40 ? l.substring(0, 40) : l) : l.substring(0, k)).trim();
      final summary = (k < 0 ? l : l.substring(k + 1)).trim();
      final old = oldExt.where((x) => x.label == label);
      ext.add(Ref('external', label: label, summary: summary, url: old.isEmpty ? '' : old.first.url, note: old.isEmpty ? '' : old.first.note));
    }
    if (bad.isNotEmpty || (parsed.isEmpty && ext.isEmpty)) {
      return setState(() => error = bad.isNotEmpty ? 'تعذّر الفهم: ${bad.join('، ')}' : 'أضف موضعًا أو نصًا واحدًا على الأقل.');
    }
    Navigator.pop(
      context,
      ParallelSet(
        id: widget.existing?.id ?? ParallelsStore.newId(),
        title: title.text.trim(), topic: topic, note: note.text.trim(), rel: widget.existing?.rel ?? '',
        items: [for (final p in parsed) p.$2!, ...ext],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: AsfarPalette.card,
        insetPadding: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: AsfarPalette.border)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.existing == null ? 'مجموعة توازٍ جديدة' : 'تعديل المجموعة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            _label('العنوان'),
            TextField(controller: title, style: TextStyle(color: AsfarPalette.text, fontSize: 14), decoration: pcInput('')),
            _label('الموضوع'),
            PcField(topic.isEmpty ? 'بدون' : topic, () async {
              final v = await pcSheet<String>(context, [('بدون', ''), for (final t in widget.topics) (t, t)]);
              if (v != null) setState(() => topic = v);
            }),
            _label('المواضع، كل موضع في سطر'),
            TextField(controller: items, minLines: 4, maxLines: 8, style: TextStyle(color: AsfarPalette.text, fontSize: 14), decoration: pcInput('تك 4:1-16\nالمائدة 27-32\nsefaria: Mishnah Sanhedrin 4:5')),
            _label('نصوص أضيفها بنفسي، كل نص في سطر بصيغة: العنوان | النص'),
            TextField(controller: texts, minLines: 3, maxLines: 8, style: TextStyle(color: AsfarPalette.text, fontSize: 14), decoration: pcInput('مثال: المدراش، رواية قابيل | نص قصير أو ملخص')),
            Padding(padding: EdgeInsets.only(top: 8), child: Text('أمثلة: «تك 4:1-16»، «يو 3:16»، «البقرة 255»، «سورة ق 38»، «q 2:255». ولنصوص Sefaria اكتب المرجع بالإنجليزية بعد «sefaria:».', style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.7))),
            _label('ملاحظة منهجية'),
            TextField(controller: note, minLines: 2, maxLines: 5, style: TextStyle(color: AsfarPalette.text, fontSize: 14), decoration: pcInput('')),
            SizedBox(height: 22, child: Text(error, style: const TextStyle(color: Color(0xFFD14343), fontSize: 13))),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [PcBtn('إلغاء', () => Navigator.pop(context)), const SizedBox(width: 8), PcBtn('حفظ', _save, accent: true)]),
          ]),
        ),
      );
}
