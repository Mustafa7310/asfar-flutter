import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/qiraat_store.dart';
import '../data/quran_repo.dart' show arabicDigits;

const _label = 'جدول فروق القراءات وليس نصاً كاملاً';

/// بطاقة التنزيل في تبويب القراءات (تطابق p96 card).
class QiraatDownloadCard extends StatefulWidget {
  const QiraatDownloadCard({super.key});
  @override
  State<QiraatDownloadCard> createState() => _QiraatDownloadCardState();
}

class _QiraatDownloadCardState extends State<QiraatDownloadCard> {
  QiraatData? data;
  String msg = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    QiraatStore.load().then((d) { if (mounted) setState(() => data = d); });
  }

  Future<void> _dl() async {
    setState(() { busy = true; msg = 'جارٍ التنزيل…'; });
    try {
      final d = await QiraatStore.download();
      if (!mounted) return;
      setState(() { data = d; msg = 'تم التنزيل والتحقق (${d.ayat} آية، ${d.words} كلمة)'; });
    } catch (e) {
      if (mounted) setState(() => msg = 'تعذر التنزيل: ${e.toString().replaceFirst('Exception: ', '')}');
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _btn(String t, VoidCallback? f, {bool accent = false}) => GestureDetector(
        onTap: f,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
          decoration: BoxDecoration(color: accent ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: accent ? Colors.white : AsfarPalette.text)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('جدول فروق القراءات (للروايات العشرين)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        const Text('$_label. يعرض لكل آية الكلمات المختلف فيها وصيغ القراءة ومن يقرأ بها، ويمكن تصفيته حسب الراوي. المصدر: الموسوعة القرآنية quranpedia.net، حجم التنزيل نحو 1 ميجا.',
            style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
        if (d != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('محمّل: نسخة ${d.version} (${d.ayat} آية، ${d.words} كلمة)', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
        if (msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(msg, style: const TextStyle(fontSize: 12.5, color: AsfarPalette.text))),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (d != null) ...[
            _btn('فتح الجدول', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => QiraatTableScreen(data: d))), accent: true),
            _btn('حذف', () async { await QiraatStore.delete(); if (mounted) setState(() { data = null; msg = ''; }); }),
          ] else
            _btn('تنزيل الجدول', busy ? null : _dl, accent: true),
        ]),
      ]),
    );
  }
}

class QiraatTableScreen extends StatefulWidget {
  final QiraatData data;
  const QiraatTableScreen({super.key, required this.data});
  @override
  State<QiraatTableScreen> createState() => _QiraatTableScreenState();
}

class _QiraatTableScreenState extends State<QiraatTableScreen> {
  int s = 1, a = 1;
  String who = '0';
  late final TextEditingController sc = TextEditingController(text: '1'), ac = TextEditingController(text: '1');

  void _go(int ns, int na) {
    setState(() { s = ns.clamp(1, 114); a = na < 1 ? 1 : na; sc.text = '$s'; ac.text = '$a'; });
  }

  Widget _small(String t, VoidCallback f) => Expanded(
        child: GestureDetector(
          onTap: f,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
            child: Text(t, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          ),
        ),
      );

  Widget _num(TextEditingController c, String hint) => Expanded(
        child: TextField(
          controller: c,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AsfarPalette.text),
          decoration: InputDecoration(hintText: hint, filled: true, fillColor: AsfarPalette.inset, border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final ids = d.rawis.keys.toList()..sort((x, y) => d.rawis[x]!.compareTo(d.rawis[y]!));
    final rec = d.at(s, a);
    final cards = <Widget>[];
    if (rec != null) {
      for (final w in rec) {
        final vs = w.variants.where((v) => who == '0' || v.rawiIds.map((i) => '$i').contains(who)).toList();
        if (vs.isEmpty) continue;
        cards.add(Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(w.word, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            for (final v in vs)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.only(top: 8),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: AsfarPalette.border))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(v.text, style: const TextStyle(fontSize: 16, color: AsfarPalette.text)),
                  const SizedBox(height: 4),
                  Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final i in v.rawiIds)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                        decoration: BoxDecoration(
                          color: '$i' == who ? AsfarPalette.accent : Colors.transparent,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: '$i' == who ? Colors.transparent : AsfarPalette.border),
                        ),
                        child: Text(d.rawis['$i'] ?? '', style: TextStyle(fontSize: 11.5, color: '$i' == who ? Colors.white : AsfarPalette.muted)),
                      ),
                  ]),
                ]),
              ),
          ]),
        ));
      }
    }
    final empty = rec == null ? 'لا توجد فروق مسجلة لهذه الآية في هذا الملف.' : (cards.isEmpty ? 'لا توجد فروق مسجلة لهذا الراوي في هذه الآية في هذا الملف.' : null);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 80), children: [
            Align(alignment: AlignmentDirectional.centerStart, child: GestureDetector(onTap: () => Navigator.of(context).pop(), child: const Padding(padding: EdgeInsets.all(8), child: Text('← اختيار المصدر', style: TextStyle(color: AsfarPalette.text, fontWeight: FontWeight.w700))))),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('فروق القراءات، سورة ${arabicDigits(s)} آية ${arabicDigits(a)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                const SizedBox(height: 6),
                const Text('$_label. هذه الفروق كما وردت في المصدر، وليست نص الرواية كاملاً. للتحقق راجع مصحف الرواية المطبوع.', style: TextStyle(fontSize: 12.5, height: 1.8, color: AsfarPalette.muted)),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: who,
                  dropdownColor: AsfarPalette.card,
                  decoration: InputDecoration(filled: true, fillColor: AsfarPalette.inset, border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none)),
                  items: [
                    const DropdownMenuItem(value: '0', child: Text('كل الرواة', style: TextStyle(color: AsfarPalette.text))),
                    for (final i in ids) DropdownMenuItem(value: i, child: Text(d.rawis[i]!, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AsfarPalette.text))),
                  ],
                  onChanged: (v) => setState(() => who = v ?? '0'),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  _num(sc, 'السورة'),
                  const SizedBox(width: 8),
                  _num(ac, 'الآية'),
                  const SizedBox(width: 8),
                  _small('اذهب', () => _go(int.tryParse(sc.text) ?? s, int.tryParse(ac.text) ?? a)),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  _small('الآية السابقة', () { if (a > 1) { _go(s, a - 1); } else if (s > 1) { _go(s - 1, 1); } }),
                  const SizedBox(width: 8),
                  _small('الآية التالية', () => _go(s, a + 1)),
                ]),
              ]),
            ),
            if (empty != null)
              Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)), child: Text(empty, style: const TextStyle(color: AsfarPalette.text)))
            else
              ...cards,
          ]),
        ),
      ),
    );
  }
}
