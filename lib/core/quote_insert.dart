import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../data/quotes_catalog.dart';
import '../screens/library_cards.dart';
import 'quote_thumb.dart';
import 'theme.dart';

/// منتقي «اقتباساتي» في المحرر (بند ١٢): مجلدات ← صور المجلد بمصغّراتها ← معاينة
/// كبيرة قبل الإدراج.
///
/// الشكل من تبويب «اقتباساتي» نفسه: نفس البطاقات (libCard)، ونفس مقاسات العنوان
/// والعدد، ونفس المصغّرات (QThumb) من الكتالوج نفسه، فلا يظهر اقتباس كسطر رقم
/// ومسار بلا صورة.
class QuoteInsert {
  QuoteInsert._();

  /// مقاسات بطاقة الاقتباس في تبويب «اقتباساتي» — تُنسخ هنا حرفًا بحرف.
  static const double titleH = 36; // سطران × 13.5 × 1.3
  static const double countH = 22;

  /// وسم الإدراج: QUOTE28 مصدره quotes، بصورته ووسم مجلده واسمه كما كان.
  static String tokenFor(QuoteImage i, String folderName) {
    final label = [folderName, i.name]
        .where((x) => x.trim().isNotEmpty)
        .join(' · ')
        .replaceAll(RegExp(r'[|\[\]]'), ' ')
        .trim();
    final payload = jsonEncode({'source': 'quotes', 'label': label, 'text': '', 'url': i.url, 'license': '', 'id': i.id});
    return '[[QUOTE28|${Uri.encodeComponent(payload)}]]';
  }

  /// يفتح المنتقي ويعيد الوسم المختار، أو null.
  /// [catalog] اختياري لمن عنده الكتالوج محمّلًا (والاختبارات).
  static Future<String?> pick(BuildContext context, {QuotesCatalog? catalog}) async {
    final cat = catalog ?? await QuotesCatalog.load();
    if (!context.mounted) return null;
    if (cat.images.isEmpty) return null;
    return showDialog<String>(
      context: context,
      builder: (_) => _QuotePickDialog(cat: cat),
    );
  }
}

/// معاينة صورة اقتباس كبيرة: تكبير بالسحب كما في عارض «اقتباساتي»، ومعها «إدراج»
/// عند القدوم من المنتقي. تُرجع true إن ضُغط «إدراج».
class QuotePreviewPage extends StatefulWidget {
  final List<QuoteImage> imgs;
  final String startId;
  final String Function(QuoteImage) caption;
  final bool withInsert;
  const QuotePreviewPage({super.key, required this.imgs, required this.startId, required this.caption, this.withInsert = true});

  @override
  State<QuotePreviewPage> createState() => _QuotePreviewPageState();
}

class _QuotePreviewPageState extends State<QuotePreviewPage> {
  late String cur = widget.startId;
  final Map<String, File> files = <String, File>{};
  final Set<String> loading = <String>{};
  final Set<String> failed = <String>{};
  final TransformationController tc = TransformationController();

  @override
  void initState() {
    super.initState();
    _warm();
    _ensure(cur);
  }

  /// المصغّرات المحفوظة على الجهاز تُعرض فورًا بلا انتظار.
  Future<void> _warm() async {
    for (final i in widget.imgs) {
      final f = await QuoteCache.cached(i.id);
      if (f == null) continue;
      if (!mounted) return;
      setState(() => files[i.id] = f);
    }
  }

  Future<void> _ensure(String id) async {
    if (files.containsKey(id) || loading.contains(id)) return;
    loading.add(id);
    final img = widget.imgs.where((x) => x.id == id).firstOrNull;
    File? f = img == null ? null : await QuoteCache.cached(id);
    if (f == null && img != null) {
      try {
        f = await QuoteCache.fetch(img);
      } catch (_) {
        f = null;
      }
    }
    if (!mounted) return;
    setState(() {
      if (f != null) {
        files[id] = f;
        failed.remove(id);
      } else {
        failed.add(id);
      }
      loading.remove(id);
    });
  }

