import 'dart:convert';
import 'dart:io';
import 'book_viewer.dart';
import 'pdf_marks.dart';
import 'library_cards.dart';
import '../core/abd_inbound.dart';
import 'abd.dart' show AbdAttachment;
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pdfrx/pdfrx.dart';
import 'dart:ui' as ui;
import 'package:url_launcher/url_launcher.dart';
import '../core/light_menu.dart';
import '../core/file_names.dart';
import '../core/theme.dart';
import '../core/resume_card.dart';
import '../data/library_store.dart';
import '../data/quotes_catalog.dart';
import '../core/iter.dart';
import '../core/log.dart';
import 'library_catalog.dart';
import '../core/num_safe.dart';

/// المكتبة: كتبي (nested folders of files), فيديوهاتي (links with title/thumbnail), اقتباساتي (image folders).
/// Mirrors the web "p99" library. Data keys: asfar_library_v1 / asfar_videos_v1 / asfar_quotes_v1 (see LibraryStore).
class LibraryScreen extends StatefulWidget {
  final VoidCallback onBack;
  final VoidCallback? onSendToAbd;
  /// تبويب البداية: 0 كتبي، 1 فيديوهاتي، 2 اقتباساتي (من إشعار مثلًا).
  final int initialTab;
  /// مكتبة تُفتح في الكتالوج بعد التحميل (من إشعار).
  final String initialEntry;
  const LibraryScreen({super.key, required this.onBack, this.onSendToAbd, this.initialTab = 0, this.initialEntry = ''});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const tabs = ['كتبي', 'فيديوهاتي', 'اقتباساتي'];
  static const colors = ['#f97316', '#ef4444', '#eab308', '#22c55e', '#14b8a6', '#3b82f6', '#8b5cf6', '#ec4899'];

  int tab = 0;
  /// في «كتبي»: الكتالوج الجديد أولًا، والملفات المحفوظة على الجهاز بجانبه.
  bool catalogView = true;
  Map<String, dynamic> vd = {'folders': [], 'items': []};
  Map<String, dynamic> qd = {'folders': [], 'images': []};
  Map<String, dynamic> ld = {'folders': [], 'files': []};
  final vthumb = <String, File>{}, qimg = <String, File>{}, bthumb = <String, File>{}, libpic = <String, File>{};

  String msg = '';
  bool busy = false;
  String confirm = '';
  bool menu = false;
  String lf = '', bcat = '';
  String vf = '', vcat = '';
  String qf = '', qcat = '';
  /// كتالوج الاقتباسات الأونلاين (مجلدات وصور تُحمَّل عند الطلب)، والمجلد المفتوح منه.
  QuotesCatalog qcat0 = const QuotesCatalog([], [], origin: 'none');
  String qcatFolder = '';
  /// المجلد الفرعي المفتوح داخل مجلد الاقتباسات (مسار الصور نفسه).
  String qcatPath = '';
  /// مجلدات الاقتباسات المنزَّلة كاملة (تُفتح بلا إنترنت).
  final Set<String> qoff = {};
  /// تقدّم تنزيل كل مجلد: id => (تم، الكل).
  final Map<String, (int, int)> qprog = {};
  final burl = TextEditingController(), vurl = TextEditingController(), qurl = TextEditingController();

  /// أوضاع العرض: قائمة أو شبكة، محفوظة على الجهاز، ومستقلة لكل قسم
  /// (كتبي: المكتبات، فيديوهاتي: القوائم، اقتباساتي: المجلدات).
  bool lgrid = false, vgrid = true, qgrid = true;

