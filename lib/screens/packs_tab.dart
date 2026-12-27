import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/log.dart';
import '../core/ocr.dart';
import '../core/file_names.dart';
import '../core/theme.dart';
import '../data/packs.dart';
import '../data/waraqa.dart';
import 'dl_ui.dart';
import 'home.dart' show svgIcon;

/// أسماء المسارات كما في شاشة العبد (مفاتيح abdTracks في abd.dart).
const packTrackLabels = <String, String>{
  'general': 'المسار العام',
  'analysis': 'التحليل الكامل',
  'discussion': 'النقاش السريع',
  'variants': 'تحليل القراءات والمخطوطات',
  'compare': 'الموازنة القرآنية',
  'canon': 'تاريخ القانون الكنسي',
  'sources': 'مصادر لزيادة الإطلاع',
  'roots': 'التشريح الجذري والسامي',
};

/// تبويب «الإضافات»: متجر حزم تعليمات على نمط متجر النماذج — بحث، تصنيفات،
/// كروت بأيقونة واسم ووصف وناشر، وقائمة مرتّبة مرقّمة، وصفحة تفاصيل، وقسم للمثبّت.
class PacksTab extends StatefulWidget {
  const PacksTab({super.key});
  @override
  State<PacksTab> createState() => _PacksTabState();
}

class _PacksTabState extends State<PacksTab> {
  final store = PackStore.instance;
  final search = TextEditingController();
  bool busy = false;
  String? msg;
  List<PackCatalogEntry> catalog = const [];
  String? catalogErr;
  bool catalogTried = false;
  int tab = 0;
  int shown = 6;

  static const tabs = ['أفضل الاختيارات', 'مميزة', 'الرائجة', 'بقلم أسفار', 'الإضافات', 'المثبتة'];