  void _zoomBy(double k) {
    final m = tc.value.clone();
    m.scale(k, k, 1.0);
    tc.value = m;
  }

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.imgs.where((x) => x.id == cur).firstOrNull ?? widget.imgs.first;
    final f = files[cur];
    final bad = failed.contains(cur);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.caption(item), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
      ),
      body: Column(children: [
        if (widget.imgs.length > 1)
          SizedBox(
            height: 68,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(6), children: [
              for (final x in widget.imgs)
                GestureDetector(
                  onTap: () {
                    setState(() {
                      cur = x.id;
                      tc.value = Matrix4.identity();
                    });
                    _ensure(x.id);
                  },
                  child: Container(
                    width: 56,
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: x.id == cur ? AsfarPalette.accent : Colors.transparent, width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: files[x.id] != null
                          ? Image.file(files[x.id]!, fit: BoxFit.cover, cacheWidth: 150)
                          : Container(color: AsfarPalette.inset),
                    ),
                  ),
                ),
            ]),
          ),
        Expanded(
          child: f != null
              ? InteractiveViewer(transformationController: tc, minScale: 1, maxScale: 8, child: Center(child: Image.file(f)))
              : bad
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.image_not_supported_outlined, size: 34, color: Colors.white70),
                          const SizedBox(height: 12),
                          const Text(kQuoteOfflineLine, textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.8)),
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: () {
                              setState(() => failed.remove(cur));
                              _ensure(cur);
                            },
                            child: const Text('إعادة المحاولة'),
                          ),
                        ]),
                      ),
                    )
                  : const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white70))),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 8, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            IconButton(onPressed: f == null ? null : () => _zoomBy(1.4), icon: const Icon(Icons.zoom_in, color: Colors.white)),
            IconButton(onPressed: f == null ? null : () => _zoomBy(1 / 1.4), icon: const Icon(Icons.zoom_out, color: Colors.white)),
            TextButton(onPressed: f == null ? null : () => tc.value = Matrix4.identity(), child: const Text('الحجم الأصلي')),
            if (widget.withInsert)
              libBtn('إدراج', f == null ? null : () => Navigator.pop(context, true), accent: true),
          ]),
        ),
      ]),
    );
  }
}

/// نص «الصورة تحتاج إنترنت أول مرة» في مكان واحد.
const String kQuoteOfflineLine =
    'الصورة تحتاج إنترنت أول مرة. وصّل الإنترنت وافتحها مرة واحدة، وبعدها تُعرض بلا إنترنت.';

class _QuotePickDialog extends StatefulWidget {
  final QuotesCatalog cat;
  const _QuotePickDialog({required this.cat});
  @override
  State<_QuotePickDialog> createState() => _QuotePickDialogState();
}

class _QuotePickDialogState extends State<_QuotePickDialog> {
  String folderId = '';
  String path = '';
  String q = '';
  final TextEditingController ctl = TextEditingController();

  @override
  void dispose() {
    ctl.dispose();
    super.dispose();
  }

  QuoteFolder? get folder => widget.cat.folders.where((f) => f.id == folderId).firstOrNull;

  String folderNameOf(String id) => widget.cat.folders.where((f) => f.id == id).firstOrNull?.name.trim() ?? '';

  QuoteNode? _nodeAt(QuoteNode n, String p) {
    if (p.isEmpty) return n;
    if (n.path == p) return n;
    for (final c in n.children) {
      final k = _nodeAt(c, p);
      if (k != null) return k;
    }
    return null;
  }

  String caption(QuoteImage i) => [folderNameOf(i.folder), i.name].where((x) => x.trim().isNotEmpty).join(' · ');

  /// عنوان المعاينة: مسار الاقتباس داخل مجلده، فهو ما يميّزه (مثل «إستير/1»).
  String previewTitle(QuoteImage i) => [pathLabel(i), folderNameOf(i.folder)].where((x) => x.trim().isNotEmpty).join(' · ');

  /// ما يميّز الاقتباس داخل مجلده: مساره بلا اسم المجلد في أوّله (مثل «إستير/1»)،
  /// وإلا اسمه.
  String pathLabel(QuoteImage i) {
    final fn = folderNameOf(i.folder);
    var p = i.path.trim();
    if (fn.isNotEmpty && p.startsWith('$fn/')) p = p.substring(fn.length + 1);
    if (p.trim().isEmpty) p = i.name.trim();
    return p;
  }

