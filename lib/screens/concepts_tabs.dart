import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/log.dart';
import '../data/concepts_pack.dart';
import '../data/refs.dart';

/// قسم المفاهيم بتبويباته الثلاثة: الإسلام، المسيحية، اليهودية.
/// البيانات من حزمة `assets/concepts.json`، وكل شاهد يُقرأ نصه من مصادر التطبيق.
class ConceptsTabs extends StatefulWidget {
  /// زر اختياري للعودة إلى قائمة الموضوعات القديمة (النصوص والمواضع والملاحظات).
  final VoidCallback? onOpenTopics;
  const ConceptsTabs({super.key, this.onOpenTopics});
  @override
  State<ConceptsTabs> createState() => _ConceptsTabsState();
}

class _ConceptsTabsState extends State<ConceptsTabs> {
  ConceptsPack? pack;
  String religion = 'islam';
  String query = '';
  String? error;

  @override
  void initState() {
    super.initState();
    _loadPack();
  }

  /// تحميل حزمة المفاهيم: رسالة عربية قصيرة عند الفشل (بلا نص خطأ خام) وزر إعادة.
  Future<void> _loadPack() async {
    setState(() => error = null);
    try {
      final p = await ConceptsPack.load();
      if (mounted) setState(() => pack = p);
    } catch (e) {
      quietCatch(e);
      if (mounted) setState(() => error = 'تعذر تحميل حزمة المفاهيم. تحقق من الاتصال ثم أعد المحاولة.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pack;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Row(children: [
          Expanded(child: Text('المفاهيم بحسب الدين', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
          if (widget.onOpenTopics != null)
            GestureDetector(
              onTap: widget.onOpenTopics,
              child: Text('الموضوعات والخط الزمني', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: Row(children: [
          for (final r in ConceptsPack.religions) ...[
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => religion = r),
                child: Container(
                  height: 38, alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: religion == r ? AsfarPalette.accent : AsfarPalette.inset,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(ConceptsPack.religionNames[r] ?? r,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: religion == r ? AsfarPalette.onAccent : AsfarPalette.text)),
                ),
              ),
            ),
            if (r != ConceptsPack.religions.last) const SizedBox(width: 8),
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: TextField(
          style: TextStyle(fontSize: 13.5, color: AsfarPalette.text),
          decoration: InputDecoration(
            hintText: 'ابحث في المفاهيم والشواهد…',
            hintStyle: TextStyle(fontSize: 13, color: AsfarPalette.muted),
            isDense: true, filled: true, fillColor: AsfarPalette.inset,
            prefixIcon: Icon(Icons.search, size: 18, color: AsfarPalette.muted),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
          ),
          onChanged: (t) => setState(() => query = t),
        ),
      ),
      if (p != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text(
              '${p.concepts.length} مفهومًا في ${p.byCategory(p.concepts).length} بابًا · '
              '${ConceptsPack.religions.map((r) => '${ConceptsPack.religionNames[r]} ${p.of(r).length}').join(' · ')}',
              style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
        ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(children: [
            Expanded(child: Text(error!, style: TextStyle(color: AsfarPalette.muted))),
            GestureDetector(
              onTap: () => _loadPack(),
              child: Text('إعادة المحاولة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accentText, decoration: TextDecoration.underline)),
            ),
          ]),
        ),
      if (p == null && error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      if (p != null)
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            children: [
              // البحث في تاب دين واحد كان يعطي فراغًا مضلِّلًا لو النتيجة في تاب آخر:
              // نقول للمستخدم أين وُجدت وبنقرة ينتقل إليها.
              if (query.trim().isNotEmpty && _hitsIn(p, religion).isEmpty) _elsewhere(p),
              for (final entry in p.byCategory(_hitsIn(p, religion)).entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: Text(entry.key, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
                ),
                for (final c in entry.value) _card(c),
              ],
              if (p.dropped.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('أُسقط عند التحقق (بلا مصدر أو مرجع غير مفهوم):', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                for (final d in p.dropped) Text('• $d', style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
              ],
            ],
          ),
        ),
    ]);
  }

  /// نتائج البحث الحالية داخل تاب الدين المفتوح.
  List<ReligionConcept> _hitsIn(ConceptsPack p, String rel) =>
      p.search(query).where((c) => c.religion == rel).toList();

  /// «لا نتائج» ليست نهاية الكلام: نذكر أين وُجدت النتائج في الأديان الأخرى،
  /// وبنقرة على الدين ينتقل التاب إليه.
  Widget _elsewhere(ConceptsPack p) {
    final all = p.search(query);
    final others = <String, int>{};
    for (final c in all) {
      if (c.religion == religion) continue;
      others[c.religion] = (others[c.religion] ?? 0) + 1;
    }
    final mineName = ConceptsPack.religionNames[religion] ?? religion;
    if (others.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 10),
        child: Text('لا نتائج لـ«$query» في $mineName ولا في بقية الأديان.',
            style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('لا نتائج لـ«$query» في $mineName. وُجدت في:',
            style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final e in others.entries)
            GestureDetector(
              onTap: () => setState(() => religion = e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border)),
                child: Text('${ConceptsPack.religionNames[e.key] ?? e.key} · ${e.value}',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
              ),
            ),
        ]),
      ]),
    );
  }

