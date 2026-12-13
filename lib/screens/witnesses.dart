import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/bolls_repo.dart';
import '../data/lexical.dart';
import '../data/refs.dart';
import '../data/witness_quotes.g.dart';
import '../data/ms_index.dart';
import '../data/packs.dart';

/// الشواهد النصية لآية (لوحة p84 في الموقع): نصوص النسخ الأصلية للآية نفسها،
/// مع تمييز كلمات اليوناني المختلفة بين الشهود (diffGreek في الموقع).
class WitnessesScreen extends StatefulWidget {
  final int bookIdx; // 0-based؛ >= 39 عهد جديد
  final String osis, bookName;
  final int chapter, verse;
  const WitnessesScreen({super.key, required this.bookIdx, required this.osis, required this.bookName, required this.chapter, required this.verse});

  @override
  State<WitnessesScreen> createState() => _WitnessesScreenState();
}

class _Witness {
  final String id, name, lang;
  final bool helloao;
  const _Witness(this.id, this.name, this.lang, {this.helloao = true});
}

class _WitnessesScreenState extends State<WitnessesScreen> {
  // القوائم كما في الموقع (NT_W / OT_W).
  static const _nt = [
    _Witness('grc_tis', 'تشندورف (يوناني)', 'grc'),
    _Witness('grc_byz', 'النص البيزنطي (يوناني)', 'grc'),
    _Witness('grc_gtr', 'النص المستلم (يوناني)', 'grc'),
    _Witness('lat_clv', 'الفولجاتا (كليمنتين 1598)', 'lat'),
  ];
  static const _ot = [
    _Witness('HBOMAS', 'النص الماسوري (العبري)', 'heb', helloao: false),
    _Witness('grc_bre', 'السبعينية (برنتون، يوناني)', 'grc'),
    _Witness('lat_clv', 'الفولجاتا (كليمنتين 1598)', 'lat'),
  ];

  bool loading = true;
  String? error;
  List<(_Witness, String)> rows = [];

  /// قراءات المخطوطات من فهرس CNTR للآية نفسها (إن كانت الحزمة مثبتة).
  List<MsReading> msReadings = const [];
  bool msBusy = false;
  String? msError;

  @override
  void initState() {
    super.initState();
    _load();
    _loadMs();
  }

  Future<void> _loadMs() async {
    final pack = PackStore.instance.msPack;
    if (pack == null) return;
    setState(() => msBusy = true);
    final ok = await MsIndex.instance.ensureLoaded(pack);
    if (!mounted) return;
    setState(() {
      msBusy = false;
      if (!ok) {
        msError = MsIndex.instance.error ?? 'تعذر تحميل فهرس المخطوطات.';
      } else {
        msReadings = MsIndex.instance.forVerse(widget.bookIdx + 1, widget.chapter, widget.verse);
      }
    });
  }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      final ws = widget.bookIdx >= 39 ? _nt : _ot;
      final out = <(_Witness, String)>[];
      await Future.wait(ws.map((w) async {
        try {
          final m = w.helloao
              ? await BibleRepo().chapter(w.id, widget.osis, widget.chapter)
              : await BollsRepo().chapter(w.id, widget.bookIdx + 1, widget.chapter);
          out.add((w, m[widget.verse] ?? ''));
        } catch (_) {
          out.add((w, ''));
        }
      }));
      out.sort((a, b) => ws.indexOf(a.$1).compareTo(ws.indexOf(b.$1)));
      if (mounted) setState(() { rows = out; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = '$e'; loading = false; });
    }
  }

  /// diffGreek: الكلمة تُميّز إن غاب نظيرها عن أي شاهد يوناني آخر.
  List<InlineSpan> _greekSpans(String text, List<String> others) {
    final otherSets = [for (final o in others) LexicalService.tokens(o).map((m) => LexicalService.norm(m[0]!)).toSet()];
    final spans = <InlineSpan>[];
    final base = TextStyle(fontSize: 15, height: 1.9, color: AsfarPalette.text);
    final mark = base.copyWith(color: AsfarPalette.accent, fontWeight: FontWeight.w700);
    final toks = LexicalService.tokens(text);
    var pos = 0;
    for (final m in toks) {
      if (m.start > pos) spans.add(TextSpan(text: text.substring(pos, m.start), style: base));
      final n = LexicalService.norm(m[0]!);
      final diff = otherSets.isNotEmpty && otherSets.any((s) => !s.contains(n));
      spans.add(TextSpan(text: m[0], style: diff ? mark : base));
      pos = m.end;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos), style: base));
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final greekTexts = [for (final r in rows) if (r.$1.lang == 'grc' && r.$2.isNotEmpty) r.$2];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: IntrinsicWidth(child: Container(
                    height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: Text('إغلاق', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                  )),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const QuoteIndexScreen())),
                  child: IntrinsicWidth(child: Container(
                    height: 36, padding: const EdgeInsets.symmetric(horizontal: 12), alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: Text('اقتباسات العهد القديم في الجديد', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                  )),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('الشواهد النصية · ${widget.bookName} ${widget.chapter}:${widget.verse}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
              ]),
            ),
            if (loading) Expanded(child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
            if (!loading && error != null) Expanded(child: Center(child: Text('تعذر الجلب: $error', style: TextStyle(color: AsfarPalette.muted)))),
            if (!loading && error == null)
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                  if (msBusy)
                    Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('جارٍ تحميل فهرس المخطوطات…', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
                  if (!msBusy && msError != null)
                    Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(msError!, style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
                  if (msReadings.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.accent)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('قراءات المخطوطات (CNTR) · ${msReadings.length} قراءة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
                        const SizedBox(height: 8),
                        for (final r in msReadings.take(8)) ...[
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: SelectableText(r.text, style: TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.text)),
                          ),
                          const SizedBox(height: 2),
                          Text('الشهود: ${r.witnesses.take(12).join('، ')}${r.witnesses.length > 12 ? ' وآخرون (${r.witnesses.length})' : ''}',
                              style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
                          const SizedBox(height: 10),
                        ],
                        Text('المصدر: نسخ CNTR الإلكترونية (Alan Bunning) — CC BY-SA 4.0. الفهرس المشتق تحت الرخصة نفسها.',
                            style: TextStyle(fontSize: 10.5, height: 1.6, color: AsfarPalette.muted)),
                      ]),
                    ),
                  for (final r in rows)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.$1.name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                        const SizedBox(height: 6),
                        if (r.$2.isEmpty)
                          Text('تعذر الجلب', style: TextStyle(fontSize: 13, color: AsfarPalette.muted))
                        else
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: SizedBox(
                              width: double.infinity,
                              child: r.$1.lang == 'grc'
                                  ? Text.rich(TextSpan(children: _greekSpans(r.$2, greekTexts)), textAlign: TextAlign.left)
                                  : Text(r.$2, style: TextStyle(fontSize: 15, height: 1.9, color: AsfarPalette.text)),
                            ),
                          ),
                      ]),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}