  @override
  void initState() {
    super.initState();
    store.ensureLoaded().then((_) {
      if (!mounted) return;
      setState(() {});
      _refreshCatalog();
    }).catchError((_) {});
    search.addListener(() { if (mounted) setState(() {}); });
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _say(String s) => setState(() => msg = s);

  /// نسبة تنزيل كل إضافة (٠..١) وهي تُثبَّت، لتُعرض داخل بطاقتها نفسها.
  final _prog = <String, double>{};

  bool _installed(String id) => store.packs.any((p) => p.id == id);

  Future<void> _refreshCatalog() async {
    if (busy) return;
    setState(() { busy = true; catalogErr = null; });
    final r = await fetchPackCatalog();
    if (!mounted) return;
    setState(() { catalog = r.entries; catalogErr = r.error; catalogTried = true; busy = false; });
  }

  Future<void> _install(AbdPack p) async {
    final err = await store.install(p);
    if (!mounted) return;
    setState(() {});
    _say(err ?? 'ثُبّتت «${p.title}».');
  }

  Future<void> _installFromCatalog(PackCatalogEntry e) async {
    setState(() { busy = true; _prog[e.id] = 0; });
    final (p, err) = await fetchPackFromUrl(e.url);
    if (!mounted) return;
    setState(() => busy = false);
    if (p == null) {
      if (mounted) setState(() => _prog.remove(e.id));
      return _say('تعذر تثبيت «${e.title}»: $err');
    }
    final pack = e.merge(p);
    await _install(pack);
    if (mounted && pack.kind != 'ocr') setState(() => _prog.remove(e.id));
    // إضافة قراءة النصوص الممسوحة: محرك ورقة ونماذجه تُنزَّل معها لا مع التطبيق.
    if (pack.kind == 'ocr') {
      if (!mounted) return;
      setState(() => busy = true);
      try {
        await WaraqaInstall.install(
          onStage: (stage) {
            if (mounted) setState(() => msg = stage);
          },
          onProgress: (f) {
            if (mounted) setState(() => _prog[e.id] = f.clamp(0.0, 1.0));
          },
        );
      } catch (err) {
        if (mounted) _say('ثُبّتت الإضافة، لكن تعذر تنزيل محرك ورقة: $err');
      } finally {
        if (mounted) setState(() { busy = false; _prog.remove(e.id); });
      }
    }
  }

  Future<void> _remove(AbdPack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('حذف «${p.title}»؟', style: TextStyle(fontSize: 16, color: AsfarPalette.text)),
        content: Text('هتتشال الحزمة وتعليماتها من الجهاز. لو كانت في نسخة احتياطية قديمة ترجع مع الاستيراد.',
            style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text('حذف', style: TextStyle(color: AsfarPalette.accentText))),
        ],
      ),
    );
    if (ok != true) return;
    await store.remove(p.id);
    if (p.kind == 'ocr') await WaraqaInstall.remove();
    if (mounted) setState(() => msg = 'حُذفت «${p.title}».');
  }

  Future<void> _export(AbdPack p) async {
    try {
      final d = await getTemporaryDirectory();
      final f = File('${d.path}/${p.id}.asfar-pack.json');
      await f.writeAsString(p.exportText());
      await Share.shareXFiles([XFile(f.path, name: safeFileName('${p.id}.asfar-pack.json', path: f.path, mime: 'application/json'))], text: 'حزمة تعليمات لأسفار: ${p.title}');
      if (mounted) _say('جاهزة للمشاركة كملف JSON.');
    } catch (e) {
      quietCatch(e);
      if (mounted) _say('تعذر تصدير الحزمة.');
    }
  }

  Future<void> _importPaste() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('استيراد حزمة', style: TextStyle(fontSize: 16, color: AsfarPalette.text)),
        content: SizedBox(
          width: 520,
          child: TextField(controller: c, maxLines: 10, style: const TextStyle(fontSize: 12, height: 1.6), decoration: const InputDecoration(hintText: 'الصق JSON الحزمة هنا')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('استيراد')),
        ],
      ),
    );
    if (text == null || text.trim().isEmpty) return;
    final r = parsePack(text.trim());
    if (r.pack == null) return _say('الحزمة مرفوضة: ${r.error}');
    await _install(r.pack!);
  }

  Future<void> _importFile() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
      final f = res?.files.single;
      if (f == null) return;
      final text = f.bytes != null ? String.fromCharCodes(f.bytes!) : await File(f.path!).readAsString();
      final r = parsePack(text);
      if (r.pack == null) return _say('الحزمة مرفوضة: ${r.error}');
      await _install(r.pack!);
    } catch (e) {
      quietCatch(e);
      if (mounted) _say('تعذر قراءة الملف.');
    }
  }

  Future<void> _edit([AbdPack? p]) async {
    final made = await showDialog<AbdPack>(context: context, builder: (d) => _PackEditor(pack: p));
    if (made == null) return;
    await _install(made);
  }

  // ------------------------------------------------------------------ بيانات المتجر

  /// الحزم المعروضة في المتجر: من الكَاتَالُوج، ومعها المثبّتة غير الموجودة فيه.
  List<AbdPack> get _storeItems {
    final out = <AbdPack>[];
    final seen = <String>{};
    for (final e in catalog) {
      final local = store.packs.where((p) => p.id == e.id).firstOrNull;
      final p = local ??
          AbdPack(id: e.id, title: e.title, instructions: '', summary: e.summary, version: e.version, minApp: e.minApp, tracks: e.tracks, author: e.author, icon: e.icon, featured: e.featured, curated: e.curated, rank: e.rank, kind: e.kind, category: e.category);
      if (local != null) {
        if (p.icon.isEmpty) p.icon = e.icon;
        if (p.author.isEmpty) p.author = e.author;
      }
      seen.add(p.id);
      out.add(p);
    }
    for (final p in store.packs) {
      if (!seen.contains(p.id)) out.add(p);
    }
    return out;
  }

  List<AbdPack> _filtered(List<AbdPack> items) {
    final q = search.text.trim();
    if (q.isEmpty) return items;
    final n = q.toLowerCase();
    return [
      for (final p in items)
        if (p.title.toLowerCase().contains(n) || p.summary.toLowerCase().contains(n) || p.author.toLowerCase().contains(n) || p.id.contains(n)) p
    ];
  }

  List<AbdPack> get _featured => _filtered(_storeItems.where((p) => p.featured || p.curated).toList());
  List<AbdPack> get _curated => _filtered(_storeItems.where((p) => p.curated).toList());
  List<AbdPack> get _ranked => _filtered(_storeItems)..sort((a, b) => a.rank.compareTo(b.rank));
  List<AbdPack> get _ours => _filtered(_storeItems.where((p) => p.author.trim() == 'أسفار').toList());
  List<AbdPack> get _installedList => _filtered(store.packs);

  // ------------------------------------------------------------------ الواجهة

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _searchBar(),
      const SizedBox(height: 10),
      _tabsRow(),
      if (msg != null) ...[const SizedBox(height: 10), DlCard(title: const [TextSpan(text: 'الحالة')], lines: [dlLine(msg!)])],
      if (busy) ...[const SizedBox(height: 10), dlProgress(null)],
      const SizedBox(height: 14),
      if (search.text.trim().isNotEmpty) _searchResults() else _body(),
      const SizedBox(height: 24),
    ]);
  }

  Widget _searchBar() => Container(
        height: 44,
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(22), border: Border.all(color: AsfarPalette.border)),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(children: [
          Icon(Icons.search, size: 20, color: AsfarPalette.muted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: search,
              style: TextStyle(fontSize: 14, color: AsfarPalette.text),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                hintText: 'ابحث في الإضافات',
                hintStyle: TextStyle(fontSize: 14, color: AsfarPalette.muted),
              ),
            ),
          ),
          if (search.text.isNotEmpty)
            GestureDetector(onTap: () => search.clear(), child: Icon(Icons.close, size: 18, color: AsfarPalette.muted)),
        ]),
      );

  Widget _tabsRow() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (var i = 0; i < tabs.length; i++) ...[
            GestureDetector(
              onTap: () => setState(() { tab = i; shown = 6; }),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: tab == i ? AsfarPalette.card : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: tab == i ? AsfarPalette.border : Colors.transparent),
                ),
                child: Text(tabs[i], style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tab == i ? AsfarPalette.text : AsfarPalette.muted)),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ]),
      );

  /// الإضافات: وظيفة واحدة لكل إضافة، وتُفتح في محادثة خاصة بها.
  Widget _addonsTab() {
    // تصنيفان: إضافات التطبيق (قدرات وبيانات تغيّر عمل التطبيق نفسه) وإضافات
    // العبد العبراني (مساعدات وظيفة واحدة تتكلم معاها في محادثة خاصة).
    // إضافات المخطوطات (CNTR وحزمها) كانت من عملي لا من طلبه، فأمر بإزالتها من القائمة.
    final items = _filtered(_storeItems
        .where((p) =>
            (p.kind == 'addon' && p.category.trim() != 'المخطوطات') || p.kind == 'ocr')
        .toList());
    // المثبّتة أولًا في كل قسم: «الإضافات المحملة تنتقل لأعلى».
    int first(AbdPack a, AbdPack b) {
      final ai = _installed(a.id) ? 0 : 1, bi = _installed(b.id) ? 0 : 1;
      if (ai != bi) return ai - bi;
      return a.title.compareTo(b.title);
    }
    final app = ([for (final p in items) if (p.kind != 'addon') p]..sort(first));
    final assistants = ([for (final p in items) if (p.kind == 'addon') p]..sort(first));
    final installedNow = ([for (final p in store.packs) if (p.kind == 'addon' || p.kind == 'ocr') p]..sort((a, b) => a.title.compareTo(b.title)));
    if (!catalogTried && items.isEmpty) {
      return DlCard(
        title: const [TextSpan(text: 'الإضافات')],
        lines: [dlLine('جارٍ تحديث المتجر… إذا لم يتوفر إنترنت، يمكنك استيراد إضافة من ملف أو إنشاء واحدة بنفسك.')],
        actions: [DlBtn('حدّث المتجر', accent: true, onTap: _refreshCatalog)],
      );
    }
    final groups = <String, List<AbdPack>>{};
    for (final p in assistants) {
      groups.putIfAbsent(p.category.trim().isEmpty ? 'إضافات أخرى' : p.category.trim(), () => []).add(p);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head('الإضافات', 'قسمان: إضافات تضاف للتطبيق نفسه، وإضافات للعبد العبراني'),
      if (installedNow.isNotEmpty) ...[
        _groupHead('المثبّتة عندك', 'ما نُزّل على هذا الجهاز، في الأعلى دائمًا.', installedNow.length),
        for (final p in installedNow) _storeCard(p),
        const SizedBox(height: 14),
      ],
      _groupHead('إضافات التطبيق', 'قدرات وبيانات تعمل داخل التطبيق نفسه: قراءة الصور الممسوحة، وفهرس شواهد المخطوطات.', app.length),
      if (app.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('لا توجد إضافات تطبيق متاحة في المتجر الآن.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        )
      else ...[
        // إضافات التطبيق مقسّمة بتصنيفها، فيعرف المستخدم تبعية كل إضافة.
        for (final g in _byCategory(app).entries) ...[
          if (_byCategory(app).length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Text(g.key, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
          for (final p in g.value) _storeCard(p),
        ],
      ],
      const SizedBox(height: 14),
      _groupHead('إضافات العبد العبراني', 'مساعدات متخصصة، لكل واحدة محادثة خاصة بها في سجل المحادثات.', assistants.length),
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text('إجابات الإضافات من النموذج أو من فهرس، فراجع كل نتيجة بنفسك قبل الاعتماد عليها.', style: TextStyle(fontSize: 11, height: 1.5, color: AsfarPalette.muted)),
      ),
      if (assistants.isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text('لا توجد إضافات في المتجر. يمكنك إنشاء واحدة بصورة واسم وتعليمات.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        )
      else
        for (final g in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: Row(children: [
              Text(g.key, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(width: 6),
              Text('${g.value.length}', style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
            ]),
          ),
          for (final p in g.value) _storeCard(p),
        ],
      const SizedBox(height: 6),
      DlBtn('إضافة جديدة', accent: true, onTap: () => _edit()),
    ]);
  }

  /// عنوان تصنيف داخل تبويب الإضافات، بخطّ فاصل تحته وعدد.
  /// تجميع قائمة إضافات بتصنيفها، والتصنيف الفارغ يُسمّى «إضافات أخرى».
  Map<String, List<AbdPack>> _byCategory(List<AbdPack> list) {
    final out = <String, List<AbdPack>>{};
    for (final p in list) {
      final k = p.category.trim().isEmpty ? 'إضافات أخرى' : p.category.trim();
      out.putIfAbsent(k, () => []).add(p);
    }
    return out;
  }

  Widget _groupHead(String title, String sub, int n) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
            if (n > 0) Text('$n', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
          ]),
          const SizedBox(height: 3),
          Text(sub, style: TextStyle(fontSize: 11.5, height: 1.5, color: AsfarPalette.muted)),
        ]),
      );

  Widget _head(String title, String sub) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          const SizedBox(height: 2),
          Text(sub, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        ]),
      );

  Widget _body() {
    if (tab == 5) return _installedTab();
    if (tab == 4) return _addonsTab();
    final items = switch (tab) { 0 => _featured, 1 => _curated, 2 => _ranked, _ => _ours };
    if (!catalogTried) {
      return DlCard(
        title: const [TextSpan(text: 'المتجر')],
        lines: [dlLine('جارٍ تحديث المتجر… إذا لم يتوفر إنترنت، يمكنك استيراد حزمة من نص أو من ملف.')],
        actions: [DlBtn('حدّث المتجر', accent: true, onTap: _refreshCatalog)],
      );
    }
    if (items.isEmpty) {
      return DlCard(
        title: const [TextSpan(text: 'لا توجد حزم في هذا التصنيف')],
        lines: [
          dlLine(catalogErr ?? 'إذا لم يكن المتجر منشورًا بعد، يمكنك استيراد حزمة من نص أو من ملف، أو إنشاء حزمة جديدة.'),
        ],
        actions: [
          DlBtn('حدّث المتجر', onTap: _refreshCatalog),
          DlBtn('استيراد من نص', onTap: _importPaste),
        ],
      );
    }
    if (tab == 2) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _head('الرائجة', 'الحزم بترتيب المتجر'),
        for (var i = 0; i < items.length && i < shown; i++) _rankRow(i + 1, items[i]),
        if (items.length > shown) _more(items.length - shown, () => setState(() => shown += 6)),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head(tab == 0 ? 'مميزة' : (tab == 1 ? 'مميزة' : 'بقلم أسفار'), tab == 0 ? 'حزم مختارة لهذا الأسبوع' : (tab == 1 ? 'حزم منتقاة' : 'حزم كتبناها كبداية تراجعها وتعدّلها')),
      for (final p in items) _storeCard(p),
    ]);
  }

  Widget _more(int left, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: GestureDetector(
          onTap: f,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            alignment: Alignment.center,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('عرض المزيد', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              const SizedBox(width: 6),
              Icon(Icons.keyboard_arrow_down, size: 20, color: AsfarPalette.text),
            ]),
          ),
        ),
      );

  Widget _searchResults() {
    final hits = _filtered(_storeItems);
    if (hits.isEmpty) return DlCard(title: const [TextSpan(text: 'لا توجد نتائج')], lines: [dlLine('جرّب كلمة أخرى من الاسم أو الوصف أو اسم الناشر.')]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head('نتائج البحث', '${hits.length} حزمة'),
      for (final p in hits) _storeCard(p),
    ]);
  }

  /// كارت المتجر: الأيقونة على اليمين والاسم والوصف والناشر.
  Widget _storeCard(AbdPack p) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: GestureDetector(
          onTap: () => _openSheet(p),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: dlCardDeco(),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                  if (p.summary.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(p.summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
                  ],
                  const SizedBox(height: 6),
                  Row(children: [
                    Flexible(
                      child: Text('بقلم ${p.author.isEmpty ? 'مستخدم' : p.author}',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
                    ),
                    const SizedBox(width: 8),
                    _catChip(p),
                  ]),
                  if (_prog.containsKey(p.id)) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: (_prog[p.id] ?? 0) <= 0 ? null : _prog[p.id],
                        minHeight: 6,
                        backgroundColor: AsfarPalette.inset,
                        valueColor: AlwaysStoppedAnimation<Color>(AsfarPalette.accent),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                        (_prog[p.id] ?? 0) <= 0
                            ? 'جارٍ التنزيل…'
                            : 'جارٍ التنزيل ${((_prog[p.id] ?? 0) * 100).round()}٪',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                  ],
                ]),
              ),
              const SizedBox(width: 12),
              // سجل محرك القراءة: زر صغير في بطاقة إضافة OCR نفسها، فيصل
              // السجل بضغطة من مكان الإضافة لا من إعدادات مخفية.
              if (p.kind == 'ocr' && _installed(p.id)) ...[
                GestureDetector(
                  onTap: () async {
                    try {
                      await shareOcrLog();
                    } catch (_) {
                      if (mounted) _say('تعذر فتح المشاركة على هذا الجهاز.');
                    }
                  },
                  child: Container(
                    width: 34, height: 34, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                    child: Icon(Icons.ios_share, size: 17, color: AsfarPalette.text),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              _iconTile(p),
            ]),
          ),
        ),
      );

  /// وسم يبيّن تبعية الإضافة: تصنيفها إن وُجد، وإلا نوعها.
  Widget _catChip(AbdPack p) {
    final label = p.category.trim().isNotEmpty
        ? p.category.trim()
        : (p.kind == 'addon' ? 'إضافة العبد العبراني' : 'إضافة التطبيق');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
      child: Text('تبع $label', style: TextStyle(fontSize: 10, color: AsfarPalette.muted)),
    );
  }

  Widget _rankRow(int n, AbdPack p) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: 26, child: Text('$n', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.muted))),
        Expanded(child: _storeCard(p)),
      ]);

  /// أيقونة الإضافة: خطية من مجموعة التطبيق نفسها (assets/icons)، بسماكة واحدة
  /// وبلا تعبئة وبلا ألوان: لا إيموجي ملوّن ولا صور، بنفس نمط أيقونات الأقسام.
  static const _iconById = <String, String>{
    'naqd-nassi-steps': 'add_manuscript',
    'farq-tarjamaat': 'add_translate',
    'haykal-radd': 'add_shubha',
    'ocr-reader': 'addon_waraqa',
  };
  /// الأيقونات المتاحة للتفريق عند التصادم، بلا تكرار.
  static const _pool = <String>[
    'add_manuscript', 'add_translate', 'add_shubha', 'addon_waraqa', 'add_variant', 'add_cause',
    'add_canon', 'add_evidence', 'add_idea', 'add_story', 'add_counter', 'add_tradition', 'add_hadith',
    'add_siglum', 'add_witnesses', 'add_dating', 'add_parallel', 'add_theme', 'add_doctrine', 'add_claim',
    'add_grade', 'add_word', 'add_root', 'add_usage', 'add_citation', 'add_reference', 'add_locate',
  ];
  static final _assigned = <String, String>{};
  static const _iconByTrack = <String, String>{
    'variants': 'add_variant',
    'compare': 'add_translate',
    'analysis': 'add_evidence',
    'discussion': 'add_shubha',
    'canon': 'add_canon',
    'roots': 'add_root',
    'sources': 'add_reference',
    'general': 'add_idea',
  };

  /// اسم الأيقونة الخطية: ما في البيانات أولًا، ثم ما يطابق معرّف الحزمة،
  /// ثم مسارها، وإلا أيقونة الفكرة. لا يُرسم إيموجي ولا صورة ملوّنة أبدًا.
  String _iconName(AbdPack p) {
    final cached = _assigned[p.id];
    if (cached != null) return cached;
    var want = _iconById[p.id] ?? p.iconName.trim();
    if (want.isEmpty) {
      for (final t in p.tracks) {
        final m = _iconByTrack[t];
        if (m != null) {
          want = m;
          break;
        }
      }
    }
    if (want.isEmpty) want = 'add_idea';
    // لكل إضافة أيقونتها: لا تتكرر أيقونة واحدة لإضافتين في القائمة.
    final used = _assigned.values.toSet();
    if (used.contains(want)) {
      for (final i in _pool) {
        if (!used.contains(i)) {
          want = i;
          break;
        }
      }
    }
    return _assigned[p.id] = want;
  }

  Widget _iconTile(AbdPack p) {
    const size = 56.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: AsfarPalette.inset, shape: BoxShape.circle, border: Border.all(color: AsfarPalette.border)),
      child: svgIcon(_iconName(p), AsfarPalette.text, 30),
    );
  }

  /// صفحة الحزمة: تفاصيل كاملة وتثبيت أو إزالة.
  void _openSheet(AbdPack p) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (d) => StatefulBuilder(builder: (ctx, set) {
        final local = store.packs.where((x) => x.id == p.id).firstOrNull;
        final on = local != null;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AsfarPalette.border, borderRadius: BorderRadius.circular(2)))),
                const SizedBox(height: 14),
                Row(children: [
                  _iconTile(p),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(p.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                      const SizedBox(height: 4),
                      Text('بقلم ${p.author.isEmpty ? 'مستخدم' : p.author}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    ]),
                  ),
                ]),
                if (p.summary.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(p.summary, style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
                ],
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  dlBadge(p.tracks.isEmpty ? 'كل المسارات' : p.tracks.map((t) => packTrackLabels[t] ?? t).join('، ')),
                  if (p.version.isNotEmpty) dlBadge('إصدار ${p.version}'),
                  if (p.minApp.isNotEmpty) dlBadge('يحتاج ${p.minApp}+'),
                  if (local != null) dlBadge('${local.instructions.length} حرفًا'),
                ]),
                if (local != null) ...[
                  const SizedBox(height: 12),
                  Text(local.instructions, maxLines: 10, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.8, color: AsfarPalette.muted)),
                ],
                const SizedBox(height: 16),
                Row(children: [
                  if (!on)
                    Expanded(child: DlBtn('ثبّت', accent: true, onTap: () async {
                      final e = catalog.where((x) => x.id == p.id).firstOrNull;
                      if (e != null) {
                        Navigator.pop(d);
                        await _installFromCatalog(e);
                      } else {
                        await _install(p);
                        if (d.mounted) Navigator.pop(d);
                      }
                    }))
                  else ...[
                    Expanded(
                      child: DlBtn('إزالة', onTap: () {
                        Navigator.pop(d);
                        _remove(local);
                      }),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DlBtn(local.enabled ? 'إيقاف' : 'تفعيل', onTap: () async {
                        await store.setEnabled(local.id, !local.enabled);
                        set(() {});
                        if (mounted) setState(() {});
                      }),
                    ),
                  ],
                ]),
              ]),
            ),
          ),
        );
      }),
    );
  }

  /// تبويب المثبتة: التفعيل والإدارة والإنشاء والاستيراد.
  Widget _installedTab() {
    final list = _installedList;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        DlBtn('حزمة جديدة', onTap: () => _edit()),
        DlBtn('استيراد من نص', onTap: _importPaste),
        DlBtn('استيراد من ملف', onTap: _importFile),
        DlBtn('حدّث المتجر', onTap: busy ? null : _refreshCatalog),
      ]),
      const SizedBox(height: 14),
      _head('المثبتة عندك', '${list.length} حزمة، ${store.enabledCount} مفعّلة'),
      if (list.isEmpty)
        DlCard(title: const [TextSpan(text: 'لا توجد حزم مثبتة')], lines: [dlLine('اختر حزمة من المتجر، أو استورد حزمة من نص أو من ملف.')])
      else
        for (final p in list) ...[
          DlCard(
            title: [
              TextSpan(text: p.title),
              if (p.version.isNotEmpty) dlTagSpan('v${p.version}'),
              dlTagSpan(p.enabled ? 'مفعّلة' : 'موقوفة'),
            ],
            lines: [
              if (p.summary.isNotEmpty) dlLine(p.summary),
              dlLine(p.tracks.isEmpty ? 'تعمل في كل المسارات' : 'المسارات: ${p.tracks.map((t) => packTrackLabels[t] ?? t).join('، ')}'),
              dlLine('${p.instructions.length} حرفًا من $kPackMaxChars'),
            ],
            extra: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Switch(value: p.enabled, onChanged: (v) async { await store.setEnabled(p.id, v); if (mounted) setState(() {}); }),
                Text(p.enabled ? 'مفعّلة في العبد' : 'موقوفة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
              ]),
            ),
            actions: [
              DlBtn('تعديل', onTap: () => _edit(p)),
              DlBtn('تصدير', onTap: () => _export(p)),
              DlBtn('انسخ JSON', onTap: () async {
                await Clipboard.setData(ClipboardData(text: p.exportText()));
                if (mounted) _say('اتنسخ JSON الحزمة.');
              }),
              DlBtn('حذف', onTap: () => _remove(p)),
            ],
          ),
          const SizedBox(height: 10),
        ],
    ]);
  }
}

