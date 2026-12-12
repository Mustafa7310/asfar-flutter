import 'dart:convert';
import 'drawer.dart';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/nav_target.dart';
import '../core/notify.dart';
import '../core/theme.dart';
import '../data/downloader.dart';
import '../data/hadith_store.dart';
import '../data/riwayat.g.dart';
import '../data/translation_store.dart';
import 'analysis.dart';
import 'church.dart';
import 'dl_qtafsir.dart';
import 'dl_ui.dart';
import 'qiraat_table.dart';
import 'dl_translations.dart';
import 'jewish.dart';
import 'btafsir.dart';
import 'packs_tab.dart';
import 'audio_tab.dart';

const downloadTabs = ['القراءات', 'السنة النبوية', 'تفاسير القرآن الكريم', 'الترجمات', 'التقليد الكنسي', 'تفاسير الكتاب المقدس', 'التقليد اليهودي', 'التحليل اللغوي', 'الإضافات', 'الصوت'];

/// The ten qaris of the page's القراءات tab, in order, each with its two rawis.
/// A null key marks a riwaya with no full text (the page's faded card).
const _qGroups = <(String, List<(String, String?)>)>[
  ('نافع المدني', [('قالون', 'qalun'), ('ورش', 'warsh')]),
  ('ابن كثير المكي', [('البزي', 'bazzi'), ('قنبل', 'qunbul')]),
  ('أبو عمرو البصري', [('الدوري', 'duri'), ('السوسي', 'susi')]),
  ('ابن عامر الشامي', [('هشام', null), ('ابن ذكوان', null)]),
  ('عاصم الكوفي', [('شعبة', 'shubah'), ('حفص', 'hafs')]),
  ('حمزة الكوفي', [('خلف', null), ('خلاد', null)]),
  ('الكسائي الكوفي', [('أبو الحارث', null), ('الدوري', null)]),
  ('أبو جعفر المدني', [('ابن وردان', null), ('ابن جماز', null)]),
  ('يعقوب البصري', [('رويس', null), ('روح', null)]),
  ('خلف العاشر', [('إسحاق', null), ('إدريس', null)]),
];

/// Card title like the page: the qari without its trailing nisba (المدني/المكي/البصري/الشامي/الكوفي).
String rawiTitle(String name, String qari) {
  var q = qari;
  for (final suf in const [' المدني', ' المكي', ' البصري', ' الشامي', ' الكوفي']) {
    if (q.endsWith(suf)) {
      q = q.substring(0, q.length - suf.length);
      break;
    }
  }
  return 'رواية $name عن $q';
}

class DownloadsScreen extends StatefulWidget {
  final void Function(String page)? onGo;
  const DownloadsScreen({super.key, this.onGo});
  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  int tab = NavTarget.downloadsTab ?? 0;

  final dl = Downloader();
  final qBusy = <String>{};
  final qDone = <String>{};
  final qMsg = <String, String>{};

  @override
  void initState() {
    super.initState();
    NavTarget.downloadsTab = null; // one-shot
    TranslationStore.downloadedIds().then((ids) { if (mounted) DrawerCounts.setDownloads(qDone.length + ids.length); }).catchError((_) {});
    for (final r in riwayat) {
      dl.exists('riwaya_${r.key}.nested.json.gz').then((e) {
        if (e && mounted) setState(() { qDone.add(r.key); TranslationStore.downloadedIds().then((ids) => DrawerCounts.setDownloads(qDone.length + ids.length)).catchError((_) {}); });
      }).catchError((_) {}); // no path_provider in widget tests
    }
  }