  Future<void> _loadViewModes() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('asfar_view_mode_v1');
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map;
      if (!mounted) return;
      setState(() {
        lgrid = m['l'] == true;
        vgrid = m['v'] != false;
        qgrid = m['q'] != false;
      });
    } catch (e) {
      quietCatch(e);
    }
  }

  /// كتالوج الاقتباسات: من الجهاز فورًا، ثم يُحدَّث من الشبكة في الخلفية.
  Future<void> _loadQuotesCatalog() async {
    final c = await QuotesCatalog.load();
    if (!mounted) return;
    setState(() => qcat0 = c);
  }

  Future<void> _setViewMode(String k, bool grid) async {
    setState(() {
      if (k == 'l') {
        lgrid = grid;
      } else if (k == 'v') {
        vgrid = grid;
      } else {
        qgrid = grid;
      }
    });
    final p = await SharedPreferences.getInstance();
    await p.setString('asfar_view_mode_v1', jsonEncode({'l': lgrid, 'v': vgrid, 'q': qgrid}));
  }

  /// زر تبديل العرض: حبة كاملة بارتفاع ٣٦ وأيقونة ونص، فلا يُقطع ولا يضيع
  /// وسط الأزرار، ومقاس لمسه واضح.
  Widget _viewBtn(String k, bool grid) => Semantics(
        button: true,
        label: grid ? 'عرض قائمة' : 'عرض شبكة',
        child: GestureDetector(
          onTap: () => _setViewMode(k, !grid),
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AsfarPalette.inset,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AsfarPalette.border),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(grid ? Icons.view_list_outlined : Icons.grid_view_outlined, size: 17, color: AsfarPalette.text),
              const SizedBox(width: 6),
              Text(grid ? 'قائمة' : 'شبكة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ]),
          ),
        ),
      );

  Widget _flow(List<Widget> kids, {required bool grid, double ratio = .8}) => grid
      ? _grid(kids, ratio: ratio)
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final k in kids) Padding(padding: const EdgeInsets.only(bottom: 8), child: k)]);

  @override
  void initState() {
    super.initState();
    if (widget.initialTab > 0 && widget.initialTab < tabs.length) {
      tab = widget.initialTab;
      if (tab == 2) catalogView = false;
    }
    if (widget.initialEntry.isNotEmpty) {
      tab = 0;
      catalogView = true;
    }
    _load();
    _loadViewModes();
    _loadQuotesCatalog();
    _loadQOffline();
  }

  @override
  void dispose() {
    burl.dispose();
    vurl.dispose();
    qurl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    vd = await LibraryStore.readVideos();
    qd = await LibraryStore.readQuotes();
    ld = await LibraryStore.readLibrary();
    vthumb.clear();
    qimg.clear();
    bthumb.clear();
    libpic.clear();
    for (final i in _l(vd['items'])) {
      final f = await LibraryStore.getBlob('thumb', i['id']);
      if (f != null) vthumb[i['id']] = f;
    }
    for (final f in _l(vd['folders'])) {
      final t = await LibraryStore.getBlob('bthumb', 'pl:${f['id']}');
      if (t != null) vthumb['pl:${f['id']}'] = t;
    }
    for (final i in _l(qd['images'])) {
      final f = await LibraryStore.getBlob('img', i['id']);
      if (f != null) qimg[i['id']] = f;
    }
    for (final i in _l(ld['files'])) {
      if (i['th'] == true) {
        final f = await LibraryStore.getBlob('bthumb', i['id']);
        if (f != null) bthumb[i['id']] = f;
      } else if (LibraryStore.ext('${i['name']}') == 'epub') {
        // ملف epub بلا مصغّرة: أول صورة في الكتاب هي غلافه.
        final book = await LibraryStore.getBlob('book', i['id']);
        if (book != null) {
          try {
            final chapters = await parseEpub(await book.readAsBytes(), '${i['name']}');
            Uint8List? t;
            for (final c in chapters) {
              for (final b in c.blocks) {
                if (b.image != null && b.image!.isNotEmpty) {
                  t = b.image;
                  break;
                }
              }
              if (t != null) break;
            }
            if (t != null) {
              await LibraryStore.putBlob('bthumb', i['id'], t);
              bthumb[i['id']] = await LibraryStore.blobFile('bthumb', i['id']);
              i['th'] = true;
              await LibraryStore.writeLibrary(ld);
            }
          } catch (e) {
            quietCatch(e);
          }
        }
      } else if (LibraryStore.ext('${i['name']}') == 'pdf') {
        // ملفات أقدم بلا مصغّرة: توليد كسول من الصفحة الأولى
        final book = await LibraryStore.getBlob('book', i['id']);
        if (book != null) {
          final t = await pdfThumb(book);
          if (t != null) {
            await LibraryStore.putBlob('bthumb', i['id'], t);
            bthumb[i['id']] = await LibraryStore.blobFile('bthumb', i['id']);
            i['th'] = true;
          }
        }
      }
    }
    for (final i in _l(ld['folders'])) {
      if (i['pic'] == true) {
        final f = await LibraryStore.getBlob('bthumb', 'lib:${i['id']}');
        if (f != null) libpic[i['id']] = f;
      }
    }
    imageCache.clear();
    imageCache.clearLiveImages();
    if (mounted) setState(() {});
  }

  List<Map<String, dynamic>> _l(dynamic x) => (x as List).cast<Map<String, dynamic>>();
  Color _hex(String h) => Color((int.tryParse('FF${h.substring(1)}', radix: 16) ?? 0));
  void _say(String m) => setState(() => msg = m);

  // ---------- shared widgets ----------
  Widget _btn(String label, VoidCallback? onTap, {bool accent = false, Color? fg}) =>
      libBtn(label, onTap, accent: accent, fg: fg);

  Widget _icon(IconData i, VoidCallback onTap, {Color? color, String? tip}) => IconButton(
        onPressed: onTap,
        tooltip: tip,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
        icon: Icon(i, size: 18, color: color ?? AsfarPalette.text),
      );

  Widget _muted(String t) => Padding(padding: const EdgeInsets.only(top: 6, bottom: 6), child: Text(t, style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)));

  Widget _tag(String t) => Container(
        margin: const EdgeInsetsDirectional.only(end: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: AsfarPalette.diffBg, borderRadius: BorderRadius.circular(999)),
        child: Text(t, style: TextStyle(fontSize: 11.5, color: AsfarPalette.diffFg)),
      );

  Widget _field(TextEditingController c, String hint, {bool ltr = false}) => SizedBox(
        height: 42,
        child: TextField(
          controller: c,
          textDirection: ltr ? TextDirection.ltr : null,
          style: TextStyle(fontSize: 15.2, color: AsfarPalette.text),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 14),
            filled: true,
            fillColor: AsfarPalette.inset,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AsfarPalette.border)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: AsfarPalette.border)),
          ),
        ),
      );

  Widget _chips(List<String> cats, String cur, void Function(String) on, {String all = 'الكل'}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in ['', ...cats])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: GestureDetector(
                  onTap: () => on(c),
                  child: IntrinsicWidth(child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: cur == c ? AsfarPalette.text : Colors.transparent, borderRadius: BorderRadius.circular(999), border: cur == c ? null : Border.all(color: AsfarPalette.border)),
                    child: Text(c.isEmpty ? all : c, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cur == c ? AsfarPalette.bg : AsfarPalette.muted)),
                  )),
                ),
              ),
          ]),
        ),
      );

  /// إطار البطاقة من المكوّن المشترك نفسه الذي تستعمله مكتبة الكتالوج.
  Widget _card(Widget child, {String? color, VoidCallback? onTap}) =>
      libCard(child: child, colorHex: color, onTap: onTap);

  Widget _placeholder(String title, String src) => Container(
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFFF97316)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
        alignment: Alignment.center,
        child: Text((src.isEmpty ? '؟' : src.substring(0, 1)).toUpperCase(), style: const TextStyle(fontSize: 40, color: Colors.white, fontWeight: FontWeight.w700)),
      );

  Widget _grid(List<Widget> kids, {double ratio = .8}) => GridView.count(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: ratio,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: kids,
      );

  Future<String?> _ask(String title, {String initial = '', String hint = ''}) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text(title, style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
        content: TextField(controller: c, autofocus: true, maxLength: 60, style: TextStyle(color: AsfarPalette.text), decoration: InputDecoration(hintText: hint)),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')), TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ'))],
      ),
    );
    return (r == null || r.isEmpty) ? null : r;
  }

  Widget _swatches(String cur, void Function(String) on) => Wrap(spacing: 6, runSpacing: 6, children: [
        for (final c in ['', ...colors])
          GestureDetector(
            onTap: () => on(c),
            child: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(shape: BoxShape.circle, color: c.isEmpty ? AsfarPalette.inset : _hex(c), border: Border.all(color: cur == c ? AsfarPalette.text : Colors.transparent, width: 3)),
            ),
          ),
      ]);

  // ================= books =================
  /// «اقتباساتي» ليس مكتبة كتب: له تبويبه، فلا يظهر بين مجلدات «كتبي».
  bool _isQuotesFolder(Map f) => '${f['name'] ?? ''}'.trim() == 'اقتباساتي';

  List<Map<String, dynamic>> _lf(String parent) => _l(ld['folders'])
      .where((f) => (f['parent'] ?? '') == parent && (parent.isNotEmpty || !_isQuotesFolder(f)))
      .toList();
  List<String> _cats(Map f) => (f['cats'] is List && (f['cats'] as List).isNotEmpty) ? [for (final x in f['cats']) x.toString()] : ((f['cat'] ?? '').toString().isNotEmpty ? [f['cat'].toString()] : <String>[]);
  List<String> _descend(String id) => [id, for (final f in _lf(id)) ..._descend(f['id'])];
  List<Map<String, dynamic>> _folderPath(String id) {
    final out = <Map<String, dynamic>>[];
    Map<String, dynamic>? c = _l(ld['folders']).where((f) => f['id'] == id).firstOrNull;
    var n = 0;
    while (c != null && n++ < 30) {
      out.insert(0, c);
      final par = c['parent'];
      c = _l(ld['folders']).where((f) => f['id'] == par).firstOrNull;
    }
    return out;
  }

  String _counts(String id) => '${_l(ld['files']).where((x) => x['folder'] == id).length} ملف · ${_lf(id).length} مجلد';

  Future<void> _addBook(String folder, String name, {Uint8List? bytes, String? path}) async {
    final id = LibraryStore.uid();
    final rec = <String, dynamic>{'id': id, 'folder': folder, 'name': name, 'size': 0, 'at': DateTime.now().millisecondsSinceEpoch, 'th': false};
    if (bytes != null) {
      await LibraryStore.putBlob('book', id, bytes);
      rec['size'] = bytes.length;
    } else {
      await LibraryStore.putBlobFromFile('book', id, path!);
      rec['size'] = await File(path).length();
    }
    if (LibraryStore.ext(name) == 'cbz') {
      try {
        final data = bytes ?? await File(path!).readAsBytes();
        final t = await LibraryStore.coverOf(data, 'cbz');
        if (t != null) {
          await LibraryStore.putBlob('bthumb', id, t);
          rec['th'] = true;
        }
      } catch (e) { quietCatch(e); }
    } else if (LibraryStore.ext(name) == 'pdf') {
      // مصغّرة PDF: الصفحة الأولى مرسومة محليًا (pdfrx)
      final t = await pdfThumb(await LibraryStore.blobFile('book', id));
      if (t != null) {
        await LibraryStore.putBlob('bthumb', id, t);
        rec['th'] = true;
      }
    }
    (ld['files'] as List).add(rec);
  }

  Future<void> _pickBooks() async {
    setState(() => menu = false);
    final r = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (r == null) return;
    setState(() { busy = true; msg = 'جارٍ إضافة الملفات…'; });
    var n = 0;
    for (final f in r.files) {
      if (f.path == null) continue;
      try {
        await _addBook(lf, f.name, path: f.path);
        n++;
      } catch (e) { quietCatch(e); }
    }
    await LibraryStore.writeLibrary(ld);
    busy = false;
    msg = 'أُضيف $n ملف.';
    await _load();
  }

  Future<void> _pickArchive() async {
    setState(() => menu = false);
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['zip', 'cbz', 'tar', 'tgz', 'gz', '7z', 'rar']);
    final f = r?.files.single;
    if (f == null || f.path == null) return;
    try {
      await _importArchive(await File(f.path!).readAsBytes(), f.name);
    } catch (e) {
      busy = false;
      _say(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _importArchive(Uint8List data, String fileName) async {
    setState(() { busy = true; msg = 'جارٍ فك الأرشيف وحفظ الملفات…'; });
    final a = await LibraryStore.readArchive(data, fileName, RegExp(r'.'));
    Map<String, dynamic> mk(String name, String parent) {
      var f = _l(ld['folders']).where((x) => (x['parent'] ?? '') == parent && x['name'] == name).firstOrNull;
      if (f == null) {
        f = {'id': LibraryStore.uid(), 'name': name, 'parent': parent};
        (ld['folders'] as List).add(f);
      }
      return f;
    }

    final root = mk(a.name.isEmpty ? 'أرشيف' : a.name, lf);
    var n = 0, bad = 0;
    for (final f in a.files) {
      try {
        final parts = f.path.split('/').where((s) => s.isNotEmpty).toList();
        final nm = parts.removeLast();
        var par = root['id'] as String;
        for (final p in parts) {
          par = mk(p, par)['id'] as String;
        }
        await _addBook(par, nm, bytes: f.bytes);
        n++;
      } catch (_) {
        bad++;
      }
    }
    await LibraryStore.writeLibrary(ld);
    lf = root['id'] as String;
    busy = false;
    msg = 'أُنشئ المجلد «${root['name']}» بـ $n ملف${(bad + a.skipped) > 0 ? ' (تخطّي ${bad + a.skipped})' : ''}';
    await _load();
  }

  Future<void> _bookLink() async {
    final u = burl.text.trim(), bad = LibraryStore.linkNote(u);
    if (bad.isNotEmpty) return _say(bad);
    setState(() { busy = true; msg = 'جارٍ التنزيل من الرابط…'; });
    try {
      final r = await LibraryStore.fetchLink(u);
      var name = r.name;
      if (!RegExp(r'\.[a-z0-9]{1,6}$', caseSensitive: false).hasMatch(name) && r.type.contains('pdf')) name += '.pdf';
      await _addBook(lf, name, bytes: r.bytes);
      await LibraryStore.writeLibrary(ld);
      burl.clear();
      msg = 'أُضيف الملف «$name».';
    } catch (e) {
      msg = LibraryStore.linkFail(e);
    }
    busy = false;
    await _load();
  }

  Future<void> _openBook(Map<String, dynamic> f, {int? page}) async {
    final file = await LibraryStore.getBlob('book', f['id']);
    if (file == null) return _say('الملف غير موجود على الجهاز.');
    final e = LibraryStore.ext(f['name']);
    if (!mounted) return;
    if (RegExp(r'^(jpe?g|png|webp|gif|bmp)$').hasMatch(e)) {
      LibraryLast.save(f['id'].toString(), f['name'].toString(), 1);
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ViewerPage(title: f['name'], child: InteractiveViewer(maxScale: 6, child: Center(child: Image.file(file))))));
    } else if (RegExp(r'^(txt|md|csv|json|xml|log|srt)$').hasMatch(e)) {
      LibraryLast.save(f['id'].toString(), f['name'].toString(), 1);
      final t = await file.readAsString();
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ViewerPage(title: f['name'], child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: SelectableText(t, style: TextStyle(fontSize: 16, height: 1.8, color: AsfarPalette.text))))));
    } else if (e == 'pdf') {
      // الكتب تُعرض داخل التطبيق (pdfrx)
      final fid = f['id'].toString(), fname = f['name'].toString();
      await LibraryLast.save(fid, fname, page ?? 1);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ViewerPage(
          title: f['name'],
          child: PdfMarkViewer(
            path: file.path,
            bookId: fid,
            title: fname,
            initialPage: page ?? 1,
            onPage: (n) => LibraryLast.save(fid, fname, n),
            onSendPage: widget.onSendToAbd == null ? null : (png, pn) async {
              AbdInbound.enqueueAttachment(AbdAttachment(name: 'صفحة $pn من $fname', type: 'image', dataUrl: 'data:image/png;base64,${base64Encode(png)}'));
              Navigator.of(context).pop();
              widget.onSendToAbd!();
            },
          ))));
      if (mounted) setState(() {});
    } else if (opensInApp(f['name'].toString())) {
      // epub وdocx وcbz تُفتح داخل التطبيق لا في تطبيق خارجي.
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => BookViewerPage(path: file.path, title: f['name'].toString())));
      if (mounted) setState(() {});
    } else {
      // ما لا يُعرض داخل التطبيق (مثل exe): رسالة صريحة وخيار الإرسال لغيره.
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('لا يُفتح داخل التطبيق', style: TextStyle(fontSize: 16, color: AsfarPalette.text)),
          content: Text(unsupportedNote(f['name'].toString()),
              style: TextStyle(fontSize: 13.5, height: 1.8, color: AsfarPalette.muted)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
            TextButton(
                onPressed: () {
                  Navigator.pop(d);
                  Share.shareXFiles([XFile(file.path, name: safeFileName(f['name'].toString(), path: file.path))]);
                },
                child: const Text('إرسال إلى تطبيق آخر')),
          ],
        ),
      );
    }
  }

  Future<void> _bookOptions(String id) async {
    final f = _l(ld['folders']).where((x) => x['id'] == id).firstOrNullX;
    if (f == null) return;
    final isLib = (f['parent'] ?? '').toString().isEmpty;
    final name = TextEditingController(text: f['name']), cat = TextEditingController(text: _cats(f).join('، '));
    var col = (f['color'] ?? '').toString();
    File? pend;
    var removePic = false, conf = false;
    await showDialog(
      context: context,
      builder: (d) => StatefulBuilder(builder: (ctx, set) {
        final File? shown = removePic ? null : (pend ?? libpic[id]);
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('خيارات «${f['name']}»', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (isLib) ...[
                Row(children: [
                  Container(width: 72, height: 72, clipBehavior: Clip.antiAlias, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)), child: shown != null ? Image.file(shown, fit: BoxFit.cover) : Center(child: Text('بدون صورة', style: TextStyle(fontSize: 11, color: AsfarPalette.muted)))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(spacing: 6, runSpacing: 6, children: [
                      _btn('اختيار صورة', () async {
                        final r = await FilePicker.platform.pickFiles(type: FileType.image);
                        final p = r?.files.single.path;
                        if (p != null) set(() { pend = File(p); removePic = false; });
                      }),
                      _btn('إزالة الصورة', () => set(() { pend = null; removePic = true; })),
                    ]),
                  ),
                ]),
                const SizedBox(height: 10),
              ],
              TextField(controller: name, maxLength: 60, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'الاسم')),
              if (isLib) ...[
                TextField(controller: cat, maxLength: 90, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'التصنيفات (افصل بينها بفاصلة، مثال: لاهوت، تاريخ)')),
                const SizedBox(height: 8),
                _muted('لون إطار البطاقة'),
                _swatches(col, (c) => set(() => col = c)),
              ],
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                if (!conf) return set(() => conf = true);
                Navigator.pop(d);
                await _deleteFolder(id);
              },
              child: Text(conf ? 'تأكيد الحذف بكل محتواه' : 'حذف', style: const TextStyle(color: Color(0xFFEF4444))),
            ),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            TextButton(
              onPressed: () async {
                final nm = name.text.trim();
                if (nm.isNotEmpty) f['name'] = nm;
                if (isLib) {
                  final cs = cat.text.split(RegExp(r'[,،;؛\n]+')).map((x) => x.trim()).where((x) => x.isNotEmpty).map((x) => x.length > 24 ? x.substring(0, 24) : x).toSet().take(8).toList();
                  if (cs.isEmpty) { f.remove('cats'); f.remove('cat'); } else { f['cats'] = cs; f['cat'] = cs.first; }
                  if (col.isEmpty) { f.remove('color'); } else { f['color'] = col; }
                  if (pend != null) {
                    await LibraryStore.putBlob('bthumb', 'lib:$id', await LibraryStore.shrinkImage(await pend!.readAsBytes(), 256));
                    f['pic'] = true;
                  } else if (removePic && f['pic'] == true) {
                    await LibraryStore.delBlob('bthumb', 'lib:$id');
                    f['pic'] = false;
                  }
                }
                await LibraryStore.writeLibrary(ld);
                if (d.mounted) Navigator.pop(d);
                await _load();
              },
              child: const Text('حفظ'),
            ),
          ],
        );
      }),
    );
  }

  Future<void> _deleteFolder(String id) async {
    final ids = _descend(id);
    for (final f in _l(ld['files']).where((x) => ids.contains(x['folder']))) {
      await LibraryStore.delBlob('book', f['id']);
      await LibraryStore.delBlob('bthumb', f['id']);
    }
    for (final i in ids) {
      await LibraryStore.delBlob('bthumb', 'lib:$i');
    }
    final par = (_l(ld['folders']).where((x) => x['id'] == id).firstOrNull?['parent'] ?? '').toString();
    ld['files'] = _l(ld['files']).where((x) => !ids.contains(x['folder'])).toList();
    ld['folders'] = _l(ld['folders']).where((x) => !ids.contains(x['id'])).toList();
    await LibraryStore.writeLibrary(ld);
    if (ids.contains(lf)) lf = par;
    await _load();
  }

  Future<void> _move(String kind, String id) async {
    final item = (kind == 'f' ? _l(ld['folders']) : _l(ld['files'])).where((x) => x['id'] == id).firstOrNullX;
    if (item == null) return;
    final blocked = kind == 'f' ? _descend(id) : <String>[];
    final to = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('نقل «${item['name']}» إلى:', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(d, ''), child: Text('المكتبة (الرئيسي)', style: TextStyle(color: AsfarPalette.text))),
          for (final f in _l(ld['folders']).where((x) => !blocked.contains(x['id'])))
            SimpleDialogOption(onPressed: () => Navigator.pop(d, f['id'] as String), child: Text(_folderPath(f['id']).map((x) => x['name']).join(' / '), style: TextStyle(color: AsfarPalette.text))),
        ],
      ),
    );
    if (to == null) return;
    if (kind == 'f') { item['parent'] = to; } else { item['folder'] = to; }
    await LibraryStore.writeLibrary(ld);
    await _load();
  }

  /// بطاقة مكتبة في وضع الشبكة: صورة المكتبة أو أيقونة، ثم الاسم والعدد.
  Widget _libTile(Map<String, dynamic> f) => _card(GestureDetector(
        onTap: () => setState(() {
          lf = '${f['id']}';
          msg = '';
          menu = false;
        }),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 1,
            child: libpic[f['id']] != null
                ? Image.file(libpic[f['id']]!, fit: BoxFit.cover)
                : Container(color: AsfarPalette.inset, alignment: Alignment.center, child: Icon(Icons.folder_outlined, size: 34, color: AsfarPalette.muted)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
            child: Text('${f['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Text(_counts(f['id']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
          ),
        ]),
      ));

  /// هل حفظت المكتبة هويتها من الكتالوج (نبذة أو لينكات)؟
  bool _hasIdentity(Map f) {
    final b = (f['bio'] ?? '').toString().trim();
    final l = f['links'];
    return b.isNotEmpty || (l is List && l.isNotEmpty);
  }

  /// نبذة المؤلف ولينكاته كما حفظت من الكتالوج، تُعرض من «على الجهاز» بلا إنترنت.
  Future<void> _libIdentity(Map f) async {
    final bio = (f['bio'] ?? '').toString().trim();
    final links = <Map>[];
    final raw = f['links'];
    if (raw is List) {
      for (final x in raw) {
        if (x is Map && (x['u'] ?? '').toString().isNotEmpty) links.add(x);
      }
    }
    final pic = libpic[f['id']];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AsfarPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .6,
        maxChildSize: .92,
        minChildSize: .3,
        builder: (ctx, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            Row(children: [
              if (pic != null)
                ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(pic, width: 56, height: 56, fit: BoxFit.cover))
              else
                Container(width: 56, height: 56, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)), alignment: Alignment.center, child: Icon(Icons.person_outline, color: AsfarPalette.muted)),
              const SizedBox(width: 12),
              Expanded(child: Text('${f['name'] ?? ''}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
              _icon(Icons.close, () => Navigator.pop(ctx), tip: 'إغلاق'),
            ]),
            if (bio.isNotEmpty) ...[
              const SizedBox(height: 14),
              for (final para in bio.split(RegExp(r'\n+')).map((x) => x.trim()).where((x) => x.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(para, textAlign: TextAlign.justify, style: TextStyle(fontSize: 12.5, height: 1.9, color: AsfarPalette.text)),
                ),
            ],
            if (links.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('تابعه على', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
              const SizedBox(height: 8),
              for (final l in links)
                InkWell(
                  onTap: () => launchUrl(Uri.parse('${l['u']}'), mode: LaunchMode.externalApplication),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Icon(Icons.link, size: 18, color: AsfarPalette.muted),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${l['t'] ?? l['u']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AsfarPalette.text))),
                      Icon(Icons.open_in_new, size: 15, color: AsfarPalette.muted),
                    ]),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _booksView() {
    final subs = _lf(lf);
    final curF = lf.isEmpty ? null : _l(ld['folders']).where((f) => f['id'] == lf).firstOrNull;
    final files = _l(ld['files']).where((f) => f['folder'] == lf).toList()..sort((a, b) => a['name'].toString().compareTo(b['name'].toString()));
    final cats = <String>{for (final f in subs) ..._cats(f)}.toList();
    final shown = lf.isEmpty && bcat.isNotEmpty ? subs.where((f) => _cats(f).contains(bcat)).toList() : subs;
    final path = lf.isEmpty ? <Map<String, dynamic>>[] : _folderPath(lf);
    Future<void> newFolder() async {
      setState(() => menu = false);
      final n = await _ask(lf.isEmpty ? 'اسم المكتبة' : 'اسم المجلد');
      if (n == null) return;
      (ld['folders'] as List).add({'id': LibraryStore.uid(), 'name': n, 'parent': lf});
      await LibraryStore.writeLibrary(ld);
      await _load();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (lf.isEmpty) ...[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _btn('+ مكتبة جديدة', newFolder, accent: true),
            const SizedBox(width: 8),
            _btn('رفع ملف مضغوط', busy ? null : _pickArchive),
            const SizedBox(width: 8),
            _btn('إضافة من رابط', busy ? null : _bookLink),
          ]),
        ),
        const SizedBox(height: 8),
        _field(burl, 'رابط كتاب (Dropbox أو رابط مباشر)', ltr: true),
        if (cats.isNotEmpty) ...[const SizedBox(height: 10), _chips(cats, bcat, (c) => setState(() => bcat = c))],
      ] else ...[
        Row(children: [
          _icon(Icons.arrow_back, () => setState(() { lf = (curF?['parent'] ?? '').toString(); msg = ''; menu = false; }), tip: 'رجوع'),
          const SizedBox(width: 4),
          if (path.length > 1) TextButton(onPressed: () => setState(() { lf = ''; msg = ''; menu = false; }), child: Text('المكتبة', style: TextStyle(color: AsfarPalette.muted, fontSize: 12))),
        ]),
        const SizedBox(height: 10),
        _card(
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(children: [
              if (libpic[lf] != null) Padding(padding: const EdgeInsetsDirectional.only(end: 10), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.file(libpic[lf]!, width: 52, height: 52, fit: BoxFit.cover))),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [Text('${curF?['name'] ?? ''}  ', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)), for (final c in _cats(curF ?? {})) _tag(c)]),
                Text(_counts(lf), style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
              ])),
              _icon(Icons.more_horiz, () => _bookOptions(lf), tip: 'خيارات'),
              Builder(builder: (bctx) => _icon(Icons.add, () async {
                final a = await showLightMenu<String>(bctx, const [('إضافة كتاب', 'book'), ('إضافة مجلد', 'folder'), ('رفع ملف مضغوط', 'zip')]);
                if (a == 'book') { _pickBooks(); } else if (a == 'folder') { newFolder(); } else if (a == 'zip') { _pickArchive(); }
              }, color: AsfarPalette.accent, tip: 'إضافة')),
            ]),
          ),
          color: curF?['color']?.toString(),
        ),
      ],
      if (msg.isNotEmpty) _muted(msg),
      const SizedBox(height: 10),
      if (lgrid && lf.isEmpty && shown.isNotEmpty) _grid([for (final f in shown) _libTile(f)], ratio: .95),
      if (!lgrid || lf.isNotEmpty)
      for (final f in shown)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: lf.isEmpty
              ? LibraryCard(
                  name: '${f['name']}',
                  meta: _counts(f['id']),
                  cover: libpic[f['id']] == null ? null : Image.file(libpic[f['id']]!, fit: BoxFit.cover),
                  tags: [for (final c in _cats(f)) _tag(c)],
                  colorHex: f['color']?.toString(),
                  trailing: [
                    if (_hasIdentity(f)) _icon(Icons.info_outline, () => _libIdentity(f), tip: 'نبذة المؤلف'),
                    _icon(Icons.more_horiz, () => _bookOptions(f['id']), tip: 'خيارات'),
                  ],
                  onTap: () => setState(() { lf = f['id']; msg = ''; menu = false; }),
                )
              : _card(
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setState(() { lf = f['id']; msg = ''; menu = false; }),
                          child: Row(children: [
                            Icon(Icons.folder_outlined, size: 22, color: AsfarPalette.text),
                            const SizedBox(width: 8),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(f['name'], style: TextStyle(fontSize: 14, color: AsfarPalette.text)), Text(_counts(f['id']), style: TextStyle(fontSize: 12, color: AsfarPalette.muted))])),
                          ]),
                        ),
                      ),
                      _icon(Icons.drive_file_move_outline, () => _move('f', f['id']), tip: 'نقل'),
                      _icon(Icons.more_horiz, () => _bookOptions(f['id']), tip: 'خيارات'),
                    ]),
                  ),
                ),
        ),
      if (files.isNotEmpty)
        _grid([
          for (final f in files)
            BookCard(
              title: '${f['name']}',
              meta: '${LibraryStore.ext(f['name']).toUpperCase()} · ${LibraryStore.sizeText(f['size'] ?? 0)}',
              // الغلاف = أول صفحة في الملف نفسه، يملأ البطاقة كلها.
              cover: bthumb[f['id']] != null
                  ? Image.file(bthumb[f['id']]!, fit: BoxFit.cover)
                  : Container(color: AsfarPalette.inset, alignment: Alignment.center, child: Text(LibraryStore.ext(f['name']).toUpperCase(), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AsfarPalette.muted))),
              onOpen: () => _openBook(f),
              actions: [
                _icon(Icons.edit_outlined, () async {
                  final n = await _ask('اسم الملف', initial: f['name']);
                  if (n == null) return;
                  f['name'] = n;
                  await LibraryStore.writeLibrary(ld);
                  await _load();
                }, tip: 'تعديل'),
                _icon(Icons.drive_file_move_outline, () => _move('i', f['id']), tip: 'نقل'),
                confirm == 'bi${f['id']}'
                    ? _icon(Icons.check, () async {
                        ld['files'] = _l(ld['files']).where((x) => x['id'] != f['id']).toList();
                        await LibraryStore.writeLibrary(ld);
                        await LibraryStore.delBlob('book', f['id']);
                        await LibraryStore.delBlob('bthumb', f['id']);
                        confirm = '';
                        await _load();
                      }, color: const Color(0xFFEF4444), tip: 'تأكيد الحذف')
                    : _icon(Icons.delete_outline, () => setState(() => confirm = 'bi${f['id']}'), tip: 'حذف'),
              ],
            ),
        ], ratio: .62),
      if (shown.isEmpty && files.isEmpty) _muted(lf.isEmpty ? 'أنشئ مكتبة جديدة (اسم وصورة اختيارية)، أو ارفع أرشيفًا فيتحول إلى مكتبة بمجلداته الداخلية.' : 'المجلد فارغ. اضغط + لإضافة كتاب أو مجلد أو أرشيف.'),
      _muted('الملفات تُحفظ كما هي على الجهاز (تستهلك مساحة بحجمها). الصورة المصغّرة للصفحة الأولى تُستخرج من cbz، وغيرها يظهر ببطاقة بنوع الملف.'),
    ]);
  }

  // ================= videos =================
  Future<void> _addVideo() async {
    final u = vurl.text.trim();
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(u)) return _say('الصق رابطًا صحيحًا يبدأ بـ http');
    // رابط قائمة تشغيل يوتيوب: يُضاف كقائمة تشغيل باسمها، ويفتح في يوتيوب.
    if (LibraryStore.playlistId(u).isNotEmpty && LibraryStore.ytId(u).isEmpty) {
      setState(() => busy = true);
      var name = '';
      try {
        name = await LibraryStore.videoMeta(u).then((m) => m.title);
      } catch (e) { quietCatch(e); }
      final f = <String, dynamic>{
        'id': LibraryStore.uid(),
        'name': name.trim().isEmpty ? 'قائمة يوتيوب' : name.trim(),
        'cat': '',
        'url': u,
        'at': DateTime.now().millisecondsSinceEpoch,
      };
      (vd['folders'] as List).add(f);
      await LibraryStore.writeVideos(vd);
      vurl.clear();
      busy = false;
      await _load();
      return _say('أُضيفت قائمة التشغيل «${f['name']}». افتحها من شريط القوائم.');
    }
    setState(() { busy = true; msg = ''; });
    final id = LibraryStore.uid();
    final it = <String, dynamic>{'id': id, 'url': u, 'src': LibraryStore.srcName(u), 'title': '', 'thumbUrl': '', 'folder': vf, 'cat': '', 'at': DateTime.now().millisecondsSinceEpoch};
    var m = (title: '', thumbUrl: '', meta: false, viaMicrolink: false);
    try {
      m = await LibraryStore.videoMeta(u);
    } catch (e) { quietCatch(e); }
    it['title'] = m.title;
    it['thumbUrl'] = m.thumbUrl;
    if (m.thumbUrl.isNotEmpty) {
      try {
        await LibraryStore.saveVideoThumb(id, m.thumbUrl);
      } catch (e) { quietCatch(e); }
    }
    if ((it['title'] as String).isEmpty) it['title'] = '${it['src']} · ${DateTime.now().toString().substring(0, 10)}';
    (vd['items'] as List).add(it);
    await LibraryStore.writeVideos(vd);
    vurl.clear();
    busy = false;
    msg = m.meta
        ? 'فيسبوك وإنستجرام لا يعطيان الصورة ولا العنوان لأي تطبيق بدون مفتاح أو تسجيل دخول. أضف الصورة والعنوان يدويًا من «تعديل».'
        : '${m.thumbUrl.isEmpty ? 'لا تتيح هذه الخدمة صورة مصغّرة تلقائيًا (${it['src']}). اضغط تعديل لإضافة صورة. ' : ''}${m.title.isEmpty ? 'لم يُجلب العنوان، عدّله يدويًا.' : ''}${m.viaMicrolink ? ' (جُلبت البيانات عبر microlink.io)' : ''}';
    await _load();
    if ((m.thumbUrl.isEmpty || m.title.isEmpty) && mounted) {
      final fresh = _l(vd['items']).where((x) => x['id'] == id).firstOrNull;
      if (fresh != null) await _editVideo(fresh);
    }
  }

  Future<void> _editVideo(Map<String, dynamic> it) async {
    final img = TextEditingController(), title = TextEditingController(text: it['title']), cat = TextEditingController(text: it['cat'] ?? '');
    var folder = (it['folder'] ?? '').toString(), conf = false;
    File? pend;
    await showDialog(
      context: context,
      builder: (d) => StatefulBuilder(builder: (ctx, set) {
        final File? shown = pend ?? vthumb[it['id']];
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('تعديل الفيديو', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AspectRatio(aspectRatio: 16 / 9, child: ClipRRect(borderRadius: BorderRadius.circular(10), child: shown != null ? Image.file(shown, fit: BoxFit.cover) : _placeholder(it['title'], it['src']))),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: _field(img, 'رابط الصورة', ltr: true)),
                const SizedBox(width: 6),
                _btn('من المعرض', () async {
                  final r = await FilePicker.platform.pickFiles(type: FileType.image);
                  final p = r?.files.single.path;
                  if (p != null) set(() => pend = File(p));
                }),
              ]),
              TextField(controller: title, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'العنوان')),
              TextField(controller: cat, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'التصنيف (اختياري)')),
              LightDropdown<String>(
                isExpanded: true,
                dropdownColor: AsfarPalette.card,
                value: _l(vd['folders']).any((f) => f['id'] == folder) ? folder : '',
                items: [DropdownMenuItem(value: '', child: Text('بدون مجلد', style: TextStyle(color: AsfarPalette.text))), for (final f in _l(vd['folders'])) DropdownMenuItem(value: f['id'] as String, child: Text(f['name'], style: TextStyle(color: AsfarPalette.text)))],
                onChanged: (v) => set(() => folder = v ?? ''),
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                if (!conf) return set(() => conf = true);
                vd['items'] = _l(vd['items']).where((x) => x['id'] != it['id']).toList();
                await LibraryStore.writeVideos(vd);
                await LibraryStore.delBlob('thumb', it['id']);
                if (d.mounted) Navigator.pop(d);
                await _load();
              },
              child: Text(conf ? 'تأكيد الحذف' : 'حذف', style: const TextStyle(color: Color(0xFFEF4444))),
            ),
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            TextButton(
              onPressed: () async {
                final t = title.text.trim();
                if (t.isNotEmpty) it['title'] = t;
                it['cat'] = cat.text.trim();
                it['folder'] = folder;
                final link = img.text.trim();
                if (pend != null) {
                  try {
                    await LibraryStore.putBlob('thumb', it['id'], await LibraryStore.shrinkImage(await pend!.readAsBytes(), 480));
                  } catch (e) { quietCatch(e); }
                } else if (link.isNotEmpty) {
                  try {
                    await LibraryStore.saveVideoThumb(it['id'], link);
                  } catch (_) {
                    it['thumbUrl'] = link;
                  }
                }
                await LibraryStore.writeVideos(vd);
                if (d.mounted) Navigator.pop(d);
                await _load();
              },
              child: const Text('حفظ'),
            ),
          ],
        );
      }),
    );
  }

  /// فيديوهاتي: المجلدات صارت «قوائم تشغيل» بشكل يوتيوب — غلاف من أول فيديو،
  /// والاسم، وعدد الفيديوهات في شريط أسفل الغلاف. والضغط عليها يفتحها بفيديوهاتها
  /// بنفس بطاقات الفيديو الحالية.
  Widget _videosView() {
    final items = _l(vd['items']);
    final folders = _l(vd['folders']);
    final open = folders.where((f) => f['id'] == vf).firstOrNull;
    final cats = <String>{for (final i in items) if ((i['cat'] ?? '').toString().isNotEmpty) i['cat'].toString()}.toList();
    final shown = items
        .where((i) => (vf.isEmpty || i['folder'] == vf) && (vcat.isEmpty || i['cat'] == vcat))
        .toList()
      ..sort((a, b) => asInt(b['at']).compareTo(asInt(a['at'])));

    final addRow = Row(children: [
      Expanded(child: _field(vurl, 'الصق رابط الفيديو هنا', ltr: true)),
      const SizedBox(width: 8),
      _btn(busy ? 'جارٍ الجلب…' : 'إضافة', busy ? null : _addVideo, accent: true),
    ]);

    final grid = [
      if (shown.isEmpty) _muted('لا توجد فيديوهات هنا بعد. الصق رابط فيديو من يوتيوب أو غيره لتظهر صورته وعنوانه.'),
      if (shown.isNotEmpty)
        _grid([
          for (final it in shown)
            _card(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              GestureDetector(
                onTap: () => launchUrl(Uri.parse(it['url']), mode: LaunchMode.externalApplication),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: vthumb[it['id']] != null
                      ? Image.file(vthumb[it['id']]!, fit: BoxFit.cover)
                      : (it['thumbUrl'] ?? '').toString().isNotEmpty
                          ? Image.network(it['thumbUrl'], fit: BoxFit.cover, errorBuilder: (_, __, ___) => _placeholder(it['title'], it['src']))
                          : _placeholder(it['title'], it['src']),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                child: Text((it['title'] ?? '').toString().isEmpty ? it['url'] : it['title'], maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AsfarPalette.text)),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 0), child: Wrap(children: [_tag(it['src'] ?? ''), if ((it['cat'] ?? '').toString().isNotEmpty) _tag(it['cat'])])),
              const Spacer(),
              Row(children: [
                const SizedBox(width: 6),
                _btn('فتح', () => launchUrl(Uri.parse(it['url']), mode: LaunchMode.externalApplication)),
                const Spacer(),
                _icon(Icons.edit_outlined, () => _editVideo(it), tip: 'تعديل'),
                _icon(Icons.copy, () async {
                  await Clipboard.setData(ClipboardData(text: it['url']));
                  _say('تم نسخ الرابط');
                }, tip: 'نسخ الرابط'),
              ]),
            ])),
        ], ratio: .78),
    ];

    // داخل قائمة تشغيل مفتوحة: رأس بالرجوع والاسم والعدد، ثم فيديوهاتها.
    if (open != null) {
      final count = items.where((i) => i['folder'] == vf).length;
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _icon(Icons.arrow_forward, () => setState(() { vf = ''; confirm = ''; }), tip: 'رجوع إلى قوائم التشغيل'),
          const SizedBox(width: 4),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${open['name']}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text('قائمة تشغيل · $count فيديو', style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
          ])),
          _icon(Icons.edit_outlined, () => _editPlaylist(open), tip: 'تعديل القائمة'),
          _icon(Icons.delete_outline, () async {
            if (confirm != 'vf') return setState(() => confirm = 'vf');
            vd['folders'] = folders.where((f) => f['id'] != vf).toList();
            for (final i in _l(vd['items'])) {
              if (i['folder'] == vf) i['folder'] = '';
            }
            await LibraryStore.writeVideos(vd);
            vf = '';
            confirm = '';
            await _load();
          }, tip: confirm == 'vf' ? 'تأكيد حذف القائمة' : 'حذف القائمة'),
        ]),
        const SizedBox(height: 8),
        addRow,
        if (msg.isNotEmpty) _muted(msg),
        if (cats.isNotEmpty) ...[const SizedBox(height: 8), _chips(cats, vcat, (c) => setState(() => vcat = c), all: 'كل التصنيفات')],
        const SizedBox(height: 8),
        ...grid,
        _muted('الصور المصغّرة تُحفظ نسخًا صغيرة على الجهاز. القوائم والروابط تدخل في النسخة الاحتياطية.'),
      ]);
    }

    // الصفحة الأولى: قوائم التشغيل بشكل يوتيوب، ثم كل الفيديوهات.
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      addRow,
      if (msg.isNotEmpty) _muted(msg),
      const SizedBox(height: 8),
      Row(children: [
        _viewBtn('v', vgrid),
        const SizedBox(width: 8),
        Expanded(child: Text('قوائم التشغيل', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
        _btn('+ قائمة', () async {
          final n = await _ask('اسم قائمة التشغيل');
          if (n == null) return;
          final f = {'id': LibraryStore.uid(), 'name': n};
          (vd['folders'] as List).add(f);
          await LibraryStore.writeVideos(vd);
          vf = f['id']!;
          await _load();
        }),
      ]),
      if (folders.isEmpty) _muted('لا قوائم تشغيل بعد. أنشئ قائمة واجمع فيها فيديوهاتك.'),
      // قوائم التشغيل جنب بعضها في شريط أفقي يتحرك يمينًا ويسارًا.
      if (folders.isNotEmpty)
        SizedBox(
          height: 214,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: folders.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => SizedBox(width: 236, child: _playlistCard(folders[i], items)),
          ),
        ),
      const SizedBox(height: 6),
      if (cats.isNotEmpty) ...[_chips(cats, vcat, (c) => setState(() => vcat = c), all: 'كل التصنيفات'), const SizedBox(height: 8)],
      ...grid,
      _muted('الصور المصغّرة تُحفظ نسخًا صغيرة على الجهاز. القوائم والروابط تدخل في النسخة الاحتياطية.'),
    ]);
  }

  /// تعديل قائمة التشغيل: الاسم، وصورة مصغّرة تختارها، وتصنيف.
  Future<void> _editPlaylist(Map<String, dynamic> f) async {
    final name = TextEditingController(text: '${f['name']}');
    final cat = TextEditingController(text: '${f['cat'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('تعديل قائمة التشغيل', style: TextStyle(fontSize: 15, color: AsfarPalette.text)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(labelText: 'الاسم')),
          const SizedBox(height: 8),
          TextField(controller: cat, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(labelText: 'التصنيف (اختياري)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
        ],
      ),
    );
    if (ok != true) return;
    final n = name.text.trim();
    if (n.isNotEmpty) f['name'] = n;
    f['cat'] = cat.text.trim();
    await LibraryStore.writeVideos(vd);
    await _load();
    if (!mounted) return;
    final pick = await showLightMenu<String>(context, const [('صورة القائمة', 'img'), ('فتح الرابط', 'url')]);
    if (pick == 'img') {
      final r = await FilePicker.platform.pickFiles(type: FileType.image);
      final pth = r?.files.single.path;
      if (pth == null) return;
      final small = await LibraryStore.shrinkImage(await File(pth).readAsBytes(), 640);
      await LibraryStore.putBlob('bthumb', 'pl:${f['id']}', small);
      await _load();
    } else if (pick == 'url' && (f['url'] ?? '').toString().isNotEmpty) {
      await launchUrl(Uri.parse('${f['url']}'), mode: LaunchMode.externalApplication);
    }
  }

  /// بطاقة قائمة تشغيل بشكل يوتيوب: غلاف ١٦:٩ من أول فيديو، وشريط داكن أسفل
  /// الغلاف فيه أيقونة القائمة وعدد الفيديوهات، ثم اسم القائمة وسطر «قائمة تشغيل».
  Widget _playlistCard(Map<String, dynamic> f, List<Map<String, dynamic>> items) {
    final inside = items.where((i) => i['folder'] == f['id']).toList()..sort((a, b) => asInt(b['at']).compareTo(asInt(a['at'])));
    final first = inside.firstOrNull;
    final own = vthumb['pl:${f['id']}'];
    Widget? cover;
    if (own != null) {
      cover = Image.file(own, fit: BoxFit.cover);
    } else if ((f['thumbUrl'] ?? '').toString().isNotEmpty) {
      cover = Image.network('${f['thumbUrl']}', fit: BoxFit.cover, errorBuilder: (_, __, ___) => _placeholder('${f['name']}', ''));
    } else if (first != null) {
      if (vthumb[first['id']] != null) {
        cover = Image.file(vthumb[first['id']]!, fit: BoxFit.cover);
      } else if ((first['thumbUrl'] ?? '').toString().isNotEmpty) {
        cover = Image.network(first['thumbUrl'], fit: BoxFit.cover, errorBuilder: (_, __, ___) => _placeholder(first['title'], first['src']));
      } else {
        cover = _placeholder(first['title'], first['src']);
      }
    }
    return _card(GestureDetector(
      onTap: () => setState(() { vf = '${f['id']}'; confirm = ''; }),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(fit: StackFit.expand, children: [
            if (cover != null) cover else Container(color: AsfarPalette.inset, alignment: Alignment.center, child: Icon(Icons.playlist_play, size: 34, color: AsfarPalette.muted)),
            Positioned(
              bottom: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(4)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.playlist_play, size: 14, color: Colors.white),
                  const SizedBox(width: 4),
                  Text('${inside.length} فيديو', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                ]),
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
          child: Text('${f['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          child: Text(
            'قائمة تشغيل${(f['cat'] ?? '').toString().isNotEmpty ? ' · ${f['cat']}' : ''}',
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: AsfarPalette.muted),
          ),
        ),
      ]),
    ));
  }

  // ================= quotes (image folders) =================
  List<Map<String, dynamic>> _qk(String parent) => _l(qd['folders']).where((f) => (f['parent'] ?? '') == parent).toList();
  List<String> _qtree(String id) => [id, for (final k in _qk(id)) ..._qtree(k['id'])];
  List<Map<String, dynamic>> _qpath(String id) {
    final out = <Map<String, dynamic>>[];
    Map<String, dynamic>? c = _l(qd['folders']).where((f) => f['id'] == id).firstOrNull;
    var n = 0;
    while (c != null && n++ < 20) {
      out.insert(0, c);
      final par = c['parent'];
      c = _l(qd['folders']).where((f) => f['id'] == par).firstOrNull;
    }
    return out;
  }

  Future<Map<String, int>> _addImages(List<({String name, Uint8List bytes})> files, String folder) async {
    var n = 0, bad = 0;
    for (final f in files) {
      try {
        final b = await LibraryStore.shrinkImage(f.bytes, 1600), id = LibraryStore.uid();
        await LibraryStore.putBlob('img', id, b);
        (qd['images'] as List).add({'id': id, 'folder': folder, 'name': f.name, 'at': DateTime.now().millisecondsSinceEpoch + n});
        n++;
      } catch (_) {
        bad++;
      }
    }
    await LibraryStore.writeQuotes(qd);
    return {'n': n, 'bad': bad};
  }

  /// Folder for a path inside an archive (nested; depth capped at 8, deeper levels merge into level 8).
  String _qfolderFor(List<String> parts, String root) {
    var par = root;
    for (final p in parts) {
      if (_qpath(par).length >= LibraryStore.maxQuoteDepth) break;
      var f = _l(qd['folders']).where((x) => (x['parent'] ?? '') == par && x['name'] == p).firstOrNull;
      if (f == null) {
        f = {'id': LibraryStore.uid(), 'name': p, 'parent': par, 'at': DateTime.now().millisecondsSinceEpoch};
        (qd['folders'] as List).add(f);
      }
      par = f['id'] as String;
    }
    return par;
  }

  Future<Map<String, int>> _importImageArchive(Uint8List data, String fileName) async {
    final a = await LibraryStore.readArchive(data, fileName, LibraryStore.imgRe);
    if (a.files.isEmpty) throw Exception('لا توجد صور داخل الملف');
    var target = qf;
    if (target.isEmpty) {
      final fo = {'id': LibraryStore.uid(), 'name': a.name.isEmpty ? 'مجلد' : a.name, 'parent': '', 'at': DateTime.now().millisecondsSinceEpoch};
      (qd['folders'] as List).add(fo);
      target = fo['id'] as String;
    }
    var n = 0, bad = a.skipped;
    for (final f in a.files) {
      final parts = f.path.split('/').where((s) => s.isNotEmpty).toList();
      final nm = parts.removeLast();
      final r = await _addImages([(name: nm, bytes: f.bytes)], _qfolderFor(parts, target));
      n += r['n']!;
      bad += r['bad']!;
    }
    await LibraryStore.writeQuotes(qd);
    return {'n': n, 'bad': bad};
  }

  Future<void> _pickZip() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['zip', 'cbz', 'tar', 'tgz', 'gz', '7z', 'rar']);
    final f = r?.files.single;
    if (f == null || f.path == null) return;
    setState(() { busy = true; msg = 'جارٍ فك الأرشيف وحفظ الصور…'; });
    try {
      final res = await _importImageArchive(await File(f.path!).readAsBytes(), f.name);
      msg = 'أُضيفت ${res['n']} صورة${res['bad']! > 0 ? ' وتعذّرت ${res['bad']}' : ''}.';
    } catch (e) {
      msg = e.toString().replaceFirst('Exception: ', '');
    }
    busy = false;
    await _load();
  }

  Future<void> _pickImages() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.image, allowMultiple: true);
    if (r == null) return;
    setState(() { busy = true; msg = 'جارٍ حفظ الصور…'; });
    final files = <({String name, Uint8List bytes})>[];
    for (final f in r.files) {
      if (f.path != null) files.add((name: f.name, bytes: await File(f.path!).readAsBytes()));
    }
    final res = await _addImages(files, qf);
    busy = false;
    msg = 'أُضيفت ${res['n']} صورة${res['bad']! > 0 ? ' وتعذّرت ${res['bad']}' : ''}.';
    await _load();
  }

  Future<void> _quoteLink() async {
    final u = qurl.text.trim(), bad = LibraryStore.linkNote(u);
    if (bad.isNotEmpty) return _say(bad);
    setState(() { busy = true; msg = 'جارٍ التنزيل من الرابط…'; });
    try {
      final r = await LibraryStore.fetchLink(u);
      Map<String, int> res;
      if (r.type.contains('zip') || r.name.toLowerCase().endsWith('.zip')) {
        res = await _importImageArchive(r.bytes, r.name);
      } else if (r.type.startsWith('image/') || LibraryStore.imgRe.hasMatch(r.name)) {
        var t = qf;
        if (t.isEmpty) {
          var fo = _qk('').where((x) => x['name'] == 'من الروابط').firstOrNull;
          if (fo == null) {
            fo = {'id': LibraryStore.uid(), 'name': 'من الروابط', 'parent': '', 'at': DateTime.now().millisecondsSinceEpoch};
            (qd['folders'] as List).add(fo);
            await LibraryStore.writeQuotes(qd);
          }
          t = fo['id'] as String;
        }
        res = await _addImages([(name: r.name, bytes: r.bytes)], t);
      } else {
        throw Exception('الرابط ليس صورة ولا ملف zip');
      }
      qurl.clear();
      msg = 'أُضيفت ${res['n']} صورة${res['bad']! > 0 ? ' وتعذّرت ${res['bad']}' : ''}.';
    } catch (e) {
      msg = LibraryStore.linkFail(e);
    }
    busy = false;
    await _load();
  }

  Future<void> _newQFolder(String parent) async {
    if (parent.isNotEmpty && _qpath(parent).length >= LibraryStore.maxQuoteDepth) return _say('وصلت إلى أقصى عمق للمجلدات (${LibraryStore.maxQuoteDepth} مستويات).');
    final n = await _ask('اسم المجلد');
    if (n == null) return;
    final f = {'id': LibraryStore.uid(), 'name': n, 'parent': parent, 'at': DateTime.now().millisecondsSinceEpoch};
    (qd['folders'] as List).add(f);
    await LibraryStore.writeQuotes(qd);
    qf = f['id'] as String;
    await _load();
  }

  Future<void> _editQFolder(Map<String, dynamic> f) async {
    final name = TextEditingController(text: f['name']), cat = TextEditingController(text: f['cat'] ?? '');
    var col = (f['color'] ?? '').toString();
    await showDialog(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('تعديل المجلد', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: name, maxLength: 60, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'الاسم')),
              TextField(controller: cat, maxLength: 24, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'التصنيف (يظهر كوسم)')),
              const SizedBox(height: 8),
              _muted('لون إطار المجلد'),
              _swatches(col, (c) => set(() => col = c)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            TextButton(
              onPressed: () async {
                if (name.text.trim().isNotEmpty) f['name'] = name.text.trim();
                final c = cat.text.trim();
                if (c.isEmpty) { f.remove('cat'); } else { f['cat'] = c; }
                if (col.isEmpty) { f.remove('color'); } else { f['color'] = col; }
                await LibraryStore.writeQuotes(qd);
                if (d.mounted) Navigator.pop(d);
                await _load();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteQFolder(String id) async {
    final ids = _qtree(id);
    for (final i in _l(qd['images']).where((x) => ids.contains(x['folder']))) {
      await LibraryStore.delBlob('img', i['id']);
    }
    final par = (_l(qd['folders']).where((x) => x['id'] == id).firstOrNull?['parent'] ?? '').toString();
    qd['images'] = _l(qd['images']).where((x) => !ids.contains(x['folder'])).toList();
    qd['folders'] = _l(qd['folders']).where((x) => !ids.contains(x['id'])).toList();
    await LibraryStore.writeQuotes(qd);
    qf = par;
    confirm = '';
    await _load();
  }

  Future<void> _moveQFolder(Map<String, dynamic> f) async {
    final blocked = _qtree(f['id']);
    final to = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('نقل «${f['name']}» إلى:', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(d, ''), child: Text('المجلدات (الرئيسية)', style: TextStyle(color: AsfarPalette.text))),
          for (final x in _l(qd['folders']))
            if (!blocked.contains(x['id']))
              SimpleDialogOption(onPressed: () => Navigator.pop(d, x['id'] as String), child: Text(_qpath(x['id']).map((e) => e['name']).join(' ‹ '), style: TextStyle(color: AsfarPalette.text))),
        ],
      ),
    );
    if (to == null) return;
    f['parent'] = to;
    await LibraryStore.writeQuotes(qd);
    await _load();
  }

  Future<void> _confirmDeleteQFolder(Map<String, dynamic> f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('حذف المجلد', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
        content: Text('سيُحذف «${f['name']}» وكل ما بداخله نهائيًا.', style: TextStyle(color: AsfarPalette.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('حذف', style: TextStyle(color: Color(0xFFEF4444)))),
        ],
      ),
    );
    if (ok == true) await _deleteQFolder(f['id']);
  }

  Widget _qMore(Map<String, dynamic> f, {Color? color, List<Shadow>? shadows}) => Builder(
        builder: (bctx) => GestureDetector(
          onTap: () async {
            final v = await showLightMenu<String>(bctx, const [('تعديل', 'edit'), ('نقل', 'move'), ('حذف', 'del')]);
            if (v == 'edit') _editQFolder(f);
            if (v == 'move') _moveQFolder(f);
            if (v == 'del') _confirmDeleteQFolder(f);
          },
          child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.more_vert, size: 20, color: color ?? AsfarPalette.muted, shadows: shadows)),
        ),
      );

  /// المجلدات المنزَّلة كاملة محفوظة في التفضيلات، فتُعرف بلا فحص ملفات.
  Future<void> _loadQOffline() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getStringList('asfar_qoff_v1') ?? const [];
    if (mounted) setState(() => qoff..clear()..addAll(v));
  }

  Future<void> _saveQOffline() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('asfar_qoff_v1', qoff.toList());
  }

  /// تنزيل مجلد اقتباسات كاملًا: صوره وصور كل مجلداته الفرعية، فُيفتح بعدها بلا إنترنت.
  Future<void> _qcatDownload(QuoteFolder f) async {
    if (qprog.containsKey(f.id)) return;
    final imgs = qcat0.deepImagesOf(f.id);
    if (imgs.isEmpty) {
      setState(() => msg = 'لا صور في هذا المجلد.');
      return;
    }
    setState(() => qprog[f.id] = (0, imgs.length));
    var done = 0, failed = 0;
    for (final i in imgs) {
      try {
        await QuoteCache.fetch(i);
        done++;
      } catch (_) {
        failed++;
      }
      if (!mounted) return;
      setState(() => qprog[f.id] = (done + failed, imgs.length));
    }
    qoff.add(f.id);
    await _saveQOffline();
    if (!mounted) return;
    setState(() => qprog.remove(f.id));
    setState(() => msg = failed == 0
        ? 'نُزّل «${f.name}» كاملًا: $done صورة، ويُفتح بلا إنترنت.'
        : 'نُزّل «${f.name}»: $done صورة، وفشل $failed.');
  }

  /// بطاقة مجلد من كتالوج الاقتباسات: غلاف يُنزَّل عند الطلب، واسم وعدد ووسم.
  /// ارتفاع ثابت لسطرَي العنوان (13.5 × 1.3 × 2) ولسطر العدد، فلا يتحرّك صفُّ العدد
  /// بطول الاسم ولا تختلف أطوال بطاقات الشبكة.
  static const double _qTitleH = 36;
  static const double _qCountH = 18;

  /// أيقونة تنزيل المجلد بشكل أيقونة بطاقة الكتاب في كتبي نفسها
  /// (download_for_offline_outlined ١٨، وcheck_circle بلون التمييز عند الحفظ).
  Widget _qcatDlIcon({required (int, int)? prog, required bool off, VoidCallback? onTap}) {
    if (prog != null) {
      return SizedBox(
        width: 18,
        height: 18,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: CircularProgressIndicator(strokeWidth: 2, value: prog.$2 == 0 ? null : prog.$1 / prog.$2),
        ),
      );
    }
    return GestureDetector(
      onTap: onTap,
      child: Icon(
        off ? Icons.check_circle : Icons.download_for_offline_outlined,
        size: 18,
        color: off ? AsfarPalette.accent : AsfarPalette.muted,
      ),
    );
  }

  Widget _qcatCard(QuoteFolder f) {
    final n = f.count > 0 ? f.count : qcat0.imagesOf(f.id).length;
    final cover = f.cover.isNotEmpty
        ? f.cover
        : (qcat0.imagesOf(f.id).isNotEmpty ? qcat0.imagesOf(f.id).first.url : '');
    final prog = qprog[f.id];
    final off = qoff.contains(f.id);
    final nAll = f.count > 0 ? f.count : qcat0.deepImagesOf(f.id).length;
    return _card(GestureDetector(
      onTap: () => setState(() { qcatFolder = f.id; qcatPath = ''; msg = ''; }),
      child: LayoutBuilder(builder: (ctx, box) {
        // البطاقة في الشبكة مقاسها ثابت (GridView childAspectRatio)؛ الغلاف يأخذ الفائض
        // بـExpanded بدل AspectRatio ثابت، فلا يطفح العمود مهما كان ارتفاع الخلية.
        final bounded = box.maxHeight.isFinite;
        debugPrint('[qcatCard] h=${bounded ? box.maxHeight.toStringAsFixed(1) : "inf"} fixed=${(8 + _qTitleH + 2 + _qCountH)} slack=${bounded ? (box.maxHeight - (8 + _qTitleH + 2 + _qCountH)).toStringAsFixed(1) : "n/a"}');
        final coverBox = bounded
            ? Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: _QThumb(url: cover, id: 'cover:${f.id}')))
            : AspectRatio(aspectRatio: 1.25, child: ClipRRect(borderRadius: BorderRadius.circular(10), child: _QThumb(url: cover, id: 'cover:${f.id}')));
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        coverBox,
        const SizedBox(height: 8),
        // العنوان: سطران محجوزان دائمًا، فلا يقصّ اسمٌ طويل سطرَ العدد ولا يحرّكه.
        SizedBox(
          height: _qTitleH,
          child: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        ),
        const SizedBox(height: 2),
        // أيقونة التنزيل بنفس شكل بطاقة الكتاب في كتبي: ١٨ بكسل، صح عند الحفظ،
        // ودوّار أثناء التنزيل — في سطر العدد نفسه لا فوق الغلاف.
        SizedBox(
          height: _qCountH,
          child: Row(children: [
            Expanded(
              child: Text('${nAll > 0 ? nAll : n} صورة${f.cat.isNotEmpty ? ' · ${f.cat}' : ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, height: 1.2, color: AsfarPalette.muted)),
            ),
            _qcatDlIcon(prog: prog, off: off, onTap: off || prog != null ? null : () => _qcatDownload(f)),
          ]),
        ),
        ]);
      }),
    ));
  }

  /// العقدة المطابقة للمسار داخل شجرة المجلد.
  QuoteNode? _nodeAt(QuoteNode n, String path) {
    if (path.isEmpty) return n;
    if (n.path == path) return n;
    for (final c in n.children) {
      final k = _nodeAt(c, path);
      if (k != null) return k;
    }
    return null;
  }

  /// بطاقة مجلد فرعي داخل مجلد اقتباسات: غلافه من أول صورة فيه وعدد صوره كلها.
  Widget _qcatNodeCard(QuoteFolder f, QuoteNode n) {
    final cover = n.cover;
    return _card(GestureDetector(
      onTap: () => setState(() { qcatPath = n.path; msg = ''; }),
      child: LayoutBuilder(builder: (ctx, box) {
        final bounded = box.maxHeight.isFinite;
        debugPrint('[qcatNodeCard] h=${bounded ? box.maxHeight.toStringAsFixed(1) : "inf"} fixed=${(8 + _qTitleH + 2 + _qCountH)} slack=${bounded ? (box.maxHeight - (8 + _qTitleH + 2 + _qCountH)).toStringAsFixed(1) : "n/a"}');
        final inner = ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: cover == null
              ? Container(color: AsfarPalette.inset, child: Icon(Icons.folder_outlined, size: 32, color: AsfarPalette.muted))
              : _QThumb(url: cover.url, id: cover.id),
        );
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        bounded ? Expanded(child: inner) : AspectRatio(aspectRatio: 1.25, child: inner),
        const SizedBox(height: 8),
        // سطران محجوزان للعنوان، وسطر واحد ثابت للعدد: صفوف البطاقات تبقى على خط واحد
        // مهما طال الاسم أو قصر.
        SizedBox(
          height: _qTitleH,
          child: Text(n.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, height: 1.3, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        ),
        const SizedBox(height: 2),
        // نفس أيقونة بطاقة الكتاب، في سطر العدد. وحدّة التنزيل هي مجلد الكتالوج
        // الحاوي (لا يوجد تنزيل لمجلد فرعي وحده)، فالأيقونة تنزّله كله وتُظهر حالته.
        SizedBox(
          height: _qCountH,
          child: Row(children: [
            Expanded(
              child: Text('${n.deepCount} صورة${n.children.isNotEmpty ? ' · ${n.children.length} مجلد' : ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, height: 1.2, color: AsfarPalette.muted)),
            ),
            _qcatDlIcon(prog: qprog[f.id], off: qoff.contains(f.id), onTap: qoff.contains(f.id) || qprog[f.id] != null ? null : () => _qcatDownload(f)),
          ]),
        ),
        ]);
      }),
    ));
  }

  /// مجلد من الكتالوج مفتوحًا: صوره بنفس وضع العرض (قائمة أو شبكة)، وتفتح بالعارض نفسه.
  Widget _qcatFolderView() {
    final folder = qcat0.folders.where((f) => f.id == qcatFolder).firstOrNull;
    if (folder == null) {
      qcatFolder = '';
      return _quotesView();
    }
    // الشجرة تُبنى من مسار كل صورة (`path`)، فتعمل ولو غاب حقل `subfolders`.
    final root = qcat0.treeOf(folder.id);
    final node = _nodeAt(root, qcatPath) ?? root;
    final imgs = node.images;
    final subs = node.children;
    final all = qcat0.deepImagesOf(folder.id).length;
    final off = qoff.contains(folder.id);
    final up = qcatPath.isEmpty
        ? folder.parent
        : qcatPath.contains('/')
            ? qcatPath.substring(0, qcatPath.lastIndexOf('/'))
            : '';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
        _btn(qcatPath.isNotEmpty
            ? '← المجلد الأعلى'
            : (folder.parent.isEmpty ? '← المجلدات' : '← المجلد الأعلى'), () {
          if (qcatPath.isEmpty) {
            setState(() => qcatFolder = folder.parent);
          } else {
            setState(() => qcatPath = up);
          }
        }),
        Text(qcatPath.isEmpty ? folder.name : node.name,
            style: TextStyle(fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        _viewBtn('q', qgrid),
        if (qcatPath.isEmpty && all > 0 && !off)
          _btn(qprog[folder.id] != null ? 'يُنزَّل…' : 'تحميل المجلد',
              qprog[folder.id] != null ? null : () => _qcatDownload(folder), accent: true),
      ]),
      if (qcatPath.isEmpty && folder.note.isNotEmpty) _muted(folder.note),
      _muted(off
          ? 'محفوظ على الجهاز: $all صورة مع كل مجلداتها الفرعية، ويُفتح بلا إنترنت.'
          : '$all صورة في الشجرة كلها. أيقونة التحميل تنزّل المجلد كله بلا إنترنت.'),
      if (subs.isNotEmpty) ...[
        const SizedBox(height: 6),
        _flow([for (final k in subs) _qcatNodeCard(folder, k)], grid: qgrid, ratio: .9),
        const SizedBox(height: 10),
      ],
      if (imgs.isEmpty && subs.isEmpty)
        _muted('المجلد فارغ.')
      else if (imgs.isEmpty)
        _muted('لا صور في هذا المجلد نفسه؛ افتح مجلدًا فرعيًا.')
      else
        _flow([
          for (final i in imgs)
            GestureDetector(
              onTap: () => _viewCatalogImage(imgs, i.id),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: AspectRatio(aspectRatio: 1, child: _QThumb(url: i.url, id: i.id, cacheWidth: 400)),
              ),
            ),
        ], grid: qgrid, ratio: 1),
    ]);
  }

  Future<void> _viewCatalogImage(List<QuoteImage> imgs, String startId) async {
    final files = <String, File>{};
    for (final i in imgs) {
      final c = await QuoteCache.cached(i.id);
      if (c != null) files[i.id] = c;
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _ImageStripViewer(
        imgs: [for (final i in imgs) {'id': i.id, 'name': i.name}],
        files: files,
        startId: startId,
        catalog: true,
        onLoad: (id) async {
          final i = imgs.where((x) => x.id == id).firstOrNull;
          if (i == null) return null;
          try {
            return await QuoteCache.fetch(i);
          } catch (_) {
            return null;
          }
        },
        onDelete: (id) async {},
      ),
    ));
  }

  Widget _qcard(Map<String, dynamic> f) {
    final kids = _qk(f['id']).length, n = _l(qd['images']).where((i) => i['folder'] == f['id']).length;
    final cover = _l(qd['images']).where((i) => i['folder'] == f['id'] && qimg[i['id']] != null).firstOrNull;
    final tap = () => setState(() { qf = f['id']; msg = ''; confirm = ''; });
    final sub = '$n صورة${kids > 0 ? ' · $kids مجلد فرعي' : ''}';
    // بند ١٤: مجلد بلا صور مباشرة يأخذ شكل الموقع (بطاقة مدمجة بحد ملوّن)،
    // ومجلد فيه صور يبقى بطاقة كبيرة بصورة. أيقونة ⋮ تحت على الجانب الأيسر في الشكلين.
    if (n == 0) {
      return _card(
        Stack(children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f['name'], maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                if ((f['cat'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: _tag(f['cat'])),
                const SizedBox(height: 4),
                Text(sub, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
              ]),
            ),
          ),
          PositionedDirectional(bottom: 0, end: 0, child: _qMore(f)),
        ]),
        color: f['color']?.toString(),
        onTap: tap,
      );
    }
    return _card(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(child: cover != null ? Image.file(qimg[cover['id']]!, fit: BoxFit.cover, cacheWidth: 400) : Container(color: AsfarPalette.inset, child: Icon(Icons.folder_outlined, size: 40, color: AsfarPalette.muted))),
          ]),
        ),
        Stack(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f['name'], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            if ((f['cat'] ?? '').toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: _tag(f['cat'])),
            Text(sub, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
          ]),
        ),
        PositionedDirectional(bottom: 0, end: 0, child: _qMore(f)),
        ]),
      ]),
      color: f['color']?.toString(),
      onTap: tap,
    );
  }

  Widget _quotesView() {
    if (qcatFolder.isNotEmpty) return _qcatFolderView();
    if (qf.isEmpty) {
      final top = _qk('');
      final cats = <String>{for (final f in top) if ((f['cat'] ?? '').toString().isNotEmpty) f['cat'].toString()}.toList();
      final shown = top.where((f) => qcat.isEmpty || f['cat'] == qcat).toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _viewBtn('q', qgrid),
            const SizedBox(width: 8),
            _btn('+ مجلد جديد', () => _newQFolder(''), accent: true),
            const SizedBox(width: 8),
            _btn('رفع ملف مضغوط', busy ? null : _pickZip),
          ]),
        ),
        const SizedBox(height: 8),
        _field(qurl, 'رابط صورة أو ملف مضغوط (Dropbox أو رابط مباشر)', ltr: true),
        _muted('رابط ملف zip ينشئ مجلدًا جديدًا باسم الملف، ورابط صورة مفردة يُحفظ في مجلد «من الروابط».'),
        if (msg.isNotEmpty) _muted(msg),
        if (cats.isNotEmpty) _chips(cats, qcat, (c) => setState(() => qcat = c)),
        if (qcat0.folders.isNotEmpty) ...[
          _muted('من المكتبة: ${qcat0.folders.length} مجلدًا و${qcat0.images.length} صورة. تُحمَّل الصور عند الطلب وتُحفظ على الجهاز.'),
          _flow([for (final f in qcat0.folders) _qcatCard(f)], grid: qgrid, ratio: .9),
          const SizedBox(height: 14),
        ],
        if (shown.isNotEmpty) _flow([for (final f in shown) _qcard(f)], grid: qgrid, ratio: .9) else _muted('أنشئ مجلدًا وأضف صورك، أو ارفع ملف zip فيتحول إلى مجلد تلقائيًا.'),
      ]);
    }
    final f = _l(qd['folders']).where((x) => x['id'] == qf).firstOrNull;
    if (f == null) {
      qf = '';
      return _quotesView();
    }
    final imgs = _l(qd['images']).where((i) => i['folder'] == qf).toList()..sort((a, b) => asInt(a['at']).compareTo(asInt(b['at'])));
    final kids = _qk(qf);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
        _btn('← ${(f['parent'] ?? '').toString().isNotEmpty ? 'المجلد الأعلى' : 'المجلدات'}', () => setState(() { qf = (f['parent'] ?? '').toString(); msg = ''; confirm = ''; })),
        Text(_qpath(qf).map((x) => x['name']).join(' ‹ '), style: TextStyle(fontWeight: FontWeight.w800, color: AsfarPalette.text)),
      ]),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          _btn('+ إضافة صور', busy ? null : _pickImages, accent: true),
          const SizedBox(width: 8),
          _btn('رفع ملف مضغوط', busy ? null : _pickZip),
          const SizedBox(width: 8),
          _btn('+ مجلد فرعي', () => _newQFolder(qf)),
        ]),
      ),
      if (msg.isNotEmpty) _muted(msg),
      const SizedBox(height: 8),
      Row(children: [_btn('إضافة من رابط', busy ? null : _quoteLink), const SizedBox(width: 8), Expanded(child: _field(qurl, 'رابط صورة أو ملف مضغوط (Dropbox أو رابط مباشر)', ltr: true))]),
      const SizedBox(height: 10),
      if (kids.isNotEmpty) ...[_flow([for (final k in kids) _qcard(k)], grid: qgrid, ratio: .9), const SizedBox(height: 10)],
      if (imgs.isNotEmpty)
        GridView.count(
          crossAxisCount: 3,
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final i in imgs)
              GestureDetector(
                onTap: () => _viewImage(imgs, i['id']),
                onLongPress: () => _imageActions(i),
                child: ClipRRect(borderRadius: BorderRadius.circular(12), child: qimg[i['id']] != null ? Image.file(qimg[i['id']]!, fit: BoxFit.cover, cacheWidth: 300) : Container(color: AsfarPalette.inset)),
              ),
          ],
        )
      else if (kids.isEmpty)
        _muted('المجلد فارغ.'),
      _muted('تُحفظ الصور على الجهاز (أطول ضلع حتى 1600 بكسل) ولا تدخل في النسخة الاحتياطية. المجلدات المتداخلة حتى ${LibraryStore.maxQuoteDepth} مستويات.'),
    ]);
  }

  /// الضغط المطوّل على صورة اقتباس: نقل إلى مجلد، حذف، أو تحميل إلى معرض الجهاز.
  Future<void> _imageActions(Map<String, dynamic> it) async {
    final a = await showLightMenu<String>(context, const [('نقل إلى مجلد', 'move'), ('حذف', 'del'), ('تحميل إلى الجهاز', 'save')]);
    if (a == null || !mounted) return;
    if (a == 'move') {
      final folders = _l(qd['folders']);
      final opts = <(String, String)>[
        ('بدون مجلد', ''),
        for (final f in folders)
          if ('${f['id']}' != '${it['folder']}') (_qpath('${f['id']}').map((x) => '${x['name']}').join(' / '), '${f['id']}'),
      ];
      final to = await showLightMenu<String>(context, opts);
      if (to == null) return;
      it['folder'] = to;
      await LibraryStore.writeQuotes(qd);
      await _load();
      _say('نُقلت الصورة.');
      return;
    }
    if (a == 'del') {
      qd['images'] = _l(qd['images']).where((x) => x['id'] != it['id']).toList();
      await LibraryStore.writeQuotes(qd);
      await LibraryStore.delBlob('img', '${it['id']}');
      await _load();
      _say('حُذفت الصورة.');
      return;
    }
    final f = qimg[it['id']];
    if (f == null) {
      _say('الصورة غير محفوظة على الجهاز.');
      return;
    }
    try {
      final ok = await const MethodChannel('asfar/media').invokeMethod<bool>('saveImage', {'path': f.path, 'name': '${it['name'] ?? 'quote'}'});
      _say(ok == true ? 'تم حفظ الصورة في معرض الجهاز.' : 'تعذر حفظ الصورة في المعرض.');
    } catch (e) {
      _say('تعذر حفظ الصورة: $e');
    }
  }

  Future<void> _viewImage(List<Map<String, dynamic>> imgs, String startId) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _ImageStripViewer(
        imgs: imgs,
        files: qimg,
        startId: startId,
        onDelete: (id) async {
          qd['images'] = _l(qd['images']).where((x) => x['id'] != id).toList();
          await LibraryStore.writeQuotes(qd);
          await LibraryStore.delBlob('img', id);
          await _load();
        },
      ),
    ));
  }

  // ================= build =================
  Widget _tab(int i) => GestureDetector(
        onTap: () => setState(() { tab = i; msg = ''; menu = false; confirm = ''; }),
        child: IntrinsicWidth(child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          margin: const EdgeInsetsDirectional.only(end: 8),
          decoration: BoxDecoration(color: tab == i ? AsfarPalette.text : Colors.transparent, borderRadius: BorderRadius.circular(999), border: tab == i ? null : Border.all(color: AsfarPalette.border)),
          child: Text(tabs[i], style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tab == i ? AsfarPalette.bg : AsfarPalette.muted)),
        )),
      );

  Widget _resume() => FutureBuilder<(String, String, int)?>(
        future: LibraryLast.load(),
        builder: (c, snap) {
          final d = snap.data;
          final files = _l(ld['files']);
          final f = d == null ? null : files.cast<Map<String, dynamic>?>().firstWhere((x) => x!['id'].toString() == d.$1, orElse: () => null);
          if (d == null || f == null) return const SizedBox();
          return ResumeCard(
            loader: () async => ('library', '${d.$2}${d.$3 > 1 ? ' · صفحة ${d.$3}' : ''}'),
            onTap: () => _openBook(f, page: d.$3),
          );
        },
      );

  /// صف أزرار المكتبة أعلى البحث في «كتبي»: نفس أزرار مكتبة الجهاز ونفس الرابط.
  /// حقل الرابط في سطر مستقل بعرض الشاشة، فلا يفيض الصف ولا يُقطع منه شيء.
  Widget _topActions() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              _btn('+ مكتبة جديدة', _newLibrary, accent: true),
              const SizedBox(width: 8),
              _btn('رفع ملف مضغوط', busy ? null : _pickArchive),
              const SizedBox(width: 8),
              _btn('إضافة من رابط', busy ? null : _bookLink),
            ]),
          ),
          const SizedBox(height: 8),
          _field(burl, 'رابط كتاب (Dropbox أو رابط مباشر)', ltr: true),
        ],
      );

  /// إنشاء مكتبة جديدة من أعلى «كتبي»، ثم الانتقال إلى مكتبات الجهاز لرؤيتها.
  Future<void> _newLibrary() async {
    final n = await _ask('اسم المكتبة');
    if (n == null) return;
    (ld['folders'] as List).add({'id': LibraryStore.uid(), 'name': n, 'parent': ''});
    await LibraryStore.writeLibrary(ld);
    await _load();
    if (mounted) setState(() => catalogView = false);
  }

  /// صفحة «كتبي» الرئيسية هي المكتبات (الكتالوج). لا زر «الكتالوج» بعد اليوم؛
  /// زر واحد صغير للانتقال إلى ملفات الجهاز والرجوع منه.
  Widget _catalogSwitch() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(children: [
          _chip(catalogView ? 'على الجهاز' : 'المكتبة', false, () => setState(() => catalogView = !catalogView)),
        ]),
      );

  Widget _chip(String label, bool on, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: on ? AsfarPalette.accent.withValues(alpha: .22) : AsfarPalette.inset,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? AsfarPalette.accent.withValues(alpha: .55) : AsfarPalette.border),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (on) ...[Icon(Icons.check, size: 15, color: AsfarPalette.accentText), const SizedBox(width: 5)],
            Text(label,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? AsfarPalette.accentText : AsfarPalette.text)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    // الكتالوج له تمريرُه الخاص، فلا يجوز وضعه داخل قائمة أخرى بارتفاع غير محدود.
    if (tab == 0 && catalogView) {
      return Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(12, 14, 12, 0), child: Row(children: [for (var i = 0; i < 3; i++) _tab(i)])),
        const SizedBox(height: 12),
        _resume(),
        _catalogSwitch(),
        Expanded(child: LibraryCatalogScreen(embedded: true, header: _topActions(), openEntry: widget.initialEntry)),
      ]);
    }
    return ListView(padding: const EdgeInsets.fromLTRB(12, 14, 12, 20), children: [
      Row(children: [for (var i = 0; i < 3; i++) _tab(i)]),
      const SizedBox(height: 18),
      if (tab == 0) ...[
        _resume(),
        _catalogSwitch(),
        _booksView(),
      ] else if (tab == 1) _videosView() else _quotesView(),
    ]);
  }
}