  Widget _card(ReligionConcept c) => GestureDetector(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ConceptPage(concept: c, pack: pack))),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(c.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
              if (c.status != 'solid')
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text(ConceptsPack.statusNames[c.status] ?? 'قيد الإكمال',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                ),
            ]),
            const SizedBox(height: 6),
            Text(c.summary, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 8),
            if (c.evidences.isNotEmpty || c.views.isNotEmpty)
              Text('شواهد ${c.evidences.length} · آراء ${c.views.length}${c.refutations.isEmpty ? '' : ' · نصوص تبطله ${c.refutations.length}'}',
                  style: TextStyle(fontSize: 11.5, color: AsfarPalette.accentText)),
          ]),
        ),
      );
}

/// صفحة المفهوم بالترتيب المطلوب: نبذة، ثم الشواهد، ثم آراء المذاهب، ثم النصوص التي تبطل.
class ConceptPage extends StatelessWidget {
  final ReligionConcept concept;
  final ConceptsPack? pack;
  const ConceptPage({super.key, required this.concept, this.pack});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          title: Text(concept.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          iconTheme: IconThemeData(color: AsfarPalette.text),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          if (concept.status != 'solid')
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
              child: Text('هذا المفهوم مسجَّل في خريطة المفاهيم، ولم تُكتب شواهده وآراؤه بعد.',
                  style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
            ),
          _section('نبذة'),
          _para(concept.summary),
          if (concept.evidences.isNotEmpty) _section('الشواهد من مصادر القراءة'),
          for (final e in concept.evidences) EvidenceTile(e, pack: pack),
          if (concept.views.isNotEmpty) _section('آراء المذاهب والفرق'),
          for (final v in concept.views) ...[
            _ViewTile(v),
            if (v.parsedRef != null)
              Padding(
                padding: const EdgeInsets.only(right: 10, bottom: 4),
                child: EvidenceTile(ConceptEvidence(v.sourceRef, note: 'نص مصدر الرأي المذكور أعلاه', parsed: v.parsedRef), pack: pack),
              ),
          ],
          if ((pack?.relatedOf(concept) ?? const <ReligionConcept>[]).isNotEmpty) ...[
            _section('مفاهيم ذات صلة'),
            for (final r in pack!.relatedOf(concept))
              GestureDetector(
                onTap: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => ConceptPage(concept: r, pack: pack))),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AsfarPalette.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AsfarPalette.border)),
                  child: Row(children: [
                    Icon(Icons.link, size: 16, color: AsfarPalette.accentText),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(r.title,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                    ),
                    Text(r.category, style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
                    Icon(Icons.chevron_left, size: 16, color: AsfarPalette.muted),
                  ]),
                ),
              ),
          ],
          if (concept.refutations.isNotEmpty) ...[
            _section('نصوص تُبطل هذا المفهوم'),
            for (final e in concept.refutations) EvidenceTile(e, pack: pack),
          ],
          const SizedBox(height: 14),
          Text('كل نص هنا يُقرأ من مصادر التطبيق نفسها عند العرض، والمراجع المعلّمة «يحتاج تحققًا» لم تُراجع صفحتها بعد.',
              style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted)),
        ]),
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
      );

  Widget _para(String t) => Text(t, style: TextStyle(fontSize: 13.5, height: 1.9, color: AsfarPalette.text));
}

class EvidenceTile extends StatefulWidget {
  final ConceptEvidence e;
  /// الحزمة لفهرس الشواهد: توافقات وردود. تمريرها يفعّل الوسوم؛ وغيابها
  /// (كما في نافذة الروابط نفسها) يعرض النص بلا وسوم متداخلة.
  final ConceptsPack? pack;
  const EvidenceTile(this.e, {super.key, this.pack});
  @override
  State<EvidenceTile> createState() => _EvidenceTileState();
}

class _EvidenceTileState extends State<EvidenceTile> {
  RefText? text;
  String? err;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = widget.e.parsed;
    if (r == null) return;
    setState(() => busy = true);
    try {
      final t = await loadRefText(r);
      if (mounted) setState(() => text = t);
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
    if (mounted) setState(() => busy = false);
  }

  List<WitnessLink> get _concord => widget.pack?.concordOf(widget.e.ref) ?? const [];
  List<WitnessLink> get _refutes => widget.pack?.refutesOf(widget.e.ref) ?? const [];