  Future<void> _get(Riwaya r) async {
    setState(() { qBusy.add(r.key); qMsg[r.key] = 'جارٍ تنزيل النص…'; });
    final nid = 100 + riwayat.indexOf(r);
    final ntitle = 'رواية ${r.name}';
    await Notify.init();
    var lastPct = -1;
    try {
      final base = 'https://raw.githubusercontent.com/quran-ws/quran-text/$riwayaCommit/data/';
      // Same paths as the page: mushaf/<key>.nested.json.gz (SHA-256 on the gz) and fonts/<font> (own SHA-256).
      await dl.fetch('${base}mushaf/${r.key}.nested.json.gz', 'riwaya_${r.key}.nested.json.gz', sha: r.sha, onProgress: (f) {
        final pct = (f * 100).round();
        if (pct != lastPct) {
          lastPct = pct;
          if (mounted) setState(() => qMsg[r.key] = 'جارٍ تنزيل النص… $pct٪');
          if (pct % 5 == 0) Notify.downloadProgress(nid, ntitle, f);
        }
      });
      if (r.font.isNotEmpty) {
        if (mounted) setState(() => qMsg[r.key] = 'جارٍ تنزيل الخط…');
        await dl.fetch('${base}fonts/${r.font}', r.font, sha: r.fontSha);
      }
      Notify.downloadDone(nid, ntitle);
      if (mounted) setState(() { qBusy.remove(r.key); qDone.add(r.key); qMsg[r.key] = 'تم التنزيل والتحقق (${r.ayat} آية)'; });
    } catch (e) {
      Notify.downloadFailed(nid, ntitle);
      if (mounted) setState(() { qBusy.remove(r.key); qMsg[r.key] = 'تعذر التنزيل: ${dlErrorText(e)}'; });
    }
  }

  /// The page's quranpedia path for Qunbul (0.11.0): one gzipped dump of all 114 surahs,
  /// ayah-count verified, and the bundled font (same bytes the page embeds, SHA-256 checked).
  Future<void> _getQunbul(Riwaya r) async {
    const nid = 199;
    const ntitle = 'رواية قنبل';
    setState(() { qBusy.add(r.key); qMsg[r.key] = 'جارٍ تنزيل النص…'; });
    await Notify.init();
    try {
      final resp = await http.get(Uri.parse('https://quranpedia.net/dumps/mushafs-8.json.gz')).timeout(const Duration(seconds: 90));
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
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
      if (mounted) setState(() => qMsg[r.key] = 'جارٍ تنزيل الخط…');
      final gz = gzip.encode(utf8.encode(jsonEncode({'surahs': surahs})));
      final dir = await getApplicationSupportDirectory();
      await File('${dir.path}/downloads/riwaya_qunbul.nested.json.gz').writeAsBytes(gz);
      final fb = await rootBundle.load('assets/fonts/qunbul.ttf');
      final fbytes = fb.buffer.asUint8List();
      final h = await Sha256().hash(fbytes);
      if (h.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join() != r.fontSha) throw Exception('فشل التحقق من بصمة الخط');
      await File('${dir.path}/downloads/qunbul_font.ttf').writeAsBytes(fbytes);
      Notify.downloadDone(nid, ntitle);
      if (mounted) setState(() { qBusy.remove(r.key); qDone.add(r.key); qMsg[r.key] = 'تم التنزيل والتحقق (${r.ayat} آية)'; });
    } catch (e) {
      Notify.downloadFailed(nid, ntitle);
      if (mounted) {
        setState(() { qBusy.remove(r.key); qMsg[r.key] = 'تعذر التنزيل: ${dlErrorText(e)}'; });
      }
    }
  }

