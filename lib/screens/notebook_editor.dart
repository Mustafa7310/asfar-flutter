import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/at_insert.dart';
import '../core/light_menu.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import '../data/notebook_doc.dart';
import '../data/notebook_export.dart';
import 'notebook.dart' show NotebookStore;
import 'notebook_pages.dart';
import '../core/num_safe.dart';

/// محرّر البحث كما في الموقع: شريط تنسيق (لون الكلمات، تمييز، سميك، خط تحت، حجم
/// الخط، إضافة سطر، أرقام الصفحات، مرجع، صورة، موضع الصورة والتفافها، تراجع)،
/// وكتابة كتلةً كتلةً بلا فقدان أي تنسيق لم يُحرَّر.
class NotebookEditor extends StatefulWidget {
  final String? id;
  final Map<String, dynamic>? note;
  final String initialMode;
  const NotebookEditor({super.key, this.id, this.note, this.initialMode = 'note'});

  @override
  State<NotebookEditor> createState() => _NotebookEditorState();
}

class _NotebookEditorState extends State<NotebookEditor> {
  late final TextEditingController title, tags, author;
  late NbDoc doc;
  late String mode, color, authorPlace;
  late bool numbers;
  late double base;

  bool _bold = false, _underline = false;
  String? _color, _bg;
  double? _size;

  String? _id;
  int? _active;
  NbTextController? _activeCtl;
  int? _selImage;
  int? _focusUid;
  bool _busy = false;

  final List<String> _history = [];

  NbPageTheme get theme => NbPageTheme(
        bg: AsfarPalette.card,
        text: AsfarPalette.text,
        muted: AsfarPalette.muted,
        rule: AsfarPalette.border,
        base: base,
      );

  NbStyle get _typing => NbStyle(bold: _bold, underline: _underline, color: _color, bg: _bg, size: _size);

  static const _colors = ['#242424', '#2468cc', '#cf592c', '#22805d', '#8b51b6', '#bf397a', '#b48713', '#697480'];
  static const _highlights = ['#ffe48a', '#b8e4bd', '#bcd8ff', '#f4b6c8', '#dcc8f0'];
  static const _sizes = [14.0, 17.0, 20.0, 24.0, 30.0, 36.0];
  static const _edgeColors = ['#6876cd', '#4b9c7b', '#f97316', '#ef4444', '#eab308', '#22c55e', '#3b82f6', '#8b5cf6', '#ec4899'];

  @override
  void initState() {
    super.initState();
    _id = widget.id;
    final n = widget.note ?? <String, dynamic>{};
    title = TextEditingController(text: '${n['title'] ?? ''}');
    tags = TextEditingController(text: n['tags'] is List ? (n['tags'] as List).join('، ') : '');
    author = TextEditingController(text: '${n['author'] ?? ''}');
    mode = widget.note == null ? (widget.initialMode == 'research' ? 'research' : 'note') : ('${n['mode']}' == 'research' ? 'research' : 'note');
    color = RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch('${n['color'] ?? ''}') ? '${n['color']}' : '#6876cd';
    authorPlace = ['above', 'below', 'end'].contains(n['authorPlace']) ? '${n['authorPlace']}' : 'below';
    numbers = n['numbers'] != false;
    base = (n['baseFont'] is num ? asDouble(n['baseFont']) : 17).clamp(12.0, 30.0).toDouble();
    final pages = n['pages'] is List ? [for (final p in n['pages'] as List) '$p'] : <String>[''];
    doc = NbDoc.parse(pages);
    for (final b in doc.blocks) {
      final src = b.image?.src;
      if (src != null && src.isNotEmpty) NbImages.ensure(src);
    }
    NbImages.changed.addListener(_onImages);
  }

  @override
  void dispose() {
    NbImages.changed.removeListener(_onImages);
    title.dispose();
    tags.dispose();
    author.dispose();
    super.dispose();
  }

