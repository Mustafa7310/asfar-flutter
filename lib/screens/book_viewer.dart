import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/log.dart';
import '../core/file_names.dart';
import '../core/theme.dart';
import '../data/library_store.dart';

/// قارئ داخلي لملفات الكتب التي كانت تُسلَّم لتطبيق خارجي:
/// epub وdocx وcbz. كلها أرشيفات zip، فتُقرأ بنفس قارئ الأرشيف الموجود في
/// التطبيق بلا حزم إضافية، وتُعرض داخل التطبيق بلا خروج منه.
enum BookFormat { epub, docx, cbz, other }

BookFormat bookFormatOf(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.epub')) return BookFormat.epub;
  if (n.endsWith('.docx')) return BookFormat.docx;
  if (n.endsWith('.cbz')) return BookFormat.cbz;
  return BookFormat.other;
}

/// هل يُفتح هذا الملف داخل التطبيق؟
bool opensInApp(String name) => bookFormatOf(name) != BookFormat.other;

/// رسالة صريحة لِما لا يمكن تشغيله على أندرويد (ملفات ويندوز التنفيذية).
/// لا يُحاول التطبيق تشغيلها، ويعرض أقرب ما يفيد: معلومات الملف وإرساله لجهاز آخر.
String unsupportedNote(String name) {
  if (name.toLowerCase().endsWith('.exe')) {
    return 'ملفات exe برامج ويندوز ولا تعمل على أندرويد. أقرب حل: إرسال الملف إلى حاسوب، '
        'أو استخراج ما فيه إن كان حزمة تُفتح كأرشيف، أو البحث عن نسخة أندرويد من البرنامج.';
  }
  return 'هذه الصيغة لا تُعرض داخل التطبيق. يمكنك إرسال الملف إلى تطبيق آخر من الجهاز.';
}

// ---------------------------------------------------------------------------
// قارئ الكتاب
// ---------------------------------------------------------------------------

class BookViewerPage extends StatefulWidget {
  const BookViewerPage({super.key, required this.path, required this.title});
  final String path;
  final String title;

  /// العنوان كما يُعرض: بلا امتداد الملف (‎.epub‎ و‎.pdf‎ وغيرها).
  static String plainTitle(String t) =>
      t.replaceFirst(RegExp(r'\.(epub|pdf|docx?|cbz|cbr|txt|md|rtf|odt|html?)$', caseSensitive: false), '').trim();

  @override
  State<BookViewerPage> createState() => _BookViewerPageState();
}

class _BookViewerPageState extends State<BookViewerPage> {
  bool loading = true;
  String? error;
  BookFormat fmt = BookFormat.other;

  // epub / docx
  List<BookChapter> chapters = const [];
  int chapter = 0;

