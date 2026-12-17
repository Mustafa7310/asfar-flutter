import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/parallels_store.dart';
import '../data/refs.dart';
import 'concepts_tabs.dart';
import 'pc_widgets.dart';
import 'timeline.dart';

/// المفاهيم. Every concept is a notes topic: pivotal texts, linked parallel sets and the user's notes.
class ConceptsScreen extends StatefulWidget {
  final String? openTopic;
  final void Function(Ref ref)? onOpenRef;
  final void Function(String setId)? onOpenParallel;
  final void Function(String topic)? onOpenNotes;
  const ConceptsScreen({super.key, this.openTopic, this.onOpenRef, this.onOpenParallel, this.onOpenNotes});
  @override
  State<ConceptsScreen> createState() => _ConceptsScreenState();
}

class _Summary {
  final int anchors, sets, notes;
  final bool custom;
  _Summary(this.anchors, this.sets, this.notes, this.custom);
}

class _ConceptsScreenState extends State<ConceptsScreen> {
  List<String> topics = [];
  Map<String, _Summary> sums = {};
  String? open;
  bool timeline = false, mapFirst = false;
  // detail data
  List<Ref> anchors = [];
  List<(String, String)> texts = [];
  List<ParallelSet> sets = [];
  int notes = 0;
  bool hasCustom = false, loaded = false;

  @override
  void initState() {
    super.initState();
    open = widget.openTopic;
    _loadList();
    if (open != null) _loadDetail(open!);
  }

  @override
  void didUpdateWidget(ConceptsScreen old) {
    super.didUpdateWidget(old);
    if (widget.openTopic != old.openTopic) {
      setState(() => open = widget.openTopic);
      if (open != null) _loadDetail(open!);
    }
  }

  void _openRef(Ref r) {
    if (r.c == 'sefaria') {
      pcOpenUrl('https://www.sefaria.org/${Uri.encodeComponent(r.ref.replaceAll(' ', '_'))}');
    } else if (r.c == 'external' && r.url.isNotEmpty) {
      pcOpenUrl(r.url);
    } else {
      widget.onOpenRef?.call(r);
    }
  }

  Future<void> _loadList() async {
    final t = await ParallelsStore.topics();
    final all = await ParallelsStore.all();
    final m = <String, _Summary>{};
    for (final x in t) {
      final c = await ParallelsStore.concept(x);
      final a = c.anchors ?? ParallelsData.instance.concepts[x] ?? [];
      m[x] = _Summary(a.length, all.where((s) => s.topic == x).length, await ParallelsStore.noteCount(x), ParallelsData.instance.concepts[x] == null);
    }
    if (!mounted) return;
    setState(() { topics = t; sums = m; loaded = true; });
  }

  Future<void> _loadDetail(String t) async {
    final c = await ParallelsStore.concept(t);
    final all = await ParallelsStore.all();
    final n = await ParallelsStore.noteCount(t);
    if (!mounted) return;
    setState(() {
      anchors = c.anchors ?? ParallelsData.instance.concepts[t] ?? [];
      texts = c.texts ?? [];
      sets = [for (final s in all) if (s.topic == t) s];
      notes = n;
      hasCustom = c.any;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (timeline) return TimelineView(onClose: () => setState(() => timeline = false), onConcepts: () => setState(() => timeline = false), onOpenRef: widget.onOpenRef, initialMap: mapFirst);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: open == null ? _list() : _detail(open!));
  }

  List<Widget> _list() => [
        const PcTitle('المفاهيم'),
        const SizedBox(height: 6),
        Text('كل مفهوم صفحة بتجمع نصوصه المحورية من الكتاب المقدس والقرآن، والمواضع المتوازية المرتبطة بيه، وملاحظاتك المصنفة تحته. المفاهيم هي نفسها موضوعات تصنيف الملاحظات.', style: TextStyle(fontSize: 13.5, color: AsfarPalette.muted, height: 1.8)),
        const SizedBox(height: 12),
        Row(children: [
          IntrinsicWidth(child: PcBtn('الخط الزمني', () => setState(() { mapFirst = false; timeline = true; }), accent: true, h: 40)),
          const SizedBox(width: 8),
          IntrinsicWidth(child: PcBtn('الخريطة', () => setState(() { mapFirst = true; timeline = true; }), h: 40)),
        ]),
        const SizedBox(height: 14),
        // المفاهيم المصنّفة بحسب الدين: تبويبات الإسلام والمسيحية واليهودية،
        // ببيانات حزمة قابلة للتحديث وبمراجع قابلة للتحقق.
        GestureDetector(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Scaffold(body: SafeArea(child: ConceptsTabs())))),
          child: Container(
            width: double.infinity, margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.accent)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('المفاهيم بحسب الدين', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
              const SizedBox(height: 6),
              Text('ثلاثة تبويبات: الإسلام والمسيحية واليهودية. لكل مفهوم نبذة، ثم شواهده من مصادر القراءة، ثم آراء المذاهب والفرق، ثم — في المسيحية واليهودية — النصوص التي تُبطله.',
                  style: TextStyle(fontSize: 12.5, height: 1.8, color: AsfarPalette.text)),
            ]),
          ),
        ),
        if (!loaded) Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
        for (final t in topics)
          GestureDetector(
            onTap: () { setState(() => open = t); _loadDetail(t); },
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: pcCardDeco(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                const SizedBox(height: 6),
                Text(
                  '${(sums[t]?.anchors ?? 0) > 0 ? '${arNum(sums[t]!.anchors)} نصوص محورية' : 'من إضافتك'} · ${arNum(sums[t]?.sets ?? 0)} توازٍ · ${arNum(sums[t]?.notes ?? 0)} ملاحظة',
                  style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.7),
                ),
              ]),
            ),
          ),
      ];

  Widget _h2(String t) => Padding(padding: const EdgeInsets.fromLTRB(0, 22, 0, 10), child: Text(t, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text)));

  List<Widget> _detail(String t) => [
        PcTitle(t, back: 'كل المفاهيم', onBack: () { setState(() => open = null); _loadList(); }, actions: [PcBtn('تعديل', () => _edit(t))]),
        _h2('نصوص محورية'),
        if (anchors.isEmpty) Text('لا توجد نصوص محورية مرفقة لهذا المفهوم. أضف مجموعة توازٍ بموضوعه.', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        for (var i = 0; i < anchors.length; i++) RefColumn(key: ValueKey('$t-$i-${refLabel(anchors[i])}'), item: anchors[i], onOpen: _openRef, showNote: false),
        if (anchors.isNotEmpty) Text('نقطة بداية مختارة، وليست قائمة شاملة.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        if (texts.isNotEmpty) ...[
          _h2('نصوصي'),
          for (final x in texts)
            Container(
              margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14), width: double.infinity, decoration: pcCardDeco(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2), decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)), child: Text(x.$1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pcCorpusColor['external']))),
                const SizedBox(height: 8),
                Text(x.$2, style: TextStyle(fontSize: 14.5, height: 1.9, color: AsfarPalette.text)),
              ]),
            ),
        ],
        _h2('المواضع المتوازية (${arNum(sets.length)})'),
        if (sets.isEmpty) Text('لا توجد مجموعات بعد.', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        for (final p in sets)
          GestureDetector(
            onTap: widget.onOpenParallel == null ? null : () => widget.onOpenParallel!(p.id),
            child: Container(
              width: double.infinity, margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16), decoration: pcCardDeco(),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                const SizedBox(height: 6),
                Text(p.items.map(refLabel).join(' · '), style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.7)),
              ]),
            ),
          ),
        _h2('ملاحظاتي'),
        Container(
          width: double.infinity, padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('عندك ${arNum(notes)} ملاحظة مصنفة تحت «$t».', style: TextStyle(fontSize: 14, height: 1.8, color: AsfarPalette.text)),
            const SizedBox(height: 10),
            PcBtn('اعرضها في الملاحظات', widget.onOpenNotes == null ? null : () => widget.onOpenNotes!(t)),
          ]),
        ),
      ];

  Future<void> _edit(String t) async {
    final res = await showDialog<String>(
      context: context,
      builder: (c) => _ConceptEditor(topic: t, anchors: anchors, texts: texts, hasCustom: hasCustom),
    );
    if (res == 'saved' || res == 'reset') await _loadDetail(t);
  }
}

