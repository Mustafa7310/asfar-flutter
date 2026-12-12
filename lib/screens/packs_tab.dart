import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/log.dart';
import '../core/theme.dart';
import '../data/packs.dart';
import 'dl_ui.dart';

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

/// تبويب «الإضافات»: حزم تعليمات للعبد، تثبيت وحذف واستيراد وتحرير وتصدير.
class PacksTab extends StatefulWidget {
  const PacksTab({super.key});
  @override
  State<PacksTab> createState() => _PacksTabState();
}

class _PacksTabState extends State<PacksTab> {
  final store = PackStore.instance;
  bool busy = false;
  String? msg;
  List<PackCatalogEntry> catalog = const [];
  String? catalogErr;
  bool catalogTried = false;

  @override
  void initState() {
    super.initState();
    store.ensureLoaded().then((_) { if (mounted) setState(() {}); }).catchError((_) {});
  }

  void _say(String s) => setState(() => msg = s);

  Future<void> _install(AbdPack p) async {
    final err = await store.install(p);
    if (!mounted) return;
    setState(() {});
    _say(err ?? 'ثُبّتت الحزمة «${p.title}».');
  }

  Future<void> _remove(AbdPack p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('حذف «${p.title}»؟', style: TextStyle(fontSize: 16, color: AsfarPalette.text)),
        content: Text('هتتشال الحزمة وتعليماتها من الجهاز. لو كانت في نسخة احتياطية قديمة ترجع مع الاستيراد.', style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text('حذف', style: TextStyle(color: AsfarPalette.accentText))),
        ],
      ),
    );
    if (ok != true) return;
    await store.remove(p.id);
    if (mounted) setState(() => msg = 'حُذفت «${p.title}».');
  }

  Future<void> _export(AbdPack p) async {
    try {
      final d = await getTemporaryDirectory();
      final f = File('${d.path}/${p.id}.asfar-pack.json');
      await f.writeAsString(p.exportText());
      await Share.shareXFiles([XFile(f.path, name: '${p.id}.asfar-pack.json')], text: 'حزمة تعليمات لأسفار: ${p.title}');
      if (mounted) _say('جاهزة للمشاركة كملف JSON.');
    } catch (e) {
      quietCatch(e);
      if (mounted) _say('تعذر تصدير الحزمة.');
    }
  }

  Future<void> _copyJson(AbdPack p) async {
    await Clipboard.setData(ClipboardData(text: p.exportText()));
    if (mounted) _say('اتنسخ JSON الحزمة.');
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
          child: TextField(
            controller: c,
            maxLines: 10,
            style: const TextStyle(fontSize: 12, height: 1.6),
            decoration: const InputDecoration(hintText: 'الصق JSON الحزمة هنا'),
          ),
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

  Future<void> _refreshCatalog() async {
    setState(() { busy = true; catalogErr = null; });
    final r = await fetchPackCatalog();
    if (!mounted) return;
    setState(() { catalog = r.entries; catalogErr = r.error; catalogTried = true; busy = false; });
  }

  Future<void> _installFromCatalog(PackCatalogEntry e) async {
    setState(() => busy = true);
    final (p, err) = await fetchPackFromUrl(e.url);
    if (!mounted) return;
    setState(() => busy = false);
    if (p == null) return _say('تعذر تثبيت «${e.title}»: $err');
    await _install(p);
  }

  Future<void> _edit([AbdPack? p]) async {
    final made = await showDialog<AbdPack>(context: context, builder: (d) => _PackEditor(pack: p));
    if (made == null) return;
    await _install(made);
  }

  @override
  Widget build(BuildContext context) {
    final packs = store.packs;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DlIntro('الإضافات', [
        dlPara('الإضافة هنا حزمة تعليمات: ملف JSON فيه عنوان ونص تعليمات يُضاف لتعليمات العبد بعد شخصيته، فتضبط أسلوبه أو تخصصه (أصول التفسير، النقد النصي، الرد على شبهة بعينها…) بدون كود ولا صلاحيات.'),
        dlPara('التعليمات بتتحسب ضمن طلبك، فالحزمة الطويلة بتاكل من حدّ اليوم المجاني أو من رصيد مفتاحك. خلّيها قصيرة ومركّزة.'),
        Wrap(spacing: 8, runSpacing: 8, children: [dlBadge('${packs.length} حزمة مثبتة'), dlBadge('${store.enabledCount} مفعّلة', accent: true)]),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        DlBtn('حزمة جديدة', onTap: () => _edit()),
        DlBtn('استيراد من نص', onTap: _importPaste),
        DlBtn('استيراد من ملف', onTap: _importFile),
        DlBtn('حدّث الكَاتَالُوج', onTap: busy ? null : _refreshCatalog),
      ]),
      if (msg != null) ...[const SizedBox(height: 10), DlCard(title: const [TextSpan(text: 'الحالة')], lines: [dlLine(msg!)]), ],
      if (busy) ...[const SizedBox(height: 10), dlProgress(null)],
      const SizedBox(height: 14),
      if (packs.isEmpty)
        DlCard(title: const [TextSpan(text: 'مفيش إضافات مثبتة')], lines: [dlLine('ابدأ بحزمة جديدة، أو الصق JSON حزمة جاهزة، أو حدّث الكَاتَالُوج ونزّل منه.')])
      else
        for (final p in packs) ...[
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
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  p.instructions.length > 240 ? '${p.instructions.substring(0, 240)}…' : p.instructions,
                  style: TextStyle(fontSize: 12.5, height: 1.75, color: AsfarPalette.text),
                ),
              ),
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
              DlBtn('انسخ JSON', onTap: () => _copyJson(p)),
              DlBtn('حذف', onTap: () => _remove(p)),
            ],
          ),
          const SizedBox(height: 10),
        ],
      const SizedBox(height: 6),
      DlIntro('الكَاتَالُوج', [
        dlPara(catalogTried
            ? (catalogErr ?? (catalog.isEmpty ? 'الكَاتَالُوج فاضي.' : '${catalog.length} حزمة متاحة.'))
            : 'اضغط «حدّث الكَاتَالُوج» لعرض الحزم المنشورة.'),
        if (catalogErr != null) dlPara('لو الكَاتَالُوج مش منشور بعد، تقدر تستورد حزمة من نص أو من ملف في أي وقت.'),
      ]),
      const SizedBox(height: 10),
      for (final e in catalog) ...[
        DlCard(
          title: [
            TextSpan(text: e.title),
            if (e.version.isNotEmpty) dlTagSpan('v${e.version}'),
            if (store.packs.any((p) => p.id == e.id)) dlTagSpan('مثبتة'),
          ],
          lines: [
            if (e.summary.isNotEmpty) dlLine(e.summary),
            dlLine(e.tracks.isEmpty ? 'كل المسارات' : e.tracks.map((t) => packTrackLabels[t] ?? t).join('، ')),
          ],
          actions: [
            DlBtn(
              store.packs.any((p) => p.id == e.id) ? 'إعادة تنزيل' : 'ثبّت',
              accent: true,
              onTap: busy ? null : () => _installFromCatalog(e),
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
      const SizedBox(height: 24),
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
  late final tracks = [...?widget.pack?.tracks];
  String? err;

  @override
  void dispose() {
    title.dispose();
    id.dispose();
    summary.dispose();
    body.dispose();
    super.dispose();
  }

  /// معرف من العنوان: حروف لاتينية صغيرة وأرقام و«-».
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
              TextField(controller: id, decoration: const InputDecoration(labelText: 'المعرف (اختياري، حروف إنجليزية)', hintText: 'usul-tafsir'), style: const TextStyle(fontSize: 12), textDirection: TextDirection.ltr),
              const SizedBox(height: 8),
              TextField(controller: summary, decoration: const InputDecoration(labelText: 'ملخص قصير (اختياري)'), style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 8),
              TextField(
                controller: body,
                minLines: 8,
                maxLines: 16,
                decoration: const InputDecoration(labelText: 'التعليمات', hintText: 'اكتب التعليمات بصيغة أوامر واضحة للعبد…'),
                style: const TextStyle(fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 4),
              ValueListenableBuilder(valueListenable: body, builder: (_, v, __) => Text('${v.text.trim().length} / $kPackMaxChars حرفًا', style: TextStyle(fontSize: 11, color: v.text.trim().length > kPackMaxChars ? Colors.redAccent : AsfarPalette.muted))),
              const SizedBox(height: 8),
              Text('المسارات (بلا اختيار = كل المسارات)', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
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
