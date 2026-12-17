import 'package:flutter/material.dart';

import '../core/light_menu.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import '../data/notebook_doc.dart';
import '../data/notebook_export.dart';
import 'notebook.dart' show NotebookStore;
import 'notebook_editor.dart';
import 'notebook_pages.dart';
import '../core/num_safe.dart';

/// شاشة قراءة البحث كما في الموقع (showRead41): شريط فيه العودة والعنوان وتعديل
/// وتصدير وحذف، ثم البحث كصفحات A4 مرقّمة بمقاس الورقة، وتكبير/تصغير الصور.
class NotebookReader extends StatefulWidget {
  final String id;
  final Map<String, dynamic> note;
  const NotebookReader({super.key, required this.id, required this.note});

  @override
  State<NotebookReader> createState() => _NotebookReaderState();
}

class _NotebookReaderState extends State<NotebookReader> {
  late NbDoc doc;
  NbLayoutResult? lay;
  late double base;
  late bool numbers;
  late String authorPlace;
  int? _sel;
  bool _busy = false;

  Map<String, dynamic> get n => widget.note;
  bool get shared => n['shared'] == true;
  bool get research => '${n['mode'] ?? 'note'}' == 'research';

  List<String> get pages => n['pages'] is List ? [for (final p in n['pages'] as List) '$p'] : <String>[''];

  NbPageTheme get theme => NbPageTheme(
        bg: AsfarPalette.card,
        text: AsfarPalette.text,
        muted: AsfarPalette.muted,
        rule: AsfarPalette.border,
        base: base,
      );

  @override
  void initState() {
    super.initState();
    doc = NbDoc.parse(pages);
    base = (n['baseFont'] is num ? asDouble(n['baseFont']) : 17).clamp(12.0, 30.0).toDouble();
    numbers = n['numbers'] != false;
    authorPlace = '${n['authorPlace'] ?? 'below'}';
    _layout();
    _preload();
    NbImages.changed.addListener(_onImages);
  }

  @override
  void dispose() {
    NbImages.changed.removeListener(_onImages);
    lay?.dispose();
    super.dispose();
  }

  void _onImages() {
    if (!mounted) return;
    setState(_layout);
  }

  void _preload() {
    for (final b in doc.blocks) {
      final src = b.image?.src;
      if (src != null && src.isNotEmpty) NbImages.ensure(src);
    }
  }

  void _layout() {
    lay?.dispose();
    lay = NbLayout.build(
      blocks: doc.blocks,
      t: theme,
      numbers: numbers,
      title: '${n['title'] ?? ''}',
      author: '${n['author'] ?? ''}',
      authorPlace: authorPlace,
    );
  }