  // cbz
  List<Uint8List> pages = const [];
  int page = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final bytes = await File(widget.path).readAsBytes();
      fmt = bookFormatOf(widget.title);
      if (fmt == BookFormat.epub) {
        chapters = await parseEpub(bytes, widget.title);
        if (chapters.isEmpty) throw Exception('لا فصول قابلة للعرض في هذا الملف.');
      } else if (fmt == BookFormat.docx) {
        chapters = await parseDocx(bytes);
        if (chapters.isEmpty) throw Exception('لا نص في هذا المستند.');
      } else if (fmt == BookFormat.cbz) {
        pages = await parseCbz(bytes, widget.title);
        if (pages.isEmpty) throw Exception('لا صور في هذا الأرشيف.');
      } else {
        throw Exception(unsupportedNote(widget.title));
      }
      if (!mounted) return;
      setState(() => loading = false);
    } catch (e) {
      quietCatch(e);
      if (!mounted) return;
      setState(() {
        loading = false;
        error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          iconTheme: IconThemeData(color: AsfarPalette.text),
          title: Text(BookViewerPage.plainTitle(widget.title), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        ),
        body: _body(),
      ),
    );
  }

  Widget _body() {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (error != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(error!, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, height: 1.8, color: AsfarPalette.muted)),
          const SizedBox(height: 16),
          TextButton.icon(
            onPressed: () => Share.shareXFiles(
                [XFile(widget.path, name: safeFileName(widget.title, path: widget.path))]),
            icon: const Icon(Icons.ios_share, size: 18),
            label: const Text('إرسال الملف إلى تطبيق آخر'),
          ),
        ]),
      );
    }
    if (fmt == BookFormat.cbz) return _comic();
    return _text();
  }

  Widget _text() {
    final c = chapters[chapter.clamp(0, chapters.length - 1)];
    return Column(children: [
      if (chapters.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(children: [
            TextButton(
              onPressed: chapter > 0 ? () => setState(() => chapter--) : null,
              child: const Text('السابق'),
            ),
            Expanded(
              child: Text('${c.title} · ${chapter + 1} / ${chapters.length}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
            ),
            TextButton(
              onPressed: chapter < chapters.length - 1 ? () => setState(() => chapter++) : null,
              child: const Text('التالي'),
            ),
          ]),
        ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
          children: [
            if (c.title.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(c.title, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, height: 1.6, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              ),
            for (final b in c.blocks)
              if (b.image != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10, top: 2),
                  child: Image.memory(b.image!, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                )
              else
                Padding(
                  padding: EdgeInsets.only(bottom: b.heading ? 10 : 8),
                  child: Text(
                    b.text,
                    style: b.heading
                        ? TextStyle(fontSize: 15.5, height: 1.75, fontWeight: FontWeight.w700, color: AsfarPalette.text)
                        : TextStyle(fontSize: 15, height: 1.9, color: AsfarPalette.text),
                  ),
                ),
          ],
        ),
      ),
    ]);
  }

  Widget _comic() {
    return Column(children: [
      Expanded(
        child: PageView.builder(
          itemCount: pages.length,
          onPageChanged: (i) => setState(() => page = i),
          itemBuilder: (_, i) => InteractiveViewer(
            maxScale: 6,
            child: Center(child: Image.memory(pages[i], fit: BoxFit.contain)),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text('${page + 1} / ${pages.length}', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
      ),
    ]);
  }
}

class BookBlock {
  final String text;
  final bool heading;
  /// صورة داخل الكتاب (EPUB): تُرسم كما هي بدل نص.
  final Uint8List? image;
  const BookBlock(this.text, {this.heading = false, this.image});
}

class BookChapter {
  final String title;
  final List<BookBlock> blocks;
  const BookChapter(this.title, this.blocks);
}

// ---------------------------------------------------------------------------
// فك الأرشيف (epub/docx/cbz كلها zip)
// ---------------------------------------------------------------------------

Future<Map<String, Uint8List>> _entries(Uint8List bytes, String name) async {
  final a = await LibraryStore.readArchive(bytes, name, RegExp(r'.*'));
  return {for (final f in a.files) f.path: f.bytes};
}

String _decodeText(Uint8List b) => utf8.decode(b, allowMalformed: true);

/// فك رموز XML/HTML الشائعة.
String decodeEntities(String s) {
  var out = s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");
  out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
    final v = int.tryParse(m.group(1)!, radix: 16);
    return v == null ? m.group(0)! : String.fromCharCode(v);
  });
  out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final v = int.tryParse(m.group(1)!);
    return v == null ? m.group(0)! : String.fromCharCode(v);
  });
  return out;
}

