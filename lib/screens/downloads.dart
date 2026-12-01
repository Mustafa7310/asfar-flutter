import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/notify.dart';
import '../core/theme.dart';
import '../data/downloader.dart';
import '../data/hadith_store.dart';
import '../data/quran_repo.dart' show arabicDigits;
import '../data/riwayat.g.dart';
import 'analysis.dart';
import 'church.dart';
import 'dl_qtafsir.dart';
import 'dl_translations.dart';
import 'jewish.dart';
import 'btafsir.dart';
import 'home.dart' show svgIcon;

const downloadTabs = ['القراءات', 'السنة النبوية', 'تفاسير القرآن الكريم', 'الترجمات', 'التقليد الكنسي', 'تفاسير الكتاب المقدس', 'التقليد اليهودي', 'التحليل اللغوي'];

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});
  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  int tab = 0;
  final dl = Downloader();
  final progress = <String, double>{};
  final done = <String>{};
  final failed = <String, String>{};

  @override
  void initState() {
    super.initState();
    for (final r in riwayat) {
      dl.exists('riwaya_${r.key}.nested.json.gz').then((e) {
        if (e && mounted) setState(() => done.add(r.key));
      });
    }
  }

  Future<void> _get(Riwaya r) async {
    setState(() { progress[r.key] = 0; failed.remove(r.key); });
    final nid = 100 + riwayat.indexOf(r);
    final ntitle = 'رواية ${r.name}';
    await Notify.init();
    var lastPct = -1;
    try {
      final base = 'https://raw.githubusercontent.com/quran-ws/quran-text/$riwayaCommit/data/';
      // Same paths as the page: mushaf/<key>.nested.json.gz (SHA-256 on the gz) and fonts/<font> (own SHA-256).
      await dl.fetch('${base}mushaf/${r.key}.nested.json.gz', 'riwaya_${r.key}.nested.json.gz', sha: r.sha, onProgress: (f) {
        setState(() => progress[r.key] = f);
        final pct = (f * 100).round();
        if (pct != lastPct && pct % 5 == 0) { lastPct = pct; Notify.downloadProgress(nid, ntitle, f); }
      });
      if (r.font.isNotEmpty) {
        await dl.fetch('${base}fonts/${r.font}', r.font, sha: r.fontSha);
      }
      Notify.downloadDone(nid, ntitle);
      if (mounted) setState(() { progress.remove(r.key); done.add(r.key); });
    } catch (e) {
      Notify.downloadFailed(nid, ntitle);
      if (mounted) setState(() { progress.remove(r.key); failed[r.key] = 'تعذر التنزيل. تحقق من الاتصال وأعد المحاولة.'; });
    }
  }

  /// The page's quranpedia path for Qunbul (0.11.0): one gzipped dump of all 114 surahs,
  /// ayah-count verified, and the bundled font (same bytes the page embeds, SHA-256 checked).
  Future<void> _getQunbul(Riwaya r) async {
    const nid = 199;
    const ntitle = 'رواية قنبل';
    setState(() { progress[r.key] = 0; failed.remove(r.key); });
    await Notify.init();
    try {
      final resp = await http.get(Uri.parse('https://quranpedia.net/dumps/mushafs-8.json.gz')).timeout(const Duration(seconds: 90));
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      setState(() => progress[r.key] = .5);
      final j = jsonDecode(utf8.decode(gzip.decode(resp.bodyBytes)));
      final su = j['data']?['surahs'];
      if (su is! List || su.length != 114) throw Exception('بنية الملف غير متوقعة، لم يُحفظ شيء');
      var total = 0;
      final surahs = <String, dynamic>{};
      for (var i = 0; i < 114; i++) {
        final s = su[i] as Map;
        final ayahs = <String, dynamic>{};
        for (final y in (s['ayahs'] as List)) {
          ayahs['${y['number']}'] = {'words': [{'text': '${y['text']}'}]};
          total++;
        }
        surahs['${i + 1}'] = {'name_ar': '${s['name']}'.replaceFirst('سورة ', ''), 'ayahs': ayahs};
      }
      if (total != r.ayat) throw Exception('عدد الآيات $total لا يطابق المتوقع ${r.ayat}، لم يُحفظ شيء');
      final gz = gzip.encode(utf8.encode(jsonEncode({'surahs': surahs})));
      final dir = await getApplicationSupportDirectory();
      await File('${dir.path}/downloads/riwaya_qunbul.nested.json.gz').writeAsBytes(gz);
      final fb = await rootBundle.load('assets/fonts/qunbul.ttf');
      final fbytes = fb.buffer.asUint8List();
      final h = await Sha256().hash(fbytes);
      if (h.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join() != r.fontSha) throw Exception('فشل التحقق من بصمة الخط');
      await File('${dir.path}/downloads/qunbul_font.ttf').writeAsBytes(fbytes);
      Notify.downloadDone(nid, ntitle);
      if (mounted) setState(() { progress.remove(r.key); done.add(r.key); });
    } catch (e) {
      Notify.downloadFailed(nid, ntitle);
      if (mounted) {
        final m = '$e';
        setState(() { progress.remove(r.key); failed[r.key] = m.contains('بصمة') || m.contains('يطابق') || m.contains('بنية') ? m : 'تعذر التنزيل. تحقق من الاتصال وأعد المحاولة.'; });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(0, 18, 0, 20), children: [
      SizedBox(
        height: 32,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: downloadTabs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) => GestureDetector(
            onTap: () => setState(() => tab = i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tab == i ? AsfarPalette.text : null,
                borderRadius: BorderRadius.circular(999),
                border: tab == i ? null : Border.all(color: AsfarPalette.border),
              ),
              child: Text(downloadTabs[i], style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tab == i ? AsfarPalette.bg : AsfarPalette.muted)),
            ),
          ),
        ),
      ),
      const SizedBox(height: 20),
      if (tab == 0) ..._readings() else if (tab == 1) ..._hadith() else if (tab == 2) const QTafsirDownloadsTab() else if (tab == 3) const TranslationsDownloadsTab() else if (tab == 4) const ChurchDownloadsTab() else if (tab == 5) const BTafsirDownloadsTab() else if (tab == 6) const JewishDownloadsTab() else if (tab == 7) const AnalysisTab() else Padding(padding: const EdgeInsets.all(24), child: Text('هذا القسم قيد البناء.', style: const TextStyle(color: AsfarPalette.muted))),
    ]);
  }

  final hHave = <String>{};
  final hProg = <String, double>{};
  final hFail = <String>{};
  bool hInit = false;

  List<Widget> _hadith() {
    if (!hInit) {
      hInit = true;
      for (final b in hadithBooks) {
        HadithStore.has(b).then((e) { if (e && mounted) setState(() => hHave.add(b.id)); });
      }
    }
    return [
      for (final b in hadithBooks)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8), padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 6),
            const Text('نص عربي · يُفحص بـ SHA-256 · fawazahmed0/hadith-api', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            const SizedBox(height: 12),
            if (hFail.contains(b.id)) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('تعذر التنزيل. تحقق من الاتصال وأعد المحاولة.', style: TextStyle(fontSize: 12.5, color: Color(0xFFEF4444)))),
            if (hProg[b.id] != null)
              Row(children: [
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: hProg[b.id], minHeight: 8, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset))),
                const SizedBox(width: 10),
                Text('${arabicDigits(((hProg[b.id] ?? 0) * 100).round())}٪', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
              ])
            else if (hHave.contains(b.id))
              const Text('تم التنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent))
            else
              GestureDetector(
                onTap: () async {
                  setState(() { hProg[b.id] = 0; hFail.remove(b.id); });
                  final nid = 200 + hadithBooks.indexOf(b);
                  await Notify.init();
                  var last = -1;
                  try {
                    await HadithStore.download(b, onProgress: (f) {
                      setState(() => hProg[b.id] = f);
                      final pct = (f * 100).round();
                      if (pct != last && pct % 5 == 0) { last = pct; Notify.downloadProgress(nid, b.name, f); }
                    });
                    Notify.downloadDone(nid, b.name);
                    if (mounted) setState(() { hProg.remove(b.id); hHave.add(b.id); });
                  } catch (_) {
                    Notify.downloadFailed(nid, b.name);
                    if (mounted) setState(() { hProg.remove(b.id); hFail.add(b.id); });
                  }
                },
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
        ),
    ];
  }

  List<Widget> _readings() {
    final groups = <String, List<Riwaya>>{};
    const order = ['qalun', 'warsh', 'bazzi', 'qunbul', 'duri', 'susi', 'shubah'];
    final sorted = [...riwayat]..sort((a, b) => order.indexOf(a.key).compareTo(order.indexOf(b.key)));
    for (final r in sorted) { groups.putIfAbsent(r.qari, () => []).add(r); }
    return [
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('القراءات العشر', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 19, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            _chip('20 رواية', AsfarPalette.muted, AsfarPalette.inset),
            _chip('متاحة: ${done.length + 1}', AsfarPalette.accent, AsfarPalette.accent.withValues(alpha: .12)),
            _chip('قابلة للتنزيل: ${riwayat.length - done.length}', AsfarPalette.muted, AsfarPalette.inset),
          ]),
          const SizedBox(height: 10),
          const Text('الروايات الست تُنزَّل اختياريًا مع خطها، ولكل رواية ترقيمها المطبوع. الباقي غير متوفر كنص كامل، لكن «جدول فروق القراءات» أدناه يغطي الروايات العشرين.',
              style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
        ]),
      ),
      for (final g in groups.entries) ...[
        Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 8), child: Text(g.key, style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
        for (final r in g.value) _card(r),
      ],
    ];
  }

  Widget _chip(String t, Color c, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c)),
      );

  Widget _card(Riwaya r) {
    final p = progress[r.key];
    final mb = ((r.bytes + r.fontBytes) / 1048576).toStringAsFixed(1);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('رواية ${r.name} عن ${r.qari.split(' ').first == 'أبو' ? 'أبو عمرو' : r.qari.split(' ').sublist(0, r.qari.split(' ').length - 1).join(' ')}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        Text('${r.ayat} آية بترقيمها الخاص · نحو $mb ميغابايت مع الخط', style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        const SizedBox(height: 12),
        if (failed[r.key] != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(failed[r.key]!, style: const TextStyle(fontSize: 12.5, color: Color(0xFFEF4444)))),
        if (p != null)
          Row(children: [
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: p, minHeight: 8, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset))),
            const SizedBox(width: 10),
            Text('${arabicDigits((p * 100).round())}٪', style: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
          ])
        else if (r.sha.isEmpty)
          const Text('مصدر هذه الرواية (quranpedia) قيد الإضافة', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))
        else if (done.contains(r.key))
          const Text('تم التنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent))
        else
          GestureDetector(
            onTap: () => _get(r),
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
}