/// Simple full-screen page for opening a book image or text file.
class _ViewerPage extends StatelessWidget {
  final String title;
  final Widget child;
  const _ViewerPage({required this.title, required this.child});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(backgroundColor: AsfarPalette.bg, foregroundColor: AsfarPalette.text, title: Text(title, style: const TextStyle(fontSize: 15))),
        body: child,
      );
}

/// Quote image viewer: strip of thumbnails on top, pinch/zoom image, zoom buttons, share and delete.
class _ImageStripViewer extends StatefulWidget {
  final List<Map<String, dynamic>> imgs;
  final Map<String, File> files;
  final String startId;
  final Future<void> Function(String id) onDelete;
  /// تحميل صورة الكتالوج عند الحاجة (لا تُنزَّل الصور كلها مقدمًا).
  final Future<File?> Function(String id)? onLoad;
  /// عارض الكتالوج: بلا حذف، لأن الصورة من المكتبة لا من الجهاز.
  final bool catalog;
  const _ImageStripViewer({required this.imgs, required this.files, required this.startId, required this.onDelete, this.onLoad, this.catalog = false});
  @override
  State<_ImageStripViewer> createState() => _ImageStripViewerState();
}

class _ImageStripViewerState extends State<_ImageStripViewer> {
  late String cur = widget.startId;
  late final Map<String, File> files = Map<String, File>.of(widget.files);
  final Set<String> loading = <String>{};
  final tc = TransformationController();
  bool confirmDel = false;