  /// يفتح المعاينة الكبيرة، وإن ضُغط «إدراج» يعيد الوسم ويغلق المنتقي.
  Future<void> open(List<QuoteImage> imgs, QuoteImage start) async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => QuotePreviewPage(imgs: imgs, startId: start.id, caption: previewTitle),
    ));
    if (ok != true || !mounted) return;
    Navigator.pop(context, QuoteInsert.tokenFor(start, folderNameOf(start.folder)));
  }

  Widget card(Widget child, {VoidCallback? onTap}) => libCard(child: GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: child));

  /// بطاقة مجلد: غلافه واسمه وعدد صوره — نفس بطاقة تبويب «اقتباساتي».
  Widget folderCard(String name, String coverUrl, String coverId, int count, int subCount, VoidCallback onTap) {
    return card(
      LayoutBuilder(builder: (ctx, box) {
        final inner = coverUrl.isEmpty
            ? Container(color: AsfarPalette.inset, alignment: Alignment.center, child: Icon(Icons.folder_outlined, size: 32, color: AsfarPalette.muted))
            : QThumb(url: coverUrl, id: coverId);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: inner)),
          const SizedBox(height: 8),
          SizedBox(
            height: QuoteInsert.titleH,
            child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: QuoteInsert.countH,
            child: Text('$count صورة${subCount > 0 ? ' · $subCount مجلد' : ''}',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, height: 1.2, color: AsfarPalette.muted)),
          ),
        ]);
      }),
      onTap: onTap,
    );
  }

  /// بطاقة اقتباس: صورته المصغّرة واسمه ووسم مجلده.
  Widget imageCard(QuoteImage i, List<QuoteImage> siblings) {
    return card(
      LayoutBuilder(builder: (ctx, box) {
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: QThumb(url: i.url, id: i.id, cacheWidth: 400))),
          const SizedBox(height: 8),
          SizedBox(
            height: QuoteInsert.titleH,
            child: Text(pathLabel(i), maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: QuoteInsert.countH,
            child: Text(folderNameOf(i.folder), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, height: 1.2, color: AsfarPalette.muted)),
          ),
        ]);
      }),
      onTap: () => open(siblings, i),
    );
  }

  /// [shrink] للشبكة داخل تمرير عمودي (مجلد فيه مجلدات فرعية وصور): ترتفع بارتفاع
  /// محتواها ولا تصنع تمريرًا داخل تمرير.
  Widget grid(List<Widget> kids, double ratio, {bool shrink = false}) => GridView.count(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: ratio,
        padding: EdgeInsets.zero,
        shrinkWrap: shrink,
        physics: shrink ? const NeverScrollableScrollPhysics() : null,
        children: kids,
      );

  Widget muted(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted)),
      );

  Widget body() {
    final cat = widget.cat;
    if (q.isNotEmpty) {
      final l = q.toLowerCase();
      final hits = [
        for (final i in cat.images)
          if (i.name.toLowerCase().contains(l) || i.path.toLowerCase().contains(l) || folderNameOf(i.folder).toLowerCase().contains(l)) i
      ];
      if (hits.isEmpty) return Center(child: Text('لا نتائج', style: TextStyle(color: AsfarPalette.muted, fontSize: 12.5)));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        muted('${hits.length} اقتباسًا في كل المجلدات'),
        Expanded(child: grid([for (final i in hits) imageCard(i, hits)], .78)),
      ]);
    }
    final f = folder;
    if (f == null) {
      // المستوى الأول: مجلدات الكتالوج.
      if (cat.folders.isEmpty) return Center(child: Text('لا توجد مجلدات اقتباسات.', style: TextStyle(color: AsfarPalette.muted, fontSize: 12.5)));
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        muted('${cat.folders.length} مجلدًا و${cat.images.length} صورة. اضغط المجلد لترى صوره.'),
        Expanded(
          child: grid([
            for (final x in cat.folders)
              folderCard(
                x.name,
                x.cover.isNotEmpty ? x.cover : (cat.imagesOf(x.id).isNotEmpty ? cat.imagesOf(x.id).first.url : ''),
                'cover:${x.id}',
                x.count > 0 ? x.count : cat.deepImagesOf(x.id).length,
                cat.childrenOf(x.id).length,
                () => setState(() {
                  folderId = x.id;
                  path = '';
                }),
              ),
          ], .78),
        ),
      ]);
    }
    final root = cat.treeOf(f.id);
    final node = _nodeAt(root, path) ?? root;
    final imgs = node.images;
    final subs = node.children;
    final up = path.isEmpty
        ? ''
        : path.contains('/')
            ? path.substring(0, path.lastIndexOf('/'))
            : '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        libBtn(path.isEmpty ? '← المجلدات' : '← الأعلى', () {
          setState(() {
            if (path.isEmpty) {
              folderId = '';
            } else {
              path = up;
            }
          });
        }),
        Text(path.isEmpty ? f.name : node.name, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AsfarPalette.text)),
      ]),
      const SizedBox(height: 8),
      muted(subs.isEmpty
          ? '${node.deepCount} صورة'
          : '${node.deepCount} صورة في ${subs.length} مجلد${imgs.isNotEmpty ? '، و${imgs.length} منها هنا' : ''}'),
      Expanded(
        child: imgs.isEmpty && subs.isEmpty
            ? Center(child: Text('المجلد فارغ.', style: TextStyle(color: AsfarPalette.muted, fontSize: 12.5)))
            : SingleChildScrollView(
                child: Column(children: [
                  if (subs.isNotEmpty) ...[
                    grid([
                      for (final k in subs)
                        folderCard(k.name, k.cover?.url ?? '', k.cover?.id ?? 'node:${f.id}:${k.path}', k.deepCount, k.children.length,
                            () => setState(() => path = k.path)),
                    ], .78, shrink: true),
                    const SizedBox(height: 10),
                  ],
                  if (imgs.isNotEmpty) grid([for (final i in imgs) imageCard(i, imgs)], .78, shrink: true),
                ]),
              ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final f = folder;
    return AlertDialog(
      backgroundColor: AsfarPalette.card,
      title: Text(f == null ? 'إدراج من اقتباساتي' : 'إدراج من اقتباساتي · ${f.name}',
          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
      content: SizedBox(
        width: double.maxFinite,
        height: 430,
        child: Column(children: [
          TextField(
            controller: ctl,
            onChanged: (v) => setState(() => q = v.trim()),
            style: TextStyle(color: AsfarPalette.text, fontSize: 13),
            decoration: const InputDecoration(hintText: 'بحث في المجلدات والاقتباسات'),
          ),
          const SizedBox(height: 10),
          Expanded(child: body()),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
    );
  }
}