  Future<void> _delRiwaya(Riwaya r) async {
    await dl.delete('riwaya_${r.key}.nested.json.gz');
    if (r.font.isNotEmpty) await dl.delete(r.font);
    if (r.key == 'qunbul') await dl.delete('qunbul_font.ttf');
    if (mounted) setState(() { qDone.remove(r.key); qMsg[r.key] = 'تم الحذف'; });
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      // The page's tab bar: 52 high, padding 8/16, stays pinned while the list scrolls under it.
      Container(
        height: 52,
        color: AsfarPalette.bg,
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: downloadTabs.length,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) => GestureDetector(
            onTap: () => setState(() => tab = i),
            child: IntrinsicWidth(child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: tab == i ? AsfarPalette.text : null,
                borderRadius: BorderRadius.circular(999),
                border: tab == i ? null : Border.all(color: AsfarPalette.border),
              ),
              child: Text(downloadTabs[i], style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: tab == i ? AsfarPalette.bg : AsfarPalette.muted)),
            )),
          ),
        ),
      ),
      Expanded(
        child: ListView(padding: EdgeInsets.zero, children: [
          if (tab == 0)
            DlColumn(_readings())
          else if (tab == 1)
            DlColumn(_hadith())
          else if (tab == 2)
            const QTafsirDownloadsTab()
          else if (tab == 3)
            const TranslationsDownloadsTab()
          else if (tab == 4)
            const ChurchDownloadsTab()
          else if (tab == 5)
            const BTafsirDownloadsTab()
          else if (tab == 6)
            const JewishDownloadsTab()
          else if (tab == 7)
            const AnalysisTab()
          else if (tab == 8)
            const PacksTab()
          else if (tab == 9)
            const AudioTab(),
        ]),
      ),
    ]);
  }

  // ----- القراءات -----

  Widget _rCard(Riwaya r) {
    final busy = qBusy.contains(r.key);
    final isDone = qDone.contains(r.key);
    final msg = qMsg[r.key] ?? '';
    final mb = ((r.bytes + r.fontBytes) / 1048576).toStringAsFixed(1);
    return DlCard(
      title: [TextSpan(text: rawiTitle(r.name, r.qari))],
      lines: [
        dlLine('${r.ayat} آية بترقيمها الخاص · نحو $mb ميغابايت مع الخط'),
        if (msg.isNotEmpty) dlLine(msg),
      ],
      actions: [
        if (isDone) ...[
          DlBtn('قراءة', accent: true, onTap: () { NavTarget.riwayaKey = r.key; widget.onGo?.call('quran'); }),
          DlBtn('حذف', onTap: () => _delRiwaya(r)),
        ] else
          DlBtn(busy ? '…' : 'تنزيل', accent: true, icon: !busy, onTap: busy ? null : () => r.sha.isEmpty ? _getQunbul(r) : _get(r)),
      ],
    );
  }

  /// The bundled Hafs card: description plus the accent badge stretched over the card width.
  Widget _hafsCard() => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: dlCardDeco(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
           Text('رواية حفص عن عاصم', style: TextStyle(fontSize: 15, height: 1.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 3),
          dlLine('الرواية المدمجة في التطبيق'),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            margin: const EdgeInsetsDirectional.only(start: 4),
            decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(50)),
            child:  Text('مدمجة', style: TextStyle(fontSize: 12.5, height: 1.65, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
          ),
        ]),
      );

  Widget _qGroup(String qari, List<(String, String?)> rawis) {
    final cards = <Widget>[
      for (final w in rawis)
        if (w.$2 == 'hafs')
          _hafsCard()
        else if (w.$2 == null)
          DlUnavailable(rawiTitle(w.$1, qari), 'لا يوجد نص كامل بترخيص واضح')
        else
          _rCard(riwayat.firstWhere((e) => e.key == w.$2, orElse: () => riwayat.first)),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(qari, style:  TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, height: 1.4, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      ),
      const SizedBox(height: 16),
      for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(height: 8), cards[i]],
    ]);
  }

  List<Widget> _readings() => [
        DlIntro('القراءات العشر', [
          dlBadges([
            dlBadge('20 رواية'),
            dlBadge('متاحة: ${qDone.length + 1}', accent: true),
            dlBadge('قابلة للتنزيل: 7'),
          ]),
          dlPara('الروايات الست تُنزَّل اختياريًا مع خطها، ولكل رواية ترقيمها المطبوع. الباقي غير متوفر كنص كامل، لكن «جدول فروق القراءات» أدناه يغطي الروايات العشرين. المصادر والتراخيص في القائمة الجانبية ← التراخيص والمصادر.'),
        ], topGap: 16.6, firstGap: 16.6),
        for (final g in _qGroups) _qGroup(g.$1, g.$2),
        const QiraatDownloadCard(),
      ];

  // ----- السنة النبوية -----

  final hHave = <String>{};
  final hBusy = <String>{};
  final hOpen = <String>{};
  String hMsg = '';
  bool hInit = false;

  Future<void> _getHadith(HadithBook b) async {
    setState(() { hBusy.add(b.id); hMsg = 'تنزيل ${b.name}...'; });
    final nid = 200 + hadithBooks.indexOf(b);
    await Notify.init();
    var last = -1;
    try {
      await HadithStore.download(b, onProgress: (f) {
        final pct = (f * 100).round();
        if (pct != last) {
          last = pct;
          if (mounted) setState(() => hMsg = 'تنزيل ${b.name}... $pct٪');
          if (pct % 5 == 0) Notify.downloadProgress(nid, b.name, f);
        }
      });
      Notify.downloadDone(nid, b.name);
      if (mounted) setState(() { hBusy.remove(b.id); hHave.add(b.id); hMsg = 'تم تنزيل ${b.name} وفحص سلامته'; });
    } catch (e) {
      Notify.downloadFailed(nid, b.name);
      if (mounted) setState(() { hBusy.remove(b.id); hMsg = 'تعذر التنزيل: ${dlErrorText(e)}'; });
    }
  }

  Future<void> _delHadith(HadithBook b) async {
    await HadithStore.delete(b);
    if (mounted) setState(() { hHave.remove(b.id); hMsg = 'تم الحذف'; });
  }

  Widget _hCard(HadithBook b) {
    final have = hHave.contains(b.id);
    final busy = hBusy.contains(b.id);
    return DlCard(
      title: [TextSpan(text: b.name), dlTagSpan(hadithGroup(b))],
      lines: [
        dlLine('المؤلف: ${hadithAuthors[b.id]}'),
        dlLine('الحجم التقريبي: ${hadithSizes[b.id]} · ${have ? 'محفوظ على الجهاز' : 'غير محفوظ'}'),
      ],
      actions: [
        if (have) ...[
          DlBtn('فتح', onTap: () => widget.onGo?.call('sunna')),
          DlBtn('حذف', onTap: () => _delHadith(b)),
        ] else
          DlBtn(busy ? 'جارٍ التنزيل...' : 'تنزيل', accent: true, icon: !busy, onTap: busy ? null : () => _getHadith(b)),
      ],
    );
  }

  List<Widget> _hadith() {
    if (!hInit) {
      hInit = true;
      for (final b in hadithBooks) {
        HadithStore.has(b).then((e) { if (e && mounted) setState(() => hHave.add(b.id)); });
      }
    }
    final groups = <String, List<HadithBook>>{};
    for (final b in hadithBooks) { groups.putIfAbsent(hadithGroup(b), () => []).add(b); }
    return [
      DlIntro('تنزيلات السنة النبوية', [
        dlBadges([
          dlBadge('كتب متاحة: ${hadithBooks.length} من ${hadithBooks.length}'),
          dlBadge('تم تنزيلها: ${hHave.length}', accent: true),
        ]),
        dlPara('يُحفظ الكتاب على الجهاز ويُقرأ دون اتصال. المصادر والتراخيص في القائمة الجانبية ← التراخيص والمصادر.'),
        Text(hMsg, style:  TextStyle(fontSize: 12, height: 1.65, color: AsfarPalette.muted)),
      ]),
      for (final g in groups.entries)
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DlGroupHead(
            title: g.key,
            count: '${g.value.length} كتاب',
            open: hOpen.contains(g.key),
            chevron: false,
            onToggle: () => setState(() { if (!hOpen.remove(g.key)) hOpen.add(g.key); }),
          ),
          if (hOpen.contains(g.key)) DlGroupBody([for (final b in g.value) _hCard(b)]),
        ]),
    ];
  }
}