  @override
  void initState() {
    super.initState();
    _ensure(cur);
  }

  /// يطلب الصورة من الكتالوج مرة واحدة ويحفظها في الذاكرة للعرض.
  Future<void> _ensure(String id) async {
    if (files[id] != null || widget.onLoad == null || loading.contains(id)) return;
    loading.add(id);
    final f = await widget.onLoad!(id);
    if (!mounted) return;
    setState(() {
      if (f != null) files[id] = f;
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
    final f = files[cur];
    final item = widget.imgs.firstWhere((x) => x['id'] == cur, orElse: () => <String, dynamic>{});
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text((item['name'] ?? '').toString(), style: const TextStyle(fontSize: 14))),
      body: Column(children: [
        SizedBox(
          height: 68,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(6), children: [
            for (final x in widget.imgs)
              if (files[x['id']] != null || widget.onLoad != null)
                GestureDetector(
                  onTap: () {
                    setState(() { cur = x['id']; tc.value = Matrix4.identity(); confirmDel = false; });
                    _ensure(x['id']);
                  },
                  child: Container(
                    width: 56,
                    margin: const EdgeInsetsDirectional.only(end: 6),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: x['id'] == cur ? AsfarPalette.accent : Colors.transparent, width: 2)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: files[x['id']] != null
                          ? Image.file(files[x['id']]!, fit: BoxFit.cover, cacheWidth: 150)
                          : Container(color: AsfarPalette.inset, child: const Center(child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)))),
                    ),
                  ),
                ),
          ]),
        ),
        Expanded(child: f == null ? const SizedBox() : InteractiveViewer(transformationController: tc, minScale: 1, maxScale: 8, child: Center(child: Image.file(f)))),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Wrap(spacing: 8, alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
            IconButton(onPressed: () => _zoomBy(1.4), icon: const Icon(Icons.zoom_in, color: Colors.white)),
            IconButton(onPressed: () => _zoomBy(1 / 1.4), icon: const Icon(Icons.zoom_out, color: Colors.white)),
            TextButton(onPressed: () => tc.value = Matrix4.identity(), child: const Text('الحجم الأصلي')),
            TextButton(onPressed: f == null ? null : () => Share.shareXFiles([XFile(f.path, name: safeFileName((item['name'] ?? 'image').toString(), path: f.path, mime: 'image/png'))]), child: const Text('تنزيل')),
            if (!widget.catalog)
              TextButton(
                onPressed: () async {
                  if (!confirmDel) return setState(() => confirmDel = true);
                  await widget.onDelete(cur);
                  if (context.mounted) Navigator.pop(context);
                },
                child: Text(confirmDel ? 'تأكيد حذف الصورة' : 'حذف', style: const TextStyle(color: Color(0xFFEF4444))),
              ),
          ]),
        ),
      ]),
    );
  }
}