/// يحوّل صفحة XHTML إلى فقرات نصية: العناوين تُعلَّم، وكل ما بين الوسوم نص.
/// [images] خريطة مسار الصورة داخل الحزمة -> بايتاتها، و[baseDir] مجلد الفصل داخل الحزمة.
List<BookBlock> htmlBlocks(String html, {Map<String, Uint8List>? images, String baseDir = ''}) {
  final imgKeys = <String>[];
  if (images != null) {
    html = html.replaceAllMapped(RegExp(r'<img\b[^>]*?src\s*=\s*"([^"]+)"[^>]*>', caseSensitive: false), (m) {
      final src = Uri.decodeFull(m.group(1)!).split('#').first;
      final key = _resolvePath(baseDir, src);
      if (!images.containsKey(key)) return '';
      imgKeys.add(key);
      return '\n\u0003${imgKeys.length - 1}\u0003\n';
    });
  }
  var h = html.replaceAll(RegExp(r'<(script|style)[\s\S]*?</\1>', caseSensitive: false), '');
  // رأس المستند (ومن فيه <title>) لا يُعرض في المتن: عنوان الكتاب يأتي من اسمه.
  h = h.replaceAll(RegExp(r'<head[\s\S]*?</head>', caseSensitive: false), '');
  h = h.replaceAll(RegExp(r'<h[1-6][^>]*>', caseSensitive: false), '\u0001');
  h = h.replaceAll(RegExp(r'</h[1-6]>', caseSensitive: false), '\u0002');
  h = h.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
  h = h.replaceAll(RegExp(r'</(p|div|li|tr|blockquote|section|article)>', caseSensitive: false), '\n');
  h = h.replaceAll(RegExp(r'<[^>]*>'), '');
  h = decodeEntities(h);
  final out = <BookBlock>[];
  final marker = RegExp(r'^\u0003(\d+)\u0003$');
  for (final raw in h.split('\n')) {
    var line = raw.replaceAll('\u0002', '').trim();
    final img = marker.firstMatch(line);
    if (img != null) {
      final idx = int.tryParse(img.group(1)!) ?? -1;
      final key = idx >= 0 && idx < imgKeys.length ? imgKeys[idx] : '';
      final bytes = images?[key];
      if (bytes != null && bytes.isNotEmpty) out.add(BookBlock('', image: bytes));
      continue;
    }
    final heading = line.contains('\u0001');
    line = line.replaceAll('\u0001', '').trim();
    if (line.isEmpty) continue;
    out.add(BookBlock(line, heading: heading));
  }
  return out;
}

/// يطابق مسار صورة نسبيًا مع مفاتيح الحزمة (بلا فواصل زائدة أو رموز).
String _resolvePath(String baseDir, String src) {
  final clean = src.startsWith('/') ? src.substring(1) : src;
  final candidates = <String>[
    if (baseDir.isNotEmpty) '$baseDir$clean',
    clean,
  ];
  final norm = <String>{for (final c in candidates) c.replaceAll('//', '/')};
  return norm.first;
}

// ---------------------------------------------------------------------------
// epub
// ---------------------------------------------------------------------------

Future<List<BookChapter>> parseEpub(Uint8List bytes, String name) async {
  final files = await _entries(bytes, name);
  String? find(String suffix) {
    for (final k in files.keys) {
      if (k.toLowerCase().endsWith(suffix.toLowerCase())) return k;
    }
    return null;
  }

  final opfPath = (() {
    final c = find('META-INF/container.xml');
    if (c == null) return find('.opf');
    final m = RegExp(r'full-path="([^"]+)"').firstMatch(_decodeText(files[c]!));
    return m?.group(1) ?? find('.opf');
  })();
  if (opfPath == null || !files.containsKey(opfPath)) {
    // ملف بلا OPF: نقرأ صفحات XHTML بترتيبها.
    final chapters = <BookChapter>[];
    for (final k in files.keys.where((k) => RegExp(r'\.x?html?$', caseSensitive: false).hasMatch(k)).toList()..sort()) {
      final blocks = htmlBlocks(_decodeText(files[k]!), images: files, baseDir: k.contains('/') ? k.substring(0, k.lastIndexOf('/') + 1) : '');
      if (blocks.isNotEmpty) chapters.add(_chapterOf(blocks, k));
    }
    return chapters;
  }

  final opf = _decodeText(files[opfPath]!);
  final baseDir = opfPath.contains('/') ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1) : '';
  final manifest = <String, String>{}; // id -> href
  for (final m in RegExp(r'<item\b[^>]*>').allMatches(opf)) {
    final tag = m.group(0)!;
    final id = RegExp(r'id="([^"]*)"').firstMatch(tag)?.group(1);
    final href = RegExp(r'href="([^"]*)"').firstMatch(tag)?.group(1);
    if (id != null && href != null) {
      manifest[id] = href;
    }
  }
  final spine = <String>[];
  for (final m in RegExp(r'<itemref\b[^>]*>').allMatches(opf)) {
    final idref = RegExp(r'idref="([^"]*)"').firstMatch(m.group(0)!)?.group(1);
    if (idref != null && manifest.containsKey(idref)) spine.add(manifest[idref]!);
  }
  final order = spine.isEmpty ? manifest.values.toList() : spine;
  final chapters = <BookChapter>[];
  for (final href in order) {
    final clean = Uri.decodeFull(href.split('#').first);
    final key = files.keys.firstWhere(
      (k) => k == '$baseDir$clean' || k.endsWith('/$clean') || k == clean,
      orElse: () => '',
    );
    if (key.isEmpty) continue;
    final blocks = htmlBlocks(_decodeText(files[key]!), images: files, baseDir: key.contains('/') ? key.substring(0, key.lastIndexOf('/') + 1) : '');
    if (blocks.isEmpty) continue;
    chapters.add(_chapterOf(blocks, key));
  }
  return chapters;
}

