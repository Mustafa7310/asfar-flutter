import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/bolls_repo.dart';
import '../data/lexical.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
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
                  child: Container(
                    height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                    child: Text('إغلاق', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                  ),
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
                  for (final r in rows)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(r.$1.name, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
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