class _ConceptEditor extends StatefulWidget {
  final String topic;
  final List<Ref> anchors;
  final List<(String, String)> texts;
  final bool hasCustom;
  const _ConceptEditor({required this.topic, required this.anchors, required this.texts, required this.hasCustom});
  @override
  State<_ConceptEditor> createState() => _ConceptEditorState();
}

class _ConceptEditorState extends State<_ConceptEditor> {
  late final items = TextEditingController(text: widget.anchors.map(refEditorText).join('\n'));
  late final txt = TextEditingController(text: widget.texts.map((x) => '${x.$1} | ${x.$2}').join('\n'));
  String error = '';

  Widget _label(String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(t, style: TextStyle(fontSize: 13, color: AsfarPalette.text)));

  Future<void> _save() async {
    final parsed = [for (final l in items.text.split(RegExp(r'\n+')).map((s) => s.trim()).where((s) => s.isNotEmpty)) (l, parseRef(l))];
    final bad = [for (final p in parsed) if (p.$2 == null) p.$1];
    if (bad.isNotEmpty) return setState(() => error = 'تعذّر الفهم: ${bad.join('، ')}');
    final texts = <(String, String)>[];
    for (final l in txt.text.split(RegExp(r'\n+')).map((s) => s.trim()).where((s) => s.isNotEmpty)) {
      final k = l.indexOf('|');
      texts.add(((k < 0 ? (l.length > 40 ? l.substring(0, 40) : l) : l.substring(0, k)).trim(), (k < 0 ? l : l.substring(k + 1)).trim()));
    }
    final nav = Navigator.of(context);
    await ParallelsStore.saveConcept(widget.topic, [for (final p in parsed) p.$2!], texts);
    nav.pop('saved');
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: AsfarPalette.card,
        insetPadding: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: AsfarPalette.border)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('تعديل «${widget.topic}»', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            _label('الشواهد (النصوص المحورية)، كل شاهد في سطر'),
            TextField(controller: items, minLines: 5, maxLines: 10, style: TextStyle(color: AsfarPalette.text, fontSize: 14), decoration: pcInput('')),
            Padding(padding: EdgeInsets.only(top: 8), child: Text('أمثلة: «تك 1:1-5»، «البقرة 255»، «sefaria: Mishnah Sanhedrin 4:5».', style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.7))),
            _label('نصوصي، كل نص في سطر بصيغة: العنوان | النص'),
            TextField(controller: txt, minLines: 4, maxLines: 10, style: TextStyle(color: AsfarPalette.text, fontSize: 14), decoration: pcInput('')),
            SizedBox(height: 22, child: Text(error, style: const TextStyle(color: Color(0xFFD14343), fontSize: 13))),
            Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
              if (widget.hasCustom)
                PcBtn('استرجاع الأصل', () async {
                  final nav = Navigator.of(context);
                  await ParallelsStore.resetConcept(widget.topic);
                  nav.pop('reset');
                }),
              PcBtn('إلغاء', () => Navigator.pop(context)),
              PcBtn('حفظ', _save, accent: true),
            ]),
          ]),
        ),
      );
}