/// فصل بعنوانه من أول عنوان فيه، ويُحذف ذلك العنوان من المتن حتى لا يتكرر
/// (العنوان يُعرض في الرأس أصلًا).
BookChapter _chapterOf(List<BookBlock> blocks, String path) {
  final t = _titleOf(blocks, path);
  var body = blocks;
  if (blocks.isNotEmpty && blocks.first.heading && _plain(blocks.first.text) == _plain(t)) {
    body = blocks.sublist(1);
  }
  return BookChapter(t, body);
}

/// نص العنوان بلا أرقام ترقيم في أوله، للمقارنة بين عنوان الفصل وأول عنوان في المتن.
String _plain(String t) => t.replaceFirst(RegExp(r'^[0-9\u0660-\u0669]+\s*'), '').trim();

String _titleOf(List<BookBlock> blocks, String path) {
  // أرقام زائدة في أول العنوان (بقايا ترقيم المصدر) لا تُعرض.
  String clean(String t) => t.replaceFirst(RegExp(r'^[0-9\u0660-\u0669]+\s*'), '').trim();
  for (final b in blocks) {
    if (b.heading && b.text.length <= 120) {
      final c = clean(b.text);
      return c.isEmpty ? b.text : c;
    }
  }
  final first = blocks.first.text;
  if (first.length <= 60) return first;
  final file = path.split('/').last.replaceAll(RegExp(r'\.x?html?$', caseSensitive: false), '');
  return file;
}

// ---------------------------------------------------------------------------
// docx
// ---------------------------------------------------------------------------

Future<List<BookChapter>> parseDocx(Uint8List bytes) async {
  final files = await _entries(bytes, 'book.docx');
  final key = files.keys.firstWhere((k) => k.toLowerCase() == 'word/document.xml', orElse: () => '');
  if (key.isEmpty) throw Exception('ملف docx غير صالح: لا يوجد word/document.xml');
  final xml = _decodeText(files[key]!);
  final blocks = <BookBlock>[];
  for (final m in RegExp(r'<w:p\b[\s\S]*?</w:p>').allMatches(xml)) {
    final p = m.group(0)!;
    final style = RegExp(r'<w:pStyle\b[^>]*w:val="([^"]*)"').firstMatch(p)?.group(1) ?? '';
    final heading = RegExp(r'^(Heading[1-3]|Title)$', caseSensitive: false).hasMatch(style);
    final buf = StringBuffer();
    for (final t in RegExp(r'<w:(t|br|tab)\b[^>]*?(/>|>([\s\S]*?)</w:\1>)').allMatches(p)) {
      final tag = t.group(1)!;
      if (tag == 'br') {
        buf.write('\n');
      } else if (tag == 'tab') {
        buf.write(' ');
      } else {
        buf.write(t.group(3) ?? '');
      }
    }
    final text = decodeEntities(buf.toString()).trim();
    if (text.isEmpty) continue;
    blocks.add(BookBlock(text, heading: heading));
  }
  if (blocks.isEmpty) return const [];
  return [BookChapter('', blocks)];
}

// ---------------------------------------------------------------------------
// cbz
// ---------------------------------------------------------------------------

Future<List<Uint8List>> parseCbz(Uint8List bytes, String name) async {
  final files = await _entries(bytes, name);
  final keys = files.keys
      .where((k) => RegExp(r'\.(jpe?g|png|webp|gif|bmp)$', caseSensitive: false).hasMatch(k))
      .toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [for (final k in keys) files[k]!];
}