/// يرسم الصفحة الأولى من ملف PDF كصورة PNG صغيرة (مصغّرة الكتب).
Future<Uint8List?> pdfThumb(File file, {int width = 300}) async {
  try {
    final doc = await PdfDocument.openFile(file.path);
    try {
      if (doc.pages.isEmpty) return null;
      final page = doc.pages.first;
      final w = width.toDouble();
      final h = page.height > 0 ? page.height * w / page.width : w * 1.414;
      final img = await page.render(fullWidth: w, fullHeight: h);
      if (img == null) return null;
      try {
        final uiImg = await img.createImage();
        final bd = await uiImg.toByteData(format: ui.ImageByteFormat.png);
        uiImg.dispose();
        return bd?.buffer.asUint8List();
      } finally {
        img.dispose();
      }
    } finally {
      doc.dispose();
    }
  } catch (_) {
    return null;
  }
}

/// صورة اقتباس من الكتالوج: تُقرأ من المخزّن على الجهاز إن وُجدت، وإلا تُنزَّل مرة
/// واحدة وتُحفظ. لا مربّع أسود: مؤشّر تحميل، ثم أيقونة كسر عند الفشل.
class _QThumb extends StatefulWidget {
  final String url, id;
  final int cacheWidth;
  final BoxFit fit;
  const _QThumb({required this.url, required this.id, this.cacheWidth = 300, this.fit = BoxFit.cover});
  @override
  State<_QThumb> createState() => _QThumbState();
}

class _QThumbState extends State<_QThumb> {
  File? file;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.url.isEmpty) return;
    final have = await QuoteCache.cached(widget.id);
    if (have != null) {
      if (mounted) setState(() => file = have);
      return;
    }
    try {
      final f = await QuoteCache.fetch(QuoteImage(id: widget.id, folder: '', name: widget.id, url: widget.url));
      if (mounted) setState(() => file = f);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = file;
    if (f != null) return Image.file(f, fit: widget.fit, cacheWidth: widget.cacheWidth);
    return Container(
      color: AsfarPalette.inset,
      alignment: Alignment.center,
      child: failed
          ? Icon(Icons.broken_image_outlined, size: 18, color: AsfarPalette.muted)
          : const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
    );
  }
}