  /// وسوم الشاهد: «من متوافقات الوحي» للتوافق، و«صححه القرآن» أو «صححته
  /// الأحاديث» للردّ. كل وسم يفتح نافذة بالنصوص المقابلة من المصادر.
  List<Widget> get _badges {
    final out = <Widget>[];
    if (_concord.isNotEmpty) {
      out.add(_chip('من متوافقات الوحي', _concord.any((l) => !l.verified), () => _openLinks(concord: true)));
    }
    if (_refutes.isNotEmpty) {
      final byQuran = _refutes.any((l) => l.isQuran);
      out.add(_chip(byQuran ? 'صححه القرآن' : 'صححته الأحاديث',
          _refutes.any((l) => !l.verified), () => _openLinks(concord: false)));
    }
    return out;
  }

  Widget _chip(String text, bool needsCheck, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: AsfarPalette.accent.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AsfarPalette.accent.withValues(alpha: .45)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(needsCheck ? Icons.help_outline : Icons.link, size: 13, color: AsfarPalette.accentText),
            const SizedBox(width: 5),
            Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
            if (needsCheck) ...[
              const SizedBox(width: 6),
              Text('يحتاج تحققًا', style: TextStyle(fontSize: 9.5, color: AsfarPalette.muted)),
            ],
          ]),
        ),
      );

  void _openLinks({required bool concord}) {
    final pack = widget.pack;
    if (pack == null) return;
    final list = concord ? _concord : _refutes;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AsfarPalette.bg,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: .72,
          minChildSize: .4,
          maxChildSize: .95,
          builder: (_, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            children: [
              Row(children: [
                Expanded(
                  child: Text(concord ? 'من متوافقات الوحي' : 'نصوص تتعارض معه وتردّ عليه',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                ),
                GestureDetector(onTap: () => Navigator.pop(context), child: Icon(Icons.close, size: 20, color: AsfarPalette.muted)),
              ]),
              const SizedBox(height: 4),
              Text('الشاهد: ${widget.e.parsed?.label ?? widget.e.ref}',
                  style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
              const SizedBox(height: 12),
              for (final l in list) _peer(pack, l, concord),
              const SizedBox(height: 8),
              Text('كل نص هنا يُقرأ من مصادر التطبيق نفسها. والوسم المعلَّم «يحتاج تحققًا» لم تُراجع صفحته بعد.',
                  style: TextStyle(fontSize: 11, height: 1.7, color: AsfarPalette.muted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _peer(ConceptsPack pack, WitnessLink l, bool concord) {
    final ref = l.other(widget.e.ref);
    final parsed = concord ? (ref == l.a ? l.pa : l.pb) : l.pb;
    final concept = pack.conceptOfRef(ref);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(parsed?.label ?? ref,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
          ),
          if (concept != null)
            Text('${ConceptsPack.religionNames[concept.religion] ?? ''} · ${concept.title}',
                style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
        ]),
        if (l.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l.note, style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted))),
        if (!l.verified)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('يحتاج تحققًا', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
          ),
        const SizedBox(height: 6),
        EvidenceTile(ConceptEvidence(ref, note: '', parsed: parsed)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(widget.e.parsed?.label ?? widget.e.ref, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText))),
            if (text != null) Text(text!.source, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
          ]),
          if (widget.e.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(widget.e.note, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted))),
          if (_badges.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 6, runSpacing: 6, children: _badges)),
          const SizedBox(height: 6),
          if (busy) Text('جارٍ قراءة النص…', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
          if (err != null) Text(err!, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
          if (text != null && text!.lines.any((l) => l.lang == 'en' || l.lang == 'he'))
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 4),
              child: Text('هذا المصدر يُعرض بلغته الأصلية ومعها ترجمة إنجليزية كما في Sefaria؛ لا ترجمة عربية له بعد.',
                  style: TextStyle(fontSize: 11, height: 1.6, color: AsfarPalette.muted)),
            ),
          if (text != null)
            for (final l in text!.lines) Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text('${l.n}. ${l.text}', style: TextStyle(fontSize: 13.5, height: 1.9, color: AsfarPalette.text)),
            ),
        ]),
      );
}

class _ViewTile extends StatelessWidget {
  final ConceptView v;
  const _ViewTile(this.v);
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(v.holder, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
            if (v.status != 'solid' && v.status != 'adopted')
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Text('يحتاج تحققًا', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
              ),
            if (v.status == 'adopted')
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .15), borderRadius: BorderRadius.circular(999)),
                child: Text('المعتمد', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
              ),
          ]),
          const SizedBox(height: 5),
          Text(v.position, style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.text)),
          const SizedBox(height: 5),
          Text('المصدر: ${v.source}', style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
        ]),
      );
}