  Future<void> _saveDoc() async {
    final all = await NotebookStore.load();
    final cur = all[widget.id];
    if (cur == null) return;
    cur['pages'] = doc.toPagesHtml();
    cur['updated'] = NotebookStore.nowIso();
    await NotebookStore.save(all);
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('حذف البحث؟', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          content: Text('سيُحذف من هذه المساحة. لا يمكن التراجع عن الحذف، وتوجد نسخة أمان سابقة في إعدادات النوتة.',
              style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف', style: TextStyle(color: Color(0xFFD64545))),
            ),
          ],
        ),
      ),
    );
    if (yes != true) return;
    final all = await NotebookStore.load();
    all.remove(widget.id);
    await NotebookStore.save(all);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _export(BuildContext anchor) async {
    final v = await showLightMenu<String>(anchor, [('PDF', 'pdf'), ('Markdown', 'md'), ('JSON', 'json')]);
    if (v == null || !mounted) return;
    setState(() => _busy = true);
    try {
      if (v == 'pdf') {
        final (f, pages) = await NotebookExport.pdf(
          doc: doc,
          title: '${n['title'] ?? ''}',
          author: '${n['author'] ?? ''}',
          authorPlace: authorPlace,
          numbers: numbers,
          base: base,
        );
        final saved = await NotebookExport.saveToDevice(f, mime: 'application/pdf');
        if (!mounted) return;
        await NotebookExport.showSavedDialog(context, file: f, kind: 'PDF', saved: saved, pages: pages);
      } else if (v == 'md') {
        final f = await NotebookExport.markdown(doc: doc, title: '${n['title'] ?? ''}', author: '${n['author'] ?? ''}');
        final saved = await NotebookExport.saveToDevice(f, mime: 'text/markdown');
        if (!mounted) return;
        await NotebookExport.showSavedDialog(context, file: f, kind: 'Markdown', saved: saved);
      } else {
        final f = await NotebookExport.json(note: n, doc: doc);
        final saved = await NotebookExport.saveToDevice(f, mime: 'application/json');
        if (!mounted) return;
        await NotebookExport.showSavedDialog(context, file: f, kind: 'JSON', saved: saved);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر التصدير: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resizeImage(int delta) async {
    final i = _sel;
    if (i == null || i >= doc.blocks.length) return;
    final im = doc.blocks[i].image;
    if (im == null) return;
    setState(() {
      im.widthPct = (im.widthPct + delta).clamp(10, 100);
      doc.blocks[i].touch();
      _layout();
    });
    if (!shared) await _saveDoc();
  }

  Future<void> _setBase(double v) async {
    setState(() {
      base = v.clamp(12.0, 30.0).toDouble();
      _layout();
    });
    final all = await NotebookStore.load();
    final cur = all[widget.id];
    if (cur == null) return;
    cur['baseFont'] = base;
    await NotebookStore.save(all);
  }

  Future<void> _toggleNumbers() async {
    setState(() {
      numbers = !numbers;
      _layout();
    });
    final all = await NotebookStore.load();
    final cur = all[widget.id];
    if (cur == null) return;
    cur['numbers'] = numbers;
    await NotebookStore.save(all);
  }

  void _hit(NbPage page, Offset point) {
    for (final op in page.ops) {
      if (op.blockIndex != null && op.rect != null && op.rect!.contains(point)) {
        setState(() => _sel = op.blockIndex);
        return;
      }
    }
    if (_sel != null) setState(() => _sel = null);
  }

  Widget _icon(IconData i, String tip, VoidCallback? f, {Color? color, double size = 20}) => Tooltip(
        message: tip,
        child: InkWell(
          onTap: f,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 40, height: 40, alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
            child: Icon(i, size: size, color: color ?? AsfarPalette.text),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = lay;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          titleSpacing: 8,
          title: Text(
            '${n['title'] ?? ''}'.trim().isEmpty ? 'بدون عنوان' : '${n['title']}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16.5, color: AsfarPalette.text),
          ),
          leading: IconButton(
            tooltip: 'العودة إلى النوتة',
            onPressed: () => Navigator.pop(context),
            icon: Icon(Icons.arrow_forward, color: AsfarPalette.text),
          ),
          actions: [
            if (_sel != null) ...[
              IconButton(tooltip: 'تصغير الصورة المحددة', onPressed: () => _resizeImage(-2), icon: Icon(Icons.remove_circle_outline, color: AsfarPalette.text)),
              IconButton(tooltip: 'تكبير الصورة المحددة', onPressed: () => _resizeImage(2), icon: Icon(Icons.add_circle_outline, color: AsfarPalette.text)),
            ],
            IconButton(
              tooltip: numbers ? 'إخفاء أرقام الصفحات' : 'إظهار أرقام الصفحات',
              onPressed: _toggleNumbers,
              icon: Icon(numbers ? Icons.numbers : Icons.tag, color: AsfarPalette.text),
            ),
            if (!shared)
              IconButton(
                tooltip: 'تعديل',
                onPressed: () async {
                  final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
                    builder: (_) => NotebookEditorRoute(id: widget.id),
                  ));
                  if (changed == true && mounted) {
                    final all = await NotebookStore.load();
                    final cur = all[widget.id];
                    if (cur != null && mounted) {
                      setState(() {
                        widget.note.clear();
                        widget.note.addAll(cur);
                        doc = NbDoc.parse(pages);
                        _layout();
                      });
                      _preload();
                    }
                  }
                },
                icon: Icon(Icons.edit_outlined, color: AsfarPalette.text),
              ),
            if (research)
              Builder(
                builder: (b) => IconButton(
                  tooltip: 'تصدير البحث',
                  onPressed: _busy ? null : () => _export(b),
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.ios_share, color: AsfarPalette.text),
                ),
              ),
            IconButton(tooltip: 'حذف', onPressed: _delete, icon: Icon(Icons.delete_outline, color: AsfarPalette.text)),
          ],
        ),
        body: l == null
            ? const SizedBox.shrink()
            : Column(children: [
                if (shared)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
                        child: Text('مُشارك · للقراءة فقط', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                      ),
                    ),
                  ),
                Expanded(
                  child: research
                      ? ListView.separated(
                          padding: const EdgeInsets.fromLTRB(10, 4, 10, 24),
                          itemCount: l.pages.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (c, i) => Builder(builder: (ctx) {
                            return GestureDetector(
                              onTapUp: (d) {
                                final box = ctx.findRenderObject();
                                if (box is! RenderBox) return;
                                final w = box.size.width;
                                if (w <= 0) return;
                                _hit(l.pages[i], d.localPosition * (NbPageTheme.pageW / w));
                              },
                              child: NbPageView(page: l.pages[i], theme: theme),
                            );
                          }),
                        )
                      : _noteView(),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: AsfarPalette.border))),
                  child: Row(children: [
                    _icon(Icons.text_decrease, 'تصغير خط المستند', () => _setBase(base - 1)),
                    const SizedBox(width: 6),
                    _icon(Icons.text_increase, 'تكبير خط المستند', () => _setBase(base + 1)),
                    const SizedBox(width: 10),
                    Text('${Personal.arNum(base.round())} px', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    const Spacer(),
                    if (research) Text('${Personal.arNum(l.pages.length)} صفحة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  ]),
                ),
              ]),
      ),
    );
  }

  /// الملاحظات القصيرة تُقرأ كنص متصل (الموقع لا يرقّم صفحاتها).
  Widget _noteView() {
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if ('${n['author'] ?? ''}'.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('${n['author']}', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            ),
          for (final b in doc.blocks)
            if (b.isText && b.text.trim().isNotEmpty)
              Padding(
                padding: EdgeInsets.only(bottom: b.kind == NbKind.bullet || b.kind == NbKind.number ? 4 : 10),
                child: Text.rich(
                  nbInlineSpans(
                    b.kind == NbKind.bullet ? [NbSpan('•  ', NbStyle.none), ...b.spans] : b.spans,
                    TextStyle(
                      fontSize: (NbLayout.blockStyle(b, theme).size ?? base),
                      height: 1.8,
                      color: AsfarPalette.text,
                      fontWeight: NbLayout.blockStyle(b, theme).bold ? FontWeight.w700 : FontWeight.w400,
                    ),
                    theme,
                  ),
                ),
              ),
        ]),
      ),
    ]);
  }
}

/// مسار تعديل يقبل معرّف البحث فقط (تُقرأ بياناته الحالية عند الفتح).
class NotebookEditorRoute extends StatefulWidget {
  final String id;
  const NotebookEditorRoute({super.key, required this.id});

  @override
  State<NotebookEditorRoute> createState() => _NotebookEditorRouteState();
}

class _NotebookEditorRouteState extends State<NotebookEditorRoute> {
  late final Future<Map<String, dynamic>?> _future = NotebookStore.load().then((m) => m[widget.id]);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>?>(
      future: _future,
      builder: (c, snap) {
        if (!snap.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final note = snap.data;
        if (note == null) {
          return const Scaffold(body: Center(child: Text('لم يُعثر على البحث')));
        }
        return NotebookEditor(id: widget.id, note: note, initialMode: '${note['mode'] ?? 'note'}');
      },
    );
  }
}