  void _onImages() {
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------------------
  // تراجع
  // ---------------------------------------------------------------------------

  void _snap() {
    final snapshot = doc.toPagesHtml().join('\u0000');
    if (_history.isNotEmpty && _history.last == snapshot) return;
    _history.add(snapshot);
    while (_history.length > 40) {
      _history.removeAt(0);
    }
  }

  void _undo() {
    if (_history.isEmpty) {
      _msg('لا يوجد ما يمكن التراجع عنه بعد.');
      return;
    }
    final last = _history.removeLast();
    setState(() {
      doc = NbDoc.parse(last.split('\u0000'));
      _active = null;
      _activeCtl = null;
      _selImage = null;
    });
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  // ---------------------------------------------------------------------------
  // الحفظ
  // ---------------------------------------------------------------------------

  Future<void> _save({bool close = true}) async {
    if (_busy) return;
    final all = await NotebookStore.load();
    final id = _id ?? 'nb_${DateTime.now().millisecondsSinceEpoch}';
    _id = id;
    final now = NotebookStore.nowIso();
    final n = Map<String, dynamic>.from(all[id] ?? {
      'schema': 'asfar-note',
      'version': 1,
      'id': id,
      'authorPlace': authorPlace,
      'paged': mode == 'research',
      'numbers': true,
      'shared': false,
      'created': now,
    });
    n['title'] = title.text.trim();
    n['mode'] = mode;
    n['color'] = color;
    n['author'] = author.text.trim();
    n['authorPlace'] = authorPlace;
    n['tags'] = tags.text.split(RegExp(r'[,،]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    n['paged'] = mode == 'research' ? true : (n['paged'] == true);
    n['numbers'] = numbers;
    n['baseFont'] = base;
    n['pages'] = doc.toPagesHtml();
    n['updated'] = now;
    all[id] = n;
    // تحذير صريح قبل أن يكبر الدفتر فوق حد المزامنة (لا قصّ ولا تصغير تلقائي).
    final projected = utf8.encode(jsonEncode(all)).length;
    if (projected > NotebookStore.syncBudget && mounted) {
      final go = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('الدفتر أكبر من حد المزامنة', style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
          content: Text(
            'حجم الدفتر ${NotebookStore.kb(projected)} وأعلى ما تقبله المزامنة ${NotebookStore.kb(NotebookStore.syncBudget)}. '
            'سيُحفظ على جهازك كما هو، لكن حفظه في حسابك سيتوقف حتى تحذف صورًا أو نصوصًا.',
            style: TextStyle(color: AsfarPalette.muted, height: 1.7, fontSize: 13),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('رجوع للتعديل')),
            TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ على الجهاز')),
          ],
        ),
      );
      if (go != true) return;
    }
    await NotebookStore.save(all);
    if (close && mounted) Navigator.pop(context, true);
  }

  Future<void> _export(String kind) async {
    await _save(close: false);
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      if (kind == 'pdf') {
        final (f, pages) = await NotebookExport.pdf(
          doc: doc,
          title: title.text,
          author: author.text,
          authorPlace: authorPlace,
          numbers: numbers,
          base: base,
        );
        final saved = await NotebookExport.saveToDevice(f, mime: 'application/pdf');
        if (!mounted) return;
        await NotebookExport.showSavedDialog(context, file: f, kind: 'PDF', saved: saved, pages: pages);
      } else if (kind == 'md') {
        final f = await NotebookExport.markdown(doc: doc, title: title.text, author: author.text);
        final saved = await NotebookExport.saveToDevice(f, mime: 'text/markdown');
        if (!mounted) return;
        await NotebookExport.showSavedDialog(context, file: f, kind: 'Markdown', saved: saved);
      } else {
        final all = await NotebookStore.load();
        final note = _id == null ? <String, dynamic>{'title': title.text} : (all[_id!] ?? <String, dynamic>{'title': title.text});
        final f = await NotebookExport.json(note: note, doc: doc);
        final saved = await NotebookExport.saveToDevice(f, mime: 'application/json');
        if (!mounted) return;
        await NotebookExport.showSavedDialog(context, file: f, kind: 'JSON', saved: saved);
      }
    } catch (e) {
      _msg('تعذّر التصدير: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------------------
  // أدوات التنسيق
  // ---------------------------------------------------------------------------

  void _applySel(NbStyle Function(NbStyle) f, {bool collapseIfNone = false}) {
    final ctl = _activeCtl;
    final i = _active;
    if (ctl == null || i == null || i >= doc.blocks.length) {
      if (collapseIfNone) _msg('اختر نصًا أولًا، أو اكتب بعد تفعيل الأداة.');
      return;
    }
    final sel = ctl.selection;
    if (!sel.isValid || sel.isCollapsed) {
      if (collapseIfNone) _msg('اختر نصًا لتطبيق التنسيق عليه، أو اكتب بعد تفعيل الأداة.');
      return;
    }
    _snap();
    final b = doc.blocks[i];
    b.spans = NbSpans.apply(b.spans, sel.start, sel.end, f);
    b.touch();
    setState(() {});
  }

  bool _selectionHas(bool Function(NbStyle) test) {
    final ctl = _activeCtl;
    final i = _active;
    if (ctl == null || i == null || i >= doc.blocks.length) return false;
    final sel = ctl.selection;
    if (!sel.isValid || sel.isCollapsed) return false;
    final part = NbSpans.slice(doc.blocks[i].spans, sel.start, sel.end);
    return part.isNotEmpty && part.every((s) => test(s.style));
  }

  void _toggleBold() {
    if (_selectionHas((s) => s.bold)) {
      _applySel((s) => s.copyWith(bold: false));
      return;
    }
    if (_selectionHas((s) => true)) {
      _applySel((s) => s.copyWith(bold: true));
      return;
    }
    setState(() => _bold = !_bold);
  }

  void _toggleUnderline() {
    if (_selectionHas((s) => s.underline)) {
      _applySel((s) => s.copyWith(underline: false));
      return;
    }
    if (_selectionHas((s) => true)) {
      _applySel((s) => s.copyWith(underline: true));
      return;
    }
    setState(() => _underline = !_underline);
  }

  void _setColor(String? c) {
    if (_selectionHas((s) => true)) {
      _applySel((s) => c == null ? s.copyWith(clearColor: true) : s.copyWith(color: c));
      return;
    }
    setState(() => _color = c);
  }

  void _setHighlight(String? c) {
    if (_selectionHas((s) => true)) {
      _applySel((s) => c == null ? s.copyWith(clearBg: true) : s.copyWith(bg: c));
      return;
    }
    setState(() => _bg = c);
  }

  void _setSize(double? v) {
    if (_selectionHas((s) => true)) {
      _applySel((s) => v == null ? s.copyWith(clearSize: true) : s.copyWith(size: v));
      return;
    }
    setState(() => _size = v);
  }

  void _clearTools() => setState(() {
        _bold = false;
        _underline = false;
        _color = null;
        _bg = null;
        _size = null;
      });

  void _addLine() {
    _snap();
    final at = (_active ?? doc.blocks.length - 1) + 1;
    final nb = NbBlock(kind: NbKind.paragraph)..dirty = true;
    setState(() {
      doc.blocks.insert(at.clamp(0, doc.blocks.length), nb);
      _focusUid = nb.uid;
      _active = at;
    });
  }

  Future<void> _toggleNumbers() async {
    setState(() => numbers = !numbers);
  }

  Future<void> _insertReference() async {
    final ctl = _activeCtl;
    if (ctl == null) {
      _msg('ضع المؤشر في نص البحث أولًا.');
      return;
    }
    final token = await AtInsert.pick(context);
    if (token == null || !mounted) return;
    final before = ctl.text;
    final pos = ctl.selection.isValid ? ctl.selection.end : before.length;
    ctl.value = TextEditingValue(
      text: before.replaceRange(pos, pos, token),
      selection: TextSelection.collapsed(offset: pos + token.length),
    );
    final after = ctl.text;
    final i = _active!;
    doc.blocks[i].spans = NbSpans.syncEdit(doc.blocks[i].spans, before, after, NbStyle.none);
    doc.blocks[i].touch();
    setState(() {});
  }

  /// ترميز الصورة PNG بعرض أقصى [width]، وإرجاع البايتات والعرض الفعلي.
  static Future<(Uint8List, double)?> _encodePng(Uint8List bytes, int width) async {
    try {
      var codec = await ui.instantiateImageCodec(bytes);
      var frame = await codec.getNextFrame();
      if (frame.image.width > width) {
        frame.image.dispose();
        codec.dispose();
        codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
        frame = await codec.getNextFrame();
      }
      final img = frame.image;
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      final w = img.width.toDouble();
      img.dispose();
      codec.dispose();
      if (png == null) return null;
      return (png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes), w);
    } catch (_) {
      return null;
    }
  }

  /// الصورة تُكبر الدفتر فوق حد المزامنة: نسأل صراحةً ولا نصغّر بلا إذن.
  Future<String?> _askBigImage(int addBytes, int projected) {
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('الصورة تكبّر الدفتر', style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
        content: Text(
          'تُضيف ${NotebookStore.kb(addBytes)}، فيصبح حجم دفترك ${NotebookStore.kb(projected)} '
          'وأعلى ما تقبله المزامنة ${NotebookStore.kb(NotebookStore.syncBudget)}. '
          'إن أضفتها كما هي فسيتوقف حفظ الدفتر في حسابك حتى تحذف صورًا.',
          style: TextStyle(color: AsfarPalette.muted, height: 1.7, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, 'shrink'), child: const Text('تصغير الصورة')),
          TextButton(onPressed: () => Navigator.pop(d, 'keep'), child: const Text('إضافة كما هي')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
        ],
      ),
    );
  }

  Future<void> _addImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
      final f = res == null || res.files.isEmpty ? null : res.files.first;
      final bytes = f?.bytes;
      if (bytes == null || bytes.isEmpty) return;
      var width = 1200;
      String? src;
      double? pct;
      while (true) {
        final enc = await _encodePng(bytes, width);
        if (enc == null) {
          _msg('تعذّر تحويل الصورة.');
          return;
        }
        final raw = enc.$1;
        if (raw.length > 3200000) {
          _msg('الصورة كبيرة على الحفظ داخل البحث. صغّرها أو صدّرها JPEG أولًا.');
          return;
        }
        final cand = 'data:image/png;base64,${base64Encode(raw)}';
        final cur = await NotebookStore.currentBytes();
        final projected = cur + cand.length;
        if (projected <= NotebookStore.syncBudget) {
          src = cand;
          pct = (enc.$2 / 700 * 100).clamp(10.0, 100.0);
          break;
        }
        final pick = await _askBigImage(cand.length, projected);
        if (pick == 'shrink' && width > 700) {
          width = 800;
          continue;
        }
        if (pick == 'keep') {
          src = cand;
          pct = (enc.$2 / 700 * 100).clamp(10.0, 100.0);
          break;
        }
        return;
      }
      final finalSrc = src;
      if (finalSrc == null) return;
      final block = NbBlock(kind: NbKind.image, dirty: true)
        ..image = NbImage(src: finalSrc, alt: f?.name ?? '', widthPct: pct ?? 100, align: 'center', wrap: false);
      _snap();
      final at = (_active ?? doc.blocks.length - 1) + 1;
      setState(() {
        doc.blocks.insert(at.clamp(0, doc.blocks.length), block);
        _selImage = doc.blocks.indexOf(block);
      });
      await NbImages.ensure(finalSrc);
      if (mounted) setState(() {});
    } catch (e) {
      _msg('تعذّر إضافة الصورة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int? get _imageTarget {
    if (_selImage != null && _selImage! < doc.blocks.length && doc.blocks[_selImage!].kind == NbKind.image) return _selImage;
    for (var i = doc.blocks.length - 1; i >= 0; i--) {
      if (doc.blocks[i].kind == NbKind.image) return i;
    }
    return null;
  }

  Future<void> _imageMenu(BuildContext anchor) async {
    final i = _imageTarget;
    if (i == null) {
      _msg('أضف صورة أولًا.');
      return;
    }
    final v = await showLightMenu<String>(anchor, [
      ('موضع الصورة: يمين', 'pos:right'),
      ('موضع الصورة: شمال', 'pos:left'),
      ('موضع الصورة: منتصف', 'pos:center'),
      ('مع التفاف النص', 'wrap:wrap'),
      ('ضمن السطر (بلا التفاف)', 'wrap:inline'),
    ]);
    if (v == null || !mounted) return;
    final im = doc.blocks[i].image!;
    _snap();
    setState(() {
      if (v.startsWith('pos:')) {
        im.align = v.substring(4);
      } else {
        im.wrap = v.endsWith('wrap');
        if (im.wrap && im.widthPct > 60) im.widthPct = 42;
      }
      doc.blocks[i].touch();
    });
  }

  Future<void> _colorSheet({required bool highlight}) async {
    final list = highlight ? _highlights : _colors;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: AsfarPalette.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: AsfarPalette.border)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(highlight ? 'تمييز الكلمات' : 'لون الكلمات', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final c in list)
                  GestureDetector(
                    onTap: () {
                      Navigator.pop(ctx);
                      if (highlight) {
                        _setHighlight(c);
                      } else {
                        _setColor(c);
                      }
                    },
                    child: Container(
                      width: 34, height: 34,
                      decoration: BoxDecoration(
                        color: Color((int.tryParse('FF${c.substring(1)}', radix: 16) ?? 0)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AsfarPalette.border),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  if (highlight) {
                    _setHighlight(null);
                  } else {
                    _setColor(null);
                  }
                },
                child: const Text('إلغاء'),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // البناء
  // ---------------------------------------------------------------------------

  Widget _tb(IconData icon, String tip, VoidCallback? onTap, {bool active = false}) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(11),
            child: Container(
              width: 38, height: 38, alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? AsfarPalette.accent.withValues(alpha: .18) : AsfarPalette.inset,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: active ? AsfarPalette.accent : AsfarPalette.border),
              ),
              child: Icon(icon, size: 19, color: active ? AsfarPalette.accentText : AsfarPalette.text),
            ),
          ),
        ),
      );

  Widget _toolbar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: AsfarPalette.bg,
        border: Border(top: BorderSide(color: AsfarPalette.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          _tb(Icons.undo, 'التراجع عن الخطوة السابقة', _undo),
          _tb(Icons.near_me_outlined, 'إيقاف أداة التنسيق', _clearTools, active: _bold || _underline || _color != null || _bg != null || _size != null),
          _tb(Icons.format_color_text, 'لون الكلمات', () => _colorSheet(highlight: false), active: _color != null),
          _tb(Icons.brush_outlined, 'تمييز الكلمات', () => _colorSheet(highlight: true), active: _bg != null),
          _tb(Icons.format_bold, 'زيادة السمك', _toggleBold, active: _bold),
          _tb(Icons.format_underlined, 'خط تحت الكلمات', _toggleUnderline, active: _underline),
          Builder(
            builder: (b) => _tb(Icons.format_size, 'حجم الخط', () async {
              final v = await showLightMenu<double>(b, [for (final s in _sizes) ('${s.round()} px', s), ('الافتراضي', 0)], selected: _size);
              if (v == null) return;
              _setSize(v == 0 ? null : v);
            }, active: _size != null),
          ),
          _tb(Icons.add, 'إضافة سطر', _addLine),
          _tb(Icons.numbers, 'إظهار أو إخفاء أرقام الصفحات', _toggleNumbers, active: numbers),
          _tb(Icons.link, 'إدراج مرجع أو رابط', _insertReference),
          _tb(Icons.image_outlined, 'إضافة صورة', _busy ? null : _addImage),
          Builder(builder: (b) => _tb(Icons.wrap_text, 'موضع الصورة والتفاف النص', () => _imageMenu(b))),
        ]),
      ),
    );
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13),
        filled: true,
        fillColor: AsfarPalette.inset,
        contentPadding: const EdgeInsets.all(12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
      );

  Widget _meta() {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          controller: title,
          style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 17, fontWeight: FontWeight.w700, color: AsfarPalette.text),
          decoration: _dec('عنوان البحث'),
        ),
        const SizedBox(height: 8),
        TextField(controller: author, style: TextStyle(fontSize: 13.5, color: AsfarPalette.text), decoration: _dec('اسم الكاتب')),
        const SizedBox(height: 8),
        Row(children: [
          Builder(
            builder: (b) => GestureDetector(
              onTap: () async {
                final v = await showLightMenu<String>(b, [
                  ('مكان اسم الكاتب: فوق العنوان', 'above'),
                  ('مكان اسم الكاتب: تحت العنوان', 'below'),
                  ('مكان اسم الكاتب: آخر البحث', 'end'),
                ], selected: authorPlace);
                if (v != null) setState(() => authorPlace = v);
              },
              child: Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(11), border: Border.all(color: AsfarPalette.border)),
                child: Text(
                  authorPlace == 'above' ? 'اسم الكاتب: فوق العنوان' : (authorPlace == 'end' ? 'اسم الكاتب: آخر البحث' : 'اسم الكاتب: تحت العنوان'),
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.text),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          for (final m in [('note', 'ملاحظة'), ('research', 'بحث/مقال')])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: GestureDetector(
                onTap: () => setState(() => mode = m.$1),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: mode == m.$1 ? AsfarPalette.accent : AsfarPalette.inset,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: mode == m.$1 ? AsfarPalette.accent : AsfarPalette.border),
                  ),
                  child: Text(m.$2, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: mode == m.$1 ? AsfarPalette.onAccent : AsfarPalette.text)),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        TextField(controller: tags, style: TextStyle(fontSize: 13, color: AsfarPalette.text), decoration: _dec('التصنيف — مثال: أفكار، دراسة')),
        const SizedBox(height: 10),
        Row(children: [
          Text('لون الحواف', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 30,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final c in _edgeColors)
                  GestureDetector(
                    onTap: () => setState(() => color = c),
                    child: Container(
                      width: 26, height: 26,
                      margin: const EdgeInsetsDirectional.only(end: 6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color((int.tryParse('FF${c.substring(1)}', radix: 16) ?? 0)),
                        border: Border.all(color: color == c ? AsfarPalette.text : Colors.transparent, width: 3),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      ]),
    );
  }

  Widget _sheet() {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 18),
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
      decoration: BoxDecoration(
        color: AsfarPalette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AsfarPalette.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < doc.blocks.length; i++) _blockWidget(i),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: _addLine,
          child: Container(
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(11)),
            child: Text('إضافة سطر ＋', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
          ),
        ),
      ]),
    );
  }

  Widget _blockWidget(int i) {
    final b = doc.blocks[i];
    if (b.kind == NbKind.image) return _imageBlock(i, b);
    if (b.kind == NbKind.table) return _tableBlock(b);
    if (b.kind == NbKind.rule) {
      return Container(margin: const EdgeInsets.symmetric(vertical: 10), height: 1, color: AsfarPalette.border);
    }
    if (b.kind == NbKind.raw) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10), border: Border.all(color: AsfarPalette.border)),
        child: Text(
          'عنصر محفوظ كما هو من الموقع${b.text.trim().isEmpty ? '' : ': ${b.text.trim()}'}',
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted),
        ),
      );
    }
    final st = NbLayout.blockStyle(b, theme);
    final isList = b.kind == NbKind.bullet || b.kind == NbKind.number;
    final field = _BlockField(
      key: ValueKey(b.uid),
      block: b,
      theme: theme,
      typing: _typing,
      autofocus: _focusUid == b.uid,
      style: TextStyle(
        fontFamily: st.bold && (b.kind == NbKind.h1 || b.kind == NbKind.h2 || b.kind == NbKind.h3) ? 'AsfarMessiri' : null,
        fontSize: st.size ?? base,
        height: b.kind == NbKind.pre ? 1.6 : 1.85,
        color: AsfarPalette.text,
        fontWeight: st.bold ? FontWeight.w700 : FontWeight.w400,
      ),
      align: switch (b.align) {
        'center' => TextAlign.center,
        'left' => TextAlign.left,
        'justify' => TextAlign.justify,
        'right' => TextAlign.right,
        _ => TextAlign.start,
      },
      onSpans: (spans) {
        b.spans = spans;
        b.dirty = true;
      },
      onFocus: (ctl) {
        _activeCtl = ctl;
        if (_active != i) {
          _snap();
          setState(() => _active = i);
        }
      },
    );
    final content = isList
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              width: 24,
              child: Padding(
                padding: EdgeInsets.only(top: base * .35),
                child: Text(
                  b.kind == NbKind.number ? '${Personal.arNum(b.listNumber)}.' : '•',
                  style: TextStyle(fontSize: base * .9, color: AsfarPalette.muted),
                ),
              ),
            ),
            Expanded(child: field),
          ])
        : field;
    if (b.kind == NbKind.quote) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsetsDirectional.only(start: 10),
        decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: AsfarPalette.muted, width: 3))),
        child: content,
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(start: isList ? b.indent * 16 : 0, bottom: isList ? 4 : 8),
      child: content,
    );
  }

  Widget _imageBlock(int i, NbBlock b) {
    final im = b.image!;
    final img = NbImages.get(im.src);
    final selected = _selImage == i;
    final child = img == null
        ? Container(
            height: 110,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
            child: Text(
              NbImages.isPlaceholder(im.src) ? 'صورة محفوظة من الموقع' : (NbImages.failed(im.src) ? 'تعذّر عرض الصورة' : 'جارٍ تحضير الصورة'),
              style: TextStyle(fontSize: 12, color: AsfarPalette.muted),
            ),
          )
        : RawImage(image: img, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
    return GestureDetector(
      onTap: () => setState(() => _selImage = i),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? AsfarPalette.accent : Colors.transparent, width: 2),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FractionallySizedBox(
            widthFactor: (im.widthPct / 100).clamp(.1, 1),
            alignment: im.align == 'left' ? Alignment.centerLeft : (im.align == 'center' ? Alignment.center : Alignment.centerRight),
            child: child,
          ),
          if (im.wrap)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('مع التفاف النص', style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
            ),
        ]),
      ),
    );
  }

  Widget _tableBlock(NbBlock b) {
    final rows = b.rows ?? const <List<String>>[];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(border: Border.all(color: AsfarPalette.border), borderRadius: BorderRadius.circular(8)),
      child: Column(children: [
        for (var r = 0; r < rows.length; r++)
          Container(
            decoration: BoxDecoration(border: r == rows.length - 1 ? null : Border(bottom: BorderSide(color: AsfarPalette.border))),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(children: [
              for (final c in rows[r])
                Expanded(
                  child: Text(
                    c,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      color: AsfarPalette.text,
                      fontWeight: b.headerRow && r == 0 ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          title: const Text('الكتابة', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 17)),
          leading: IconButton(
            tooltip: 'العودة إلى النوتة',
            onPressed: () async {
              await _save();
            },
            icon: Icon(Icons.arrow_forward, color: AsfarPalette.text),
          ),
          actions: [
            if (mode == 'research')
              Builder(
                builder: (b) => IconButton(
                  tooltip: 'تصدير البحث',
                  onPressed: _busy
                      ? null
                      : () async {
                          final v = await showLightMenu<String>(b, [('PDF', 'pdf'), ('Markdown', 'md'), ('JSON', 'json')]);
                          if (v != null) await _export(v);
                        },
                  icon: Icon(Icons.ios_share, color: AsfarPalette.text),
                ),
              ),
            IconButton(
              tooltip: 'حفظ',
              onPressed: _busy ? null : () => _save(),
              icon: _busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(Icons.check, color: AsfarPalette.text),
            ),
          ],
        ),
        body: ListView(
          padding: EdgeInsets.zero,
          children: [_meta(), _sheet()],
        ),
        bottomNavigationBar: SafeArea(top: false, child: _toolbar()),
      ),
    );
  }
}

/// حقل كتابة يحفظ أنماط النص: النص الجديد يأخذ نمط الكتابة الحالي، والتنسيق لا يضيع.
class _BlockField extends StatefulWidget {
  final NbBlock block;
  final NbPageTheme theme;
  final TextStyle style;
  final TextAlign align;
  final NbStyle typing;
  final bool autofocus;
  final ValueChanged<List<NbSpan>> onSpans;
  final ValueChanged<NbTextController> onFocus;

  const _BlockField({
    super.key,
    required this.block,
    required this.theme,
    required this.style,
    required this.align,
    required this.typing,
    required this.onSpans,
    required this.onFocus,
    this.autofocus = false,
  });

  @override
  State<_BlockField> createState() => _BlockFieldState();
}

class _BlockFieldState extends State<_BlockField> {
  late final NbTextController ctl;
  late final FocusNode _focus;
  late String _text;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    ctl = NbTextController(widget.block.spans, widget.theme);
    _text = ctl.text;
    _focus = FocusNode();
    _focus.addListener(() {
      if (_focus.hasFocus) widget.onFocus(ctl);
    });
  }

  @override
  void didUpdateWidget(covariant _BlockField old) {
    super.didUpdateWidget(old);
    if (!identical(widget.block.spans, ctl.spans)) {
      ctl.spans = widget.block.spans;
      _text = ctl.text;
    }
  }

  @override
  void dispose() {
    ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String v) {
    if (v == _text) return;
    final spans = NbSpans.syncEdit(ctl.spans, _text, v, widget.typing);
    ctl.spans = spans;
    _text = v;
    widget.onSpans(spans);
    _maybeAt();
  }

  Future<void> _maybeAt() async {
    if (_picking) return;
    final sel = ctl.selection;
    if (!sel.isValid) return;
    final caret = sel.baseOffset;
    final v = ctl.text;
    if (caret < 1 || caret > v.length) return;
    if (!RegExp(r'(?:^|\s)@$').hasMatch(v.substring(0, caret))) return;
    _picking = true;
    try {
      final token = await AtInsert.pick(context);
      if (token == null || !mounted) return;
      final before = ctl.text;
      AtInsert.commit(ctl, caret - 1, token);
      final after = ctl.text;
      final spans = NbSpans.syncEdit(ctl.spans, before, after, NbStyle.none);
      ctl.spans = spans;
      _text = after;
      widget.onSpans(spans);
    } finally {
      _picking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: ctl,
      focusNode: _focus,
      autofocus: widget.autofocus,
      minLines: 1,
      maxLines: null,
      keyboardType: TextInputType.multiline,
      textAlign: widget.align,
      textDirection: TextDirection.rtl,
      style: widget.style,
      onChanged: _changed,
      decoration: InputDecoration.collapsed(
        hintText: widget.block.kind == NbKind.h1 ? 'عنوان البحث' : 'اكتب هنا — اكتب @ لإدراج شاهد أو مصدر',
        hintStyle: TextStyle(fontSize: widget.style.fontSize, color: AsfarPalette.muted.withValues(alpha: .6)),
      ),
    );
  }
}

/// حامل النص مع أنماطه: يبني النص المنسّق من قائمة الأنماط عند كل رسم.
class NbTextController extends TextEditingController {
  List<NbSpan> spans;
  final NbPageTheme theme;

  NbTextController(this.spans, this.theme) : super(text: NbSpans.text(spans));

  void setSpans(List<NbSpan> s) {
    spans = s;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    // لو اختلف النص لحظةً عن الأنماط (إدراج رمز مثلًا) يُرسم النص الخالص ثم يعود منسّقًا.
    if (NbSpans.text(spans) != value.text) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final span = nbInlineSpans(spans, style ?? const TextStyle(), theme);
    return span is TextSpan ? span : TextSpan(style: style, children: [span]);
  }
}