int _bookOf(String code) => p84Codes.indexOf(code) + 1; // 1..66

String _qLabel(String code, int ch, int v) => refLabel(Ref('bible', b: _bookOf(code), ch: ch, v1: v));

/// فهرس «اقتباسات العهد القديم في العهد الجديد» (قائمة p84 في الموقع، 29 اقتباسًا).
class QuoteIndexScreen extends StatelessWidget {
  const QuoteIndexScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: IntrinsicWidth(child: Container(
                    height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: Text('إغلاق', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                  )),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('اقتباسات العهد القديم في العهد الجديد', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                for (var i = 0; i < p84Quotes.length; i++)
                  GestureDetector(
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuoteScreen(index: i))),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
                      child: Text('${_qLabel(p84Quotes[i].$1, p84Quotes[i].$2, p84Quotes[i].$3)} ← ${_qLabel(p84Quotes[i].$4, p84Quotes[i].$5, p84Quotes[i].$6)} · ${p84Quotes[i].$7}', style: TextStyle(fontSize: 14, color: AsfarPalette.text, height: 1.6)),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// بطاقة اقتباس واحدة: العهد الجديد (تشندورف) + الماسوري + السبعينية (برنتون)، كما في p84.
class QuoteScreen extends StatefulWidget {
  final int index;
  const QuoteScreen({super.key, required this.index});

  @override
  State<QuoteScreen> createState() => _QuoteScreenState();
}

class _QuoteScreenState extends State<QuoteScreen> {
  String nt = '', mt = '', lxx = '';
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final q = p84Quotes[widget.index];
    Future<String> get(Future<Map<int, String>> f, int v) async {
      try {
        return (await f)[v] ?? '';
      } catch (_) {
        return '';
      }
    }

    final r = await Future.wait([
      get(BibleRepo().chapter('grc_tis', q.$1, q.$2), q.$3),
      get(BollsRepo().chapter('HBOMAS', _bookOf(q.$4), q.$5), q.$6),
      get(BibleRepo().chapter('grc_bre', q.$4, q.$5), q.$6),
    ]);
    if (mounted) {
      setState(() {
        nt = r[0];
        mt = r[1];
        lxx = r[2];
        loading = false;
      });
    }
  }

  Widget _card(String title, String sub, String txt, {bool heb = false}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
          const SizedBox(height: 6),
          Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
              width: double.infinity,
              child: Text(txt.isEmpty ? '—' : txt, textAlign: TextAlign.left, style: TextStyle(fontSize: 15, height: 1.9, color: AsfarPalette.text, fontFamily: heb ? 'AsfarHebrew' : null)),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final q = p84Quotes[widget.index];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: IntrinsicWidth(child: Container(
                    height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: Text('إغلاق', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                  )),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('${_qLabel(q.$1, q.$2, q.$3)} ← ${_qLabel(q.$4, q.$5, q.$6)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
              ]),
            ),
            if (loading) Expanded(child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
            if (!loading)
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                  _card('العهد الجديد (تشندورف)', _qLabel(q.$1, q.$2, q.$3), nt),
                  _card('الماسوري', _qLabel(q.$4, q.$5, q.$6), mt, heb: true),
                  _card('السبعينية (برنتون)', '${_qLabel(q.$4, q.$5, q.$6)} (قد يختلف الترقيم)', lxx),
                  Text('القائمة مرجعية منتقاة يدويًا. النصوص كما في المصادر دون حكم على أي صيغة اقتبس منها الكاتب. بعض الاقتباسات تقتبس المعنى لا اللفظ.', style: TextStyle(fontSize: 11, color: AsfarPalette.muted, height: 1.7)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