/// محرّر حزمة: إنشاء أو تعديل. يرجّع الحزمة بعد التحقق أو null.
class _PackEditor extends StatefulWidget {
  final AbdPack? pack;
  const _PackEditor({this.pack});
  @override
  State<_PackEditor> createState() => _PackEditorState();
}

class _PackEditorState extends State<_PackEditor> {
  late final title = TextEditingController(text: widget.pack?.title ?? '');
  late final id = TextEditingController(text: widget.pack?.id ?? '');
  late final summary = TextEditingController(text: widget.pack?.summary ?? '');
  late final body = TextEditingController(text: widget.pack?.instructions ?? '');
  late final icon = TextEditingController(text: widget.pack?.icon ?? '');
  late final author = TextEditingController(text: widget.pack?.author ?? '');
  late final tracks = [...?widget.pack?.tracks];
  late String kind = widget.pack?.kind ?? 'instructions';
  late String avatar = widget.pack?.avatar ?? '';
  String? err;

  /// صورة الإضافة من الجهاز: تُضمَّن في الحزمة (data URL) فتبقى معها عند المشاركة.
  Future<void> _pickAvatar() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      final f = res?.files.single;
      if (f == null) return;
      final bytes = f.bytes ?? (f.path != null ? await File(f.path!).readAsBytes() : null);
      if (bytes == null) return;
      final ext = (f.extension ?? 'png').toLowerCase();
      final mime = ext == 'jpg' ? 'jpeg' : ext;
      final url = 'data:image/$mime;base64,${base64Encode(bytes)}';
      if (url.length > kPackAvatarMaxChars) {
        setState(() => err = 'الصورة كبيرة (${(url.length / 1024).round()} ك.ب). اختر صورة أصغر من ٩٠ كيلوبايت.');
        return;
      }
      setState(() { avatar = url; err = null; });
    } catch (e) {
      quietCatch(e);
      if (mounted) setState(() => err = 'تعذر قراءة الصورة.');
    }
  }

  @override
  void dispose() {
    title.dispose();
    id.dispose();
    summary.dispose();
    body.dispose();
    icon.dispose();
    author.dispose();
    super.dispose();
  }

  String _slug(String s) {
    final b = StringBuffer();
    for (final ch in s.toLowerCase().split('')) {
      final ok = RegExp(r'[a-z0-9]').hasMatch(ch);
      if (ok) {
        b.write(ch);
      } else if (b.isNotEmpty && !b.toString().endsWith('-')) {
        b.write('-');
      }
    }
    var out = b.toString().replaceAll(RegExp(r'-+$'), '');
    if (out.length < 3) out = 'pack-${DateTime.now().millisecondsSinceEpoch % 100000}';
    return out.length > 40 ? out.substring(0, 40) : out;
  }

  void _save() {
    final pid = id.text.trim().isEmpty ? _slug(title.text) : id.text.trim();
    final j = {
      'schema': kPackSchema,
      'id': pid,
      'title': title.text.trim(),
      'summary': summary.text.trim(),
      'instructions': body.text.trim(),
      if (kind != 'instructions') 'kind': kind,
      if (avatar.trim().isNotEmpty) 'avatar': avatar.trim(),
      if (icon.text.trim().isNotEmpty) 'icon': icon.text.trim(),
      if (author.text.trim().isNotEmpty) 'author': author.text.trim(),
      if (tracks.isNotEmpty) 'tracks': tracks,
    };
    final r = parsePack(j, source: widget.pack?.source ?? 'manual');
    if (r.pack == null) {
      setState(() => err = r.error);
      return;
    }
    Navigator.pop(context, r.pack);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text(widget.pack == null ? 'حزمة جديدة' : 'تعديل «${widget.pack!.title}»', style: TextStyle(fontSize: 16, color: AsfarPalette.text)),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: title, decoration: const InputDecoration(labelText: 'العنوان'), style: const TextStyle(fontSize: 14)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: icon, decoration: const InputDecoration(labelText: 'أيقونة (إيموجي أو رابط صورة)'), style: const TextStyle(fontSize: 13))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: author, decoration: const InputDecoration(labelText: 'الناشر (بقلم …)'), style: const TextStyle(fontSize: 13))),
              ]),
              const SizedBox(height: 8),
              TextField(controller: id, decoration: const InputDecoration(labelText: 'المعرف (اختياري، حروف إنجليزية)', hintText: 'usul-tafsir'), style: const TextStyle(fontSize: 12), textDirection: TextDirection.ltr),
              const SizedBox(height: 8),
              TextField(controller: summary, decoration: const InputDecoration(labelText: 'ملخص قصير (اختياري)'), style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              TextField(
                controller: body,
                minLines: 8,
                maxLines: 16,
                decoration: InputDecoration(
                  labelText: kind == 'addon' ? 'ما تؤديه الإضافة' : 'التعليمات',
                  hintText: kind == 'addon' ? 'مثال: أعطني وزن الكلمة في المعاجم وموضعها فقط.' : 'اكتب التعليمات بصيغة أوامر واضحة للعبد…',
                ),
                style: const TextStyle(fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 4),
              ValueListenableBuilder(
                valueListenable: body,
                builder: (_, v, __) => Text('${v.text.trim().length} / $kPackMaxChars حرفًا',
                    style: TextStyle(fontSize: 11, color: v.text.trim().length > kPackMaxChars ? Colors.redAccent : AsfarPalette.muted)),
              ),
              const SizedBox(height: 10),
              Text('النوع', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final k in const [('instructions', 'تعليمات تُضاف للعبد'), ('addon', 'إضافة: محادثة خاصة')])
                  GestureDetector(
                    onTap: () => setState(() => kind = k.$1),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: kind == k.$1 ? AsfarPalette.accent.withValues(alpha: .16) : AsfarPalette.inset,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kind == k.$1 ? AsfarPalette.accent : AsfarPalette.border),
                      ),
                      child: Text(k.$2, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                    ),
                  ),
              ]),
              if (kind == 'addon') ...[
                const SizedBox(height: 10),
                Row(children: [
                  Container(
                    width: 46, height: 46, alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: AsfarPalette.inset, border: Border.all(color: AsfarPalette.border)),
                    clipBehavior: Clip.antiAlias,
                    child: avatar.startsWith('data:image/')
                        ? Image.memory(base64Decode(avatar.substring(avatar.indexOf(',') + 1)), width: 46, height: 46, fit: BoxFit.cover)
                        : avatar.startsWith('http')
                            ? Image.network(avatar, width: 46, height: 46, fit: BoxFit.cover)
                            : Text(avatar.isNotEmpty ? avatar : '🔧', style: const TextStyle(fontSize: 22)),
                  ),
                  const SizedBox(width: 10),
                  DlBtn('صورة الإضافة', onTap: _pickAvatar),
                  const SizedBox(width: 8),
                  if (avatar.isNotEmpty) DlBtn('امسح الصورة', onTap: () => setState(() => avatar = '')),
                ]),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('اكتب ما تؤديه الإضافة، وتكون الإجابة قصيرة ومباشرة.',
                      style: TextStyle(fontSize: 11, height: 1.6, color: AsfarPalette.muted)),
                ),
              ],
              const SizedBox(height: 8),
              Text(kind == 'addon' ? 'المسارات (تُهمل في الإضافات)' : 'المسارات (بلا اختيار = كل المسارات)', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in kPackTracks)
                  FilterChip(
                    label: Text(packTrackLabels[t] ?? t, style: const TextStyle(fontSize: 11)),
                    selected: tracks.contains(t),
                    onSelected: (on) => setState(() { if (on) { tracks.add(t); } else { tracks.remove(t); } }),
                  ),
              ]),
              if (err != null) ...[
                const SizedBox(height: 10),
                Text(err!, style: const TextStyle(fontSize: 12, color: Colors.redAccent, height: 1.6)),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          TextButton(onPressed: _save, child: const Text('احفظ')),
        ],
      );
}
