import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/light_menu.dart';
import '../core/log.dart';
import '../core/theme.dart';
import '../data/library_catalog.dart';
import '../data/library_local.dart';
import '../data/library_store.dart';
import 'library_cards.dart';
import '../core/resume_card.dart';
import 'library.dart' show pdfThumb;
import 'book_viewer.dart' show parseEpub, opensInApp, BookViewerPage;
import 'pdf_marks.dart' show PdfMarkViewer;
import '../data/library_search.dart' show LibrarySearchHit;
import '../data/library_texts.dart' show LibraryTexts;
import 'library_search.dart' show LibrarySearchBar, LibrarySearchScreen;

/// تبويب «كتبي»: بطاقة «كمّل من حيث وقفت»، ثم أزرار المكتبة، ثم البحث، ثم
/// مكتبات المؤلفين (بصورة أو بحرف)، ثم الأقسام. ولكل مكتبة صفحتها: كتبها
/// بأغلفتها وأزرارها. والنبذة واللينكات في ورقة مستقلة تُفتح من «!».
/// صورة المؤلف كما في الكتالوج: تُقرأ من الأصول لتُحفظ مع المكتبة على الجهاز.
Future<Uint8List?> authorBytesOf(String? file) async {
  if (file == null || file.isEmpty) return null;
  try {
    final d = await rootBundle.load('assets/authors/$file');
    return d.buffer.asUint8List();
  } catch (e) {
    quietCatch(e);
    return null;
  }
}

class LibraryCatalogScreen extends StatefulWidget {
  const LibraryCatalogScreen({super.key, this.embedded = false, this.header, this.openEntry = ''});

  /// معرّف مكتبة يُفتح تلقائيًا بعد التحميل (من إشعار مثلًا).
  final String openEntry;
  final bool embedded;

  /// صف الأزرار الذي ترسمه الشاشة الأم (مكتبة الجهاز) ويُعرض أعلى البحث.
  final Widget? header;
  @override
  State<LibraryCatalogScreen> createState() => _LibraryCatalogScreenState();
}

class _LibraryCatalogScreenState extends State<LibraryCatalogScreen> {
  LibraryCatalog? cat;
  /// معرّف المكتبة التي يجري تنزيلها كاملة الآن (زر التحميل في بطاقتها).
  String dlLib = '';
  Map<String, String> photos = {};
  String q = '';
  String? err;

  /// عرض المكتبات: قائمة أو شبكة، محفوظ على الجهاز مع بقية أقسام المكتبة.
  bool grid = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadViewMode();
  }

  Future<void> _loadViewMode() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('asfar_view_mode_v1');
      if (raw == null) return;
      final m = jsonDecode(raw) as Map;
      if (mounted) setState(() => grid = m['l'] == true);
    } catch (e) {
      quietCatch(e);
    }
  }

  Future<void> _toggleView() async {
    setState(() => grid = !grid);
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString('asfar_view_mode_v1');
      Map m = {};
      if (raw != null) m = jsonDecode(raw) as Map;
      m['l'] = grid;
      await p.setString('asfar_view_mode_v1', jsonEncode(m));
    } catch (e) {
      quietCatch(e);
    }
  }

  /// زر تبديل العرض: حبة كاملة بنص وأيقونة، فلا يُقطع ولا يضيع بين الأزرار.
  Widget _viewBtn() => Semantics(
        button: true,
        label: grid ? 'عرض قائمة' : 'عرض شبكة',
        child: GestureDetector(
          onTap: _toggleView,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: AsfarPalette.inset,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AsfarPalette.border),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(grid ? Icons.view_list_outlined : Icons.grid_view_outlined, size: 18, color: AsfarPalette.text),
              const SizedBox(width: 6),
              Text(grid ? 'قائمة' : 'شبكة', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ]),
          ),
        ),
      );

  /// بطاقة مكتبة في وضع الشبكة: صورة المؤلف أو حرفه، ثم الاسم والعدد.
  Widget _tile(LibraryEntry l) {
    final file = photos[l.name];
    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LibraryEntryScreen(entry: l, photo: file))),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 1,
            child: file == null
                ? Container(color: AsfarPalette.inset, alignment: Alignment.center, child: libLetterTile(l.name, side: 64))
                : Image.asset('assets/authors/$file', fit: BoxFit.cover, errorBuilder: (_, __, ___) => libLetterTile(l.name, side: 64)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
            child: Text(displayName(l), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Text('${l.visibleBooks.length} ملف${l.otherCount > 0 ? ' · ${l.otherCount} آخر' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
          ),
        ]),
      ),
    );
  }

  Future<void> _load() async {
    // نصوص التفريغ والاقتباسات: تحديث صامت (مرة كل ٢٤ ساعة) من مصدره المعزول،
    // وفشله لا يوقف الكتالوج ولا يُظهر خطأ.
    unawaited(LibraryTexts.refresh());
    try {
      final c = await LibraryCatalog.load();
      final p = await LibraryCatalog.authorImages();
      if (!mounted) return;
      setState(() {
        cat = c;
        photos = p;
        err = c == null || c.libraries.isEmpty ? 'تعذر تحميل الكتالوج، ولا نسخة محفوظة على الجهاز بعد.' : null;
      });
      _openRequested(c);
    } catch (e) {
      if (mounted) setState(() => err = 'تعذر تحميل الكتالوج.');
    }
  }

  bool _openedRequested = false;

  /// يفتح المكتبة المطلوبة من إشعار، مرة واحدة، وبلا انهيار لو لم تُوجد.
  void _openRequested(LibraryCatalog? c) {
    if (_openedRequested || widget.openEntry.isEmpty || c == null) return;
    final e = c.libraries.where((l) => l.id == widget.openEntry).firstOrNull;
    if (e == null) return;
    _openedRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => LibraryEntryScreen(entry: e, photo: photos[e.name]),
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    final body = cat == null
        ? Center(child: err != null ? Text(err!, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)) : const CircularProgressIndicator())
        : _list(cat!);
    if (widget.embedded) return body;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          iconTheme: IconThemeData(color: AsfarPalette.text),
          title: Text('كتبي', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        ),
        body: body,
      ),
    );
  }

  LibraryBook? _bookById(String id) {
    for (final l in (cat?.libraries ?? const <LibraryEntry>[])) {
      for (final b in l.books) {
        if (b.id == id) return b;
      }
    }
    return null;
  }

  Future<void> _openSearch() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: LibrarySearchScreen(onOpen: _openSearchHit),
      ),
    ));
  }

  /// فتح نتيجة بحث على صفحتها: PDF على الصفحة نفسها، والنص في قارئه.
  Future<void> _openSearchHit(LibrarySearchHit h) async {
    final b = _bookById(h.bookId);
    if (b == null) {
      // معرّفات الفهرس لا تطابق كتالوج الجهاز، فالفتح يتم على الملف المنشور
      // (books-v1/books-v2/books-epub) عبر مانيفست الكتب، على الصفحة نفسها.
      if (h.bookUrl.isEmpty) {
        _note('هذا الكتاب غير متاح في كتالوج المكتبة الآن، ولا رابط منشور له.');
        return;
      }
      if (!h.isPdf) {
        _note('الكتاب منشور بصيغة نصية (${h.format}) — افتحه من المكتبة بعد تنزيله.');
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: AsfarPalette.bg,
            appBar: AppBar(
                backgroundColor: AsfarPalette.bg,
                elevation: 0,
                iconTheme: IconThemeData(color: AsfarPalette.text),
                title: Text(h.bookTitle, style: TextStyle(fontSize: 14, color: AsfarPalette.text))),
            body: PdfMarkViewer(
              path: '',
              url: h.bookUrl,
              bookId: h.bookId,
              title: h.bookTitle,
              initialPage: h.page,
              onPage: (_) {},
            ),
          ),
        ),
      ));
      return;
    }
    final local = LibraryLocal.find(b.title);
    if (h.isPdf) {
      if (local != null) {
        final file = await LibraryStore.getBlob('book', '${local['id']}');
        if (file == null) return _note('الملف غير موجود على الجهاز.');
        final fid = '${local['id']}', fname = '${local['name']}';
        await LibraryLast.save(fid, fname, h.page);
        if (!mounted) return;
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              backgroundColor: AsfarPalette.bg,
              appBar: AppBar(
                  backgroundColor: AsfarPalette.bg,
                  elevation: 0,
                  iconTheme: IconThemeData(color: AsfarPalette.text),
                  title: Text(fname, style: TextStyle(fontSize: 14, color: AsfarPalette.text))),
              body: PdfMarkViewer(
                path: file.path,
                bookId: fid,
                title: fname,
                initialPage: h.page,
                onPage: (n) => LibraryLast.save(fid, fname, n),
              ),
            ),
          ),
        ));
        return;
      }
      if (!b.hasLink) return _note('الملف محفوظ على القرص ولا رابط عام له بعد، فلا يُفتح على الصفحة من هنا.');
      String url;
      try {
        url = await streamableUrl(b.link);
      } catch (e) {
        quietCatch(e);
        _note('تعذّر تجهيز رابط الكتاب. تحقق من الاتصال بالإنترنت ثم أعد المحاولة.');
        return;
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: AsfarPalette.bg,
            appBar: AppBar(
                backgroundColor: AsfarPalette.bg,
                elevation: 0,
                iconTheme: IconThemeData(color: AsfarPalette.text),
                title: Text(b.title, style: TextStyle(fontSize: 14, color: AsfarPalette.text))),
            body: PdfMarkViewer(
              path: '',
              url: url,
              bookId: b.id,
              title: b.title,
              initialPage: h.page,
              onPage: (_) {},
            ),
          ),
        ),
      ));
      return;
    }
    // كتاب نصي: يُفتح في قارئه. الانتقال إلى الموضع نفسه داخل النص لم يُنفَّذ بعد.
    if (local != null) {
      final file = await LibraryStore.getBlob('book', '${local['id']}');
      if (file == null) return _note('الملف غير موجود على الجهاز.');
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: BookViewerPage(path: file.path, title: '${local['name']}'),
        ),
      ));
      return;
    }
    _note('هذا الكتاب غير منزَّل على الجهاز؛ نزّله من مكتبته ثم افتحه من النتيجة.');
  }

  Widget _searchField() => TextField(
        style: TextStyle(fontSize: 13.5, color: AsfarPalette.text),
        decoration: InputDecoration(
          hintText: 'ابحث عن مؤلف أو قسم أو كتاب',
          hintStyle: TextStyle(fontSize: 13, color: AsfarPalette.muted),
          prefixIcon: Icon(Icons.search, size: 20, color: AsfarPalette.muted),
          isDense: true,
          filled: true,
          fillColor: AsfarPalette.inset,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: AsfarPalette.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: AsfarPalette.border)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide(color: AsfarPalette.accent.withValues(alpha: .7))),
        ),
        onChanged: (t) => setState(() => q = t.trim()),
      );

  Widget _list(LibraryCatalog c) {
    final authors = [for (final l in c.authors) if (q.isEmpty || l.name.contains(q)) l];
    final sections = [for (final l in c.sections) if (q.isEmpty || l.name.contains(q)) l];
    // البحث في المكتبة كلها: عناوين الكتب وأسماء ملفاتها كذلك، لا أسماء المكتبات وحدها.
    final bookHits = q.isEmpty
        ? const <(LibraryEntry, LibraryBook)>[]
        : [
            for (final l in c.libraries)
              for (final b in l.visibleBooks)
                if (b.title.contains(q) || b.filename.contains(q)) (l, b),
          ];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      if (widget.header != null) widget.header!,
      const SizedBox(height: 8),
      LibrarySearchBar(onTap: _openSearch),
      const SizedBox(height: 10),
      Row(children: [Expanded(child: _searchField()), const SizedBox(width: 8), _viewBtn()]),
      const SizedBox(height: 12),
      if (bookHits.isNotEmpty) ...[
        Text('كتب تطابق «$q» (${bookHits.length})', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const SizedBox(height: 8),
        for (final h in bookHits.take(60))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: libCard(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LibraryEntryScreen(entry: h.$1, photo: photos[h.$1.name]))),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Icon(Icons.menu_book_outlined, size: 18, color: AsfarPalette.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(h.$2.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AsfarPalette.text)),
                      Text(displayName(h.$1), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
                    ]),
                  ),
                  Text(h.$2.format.toUpperCase(), style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 10),
      ],
      if (grid) ...[
        GridView.count(
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: .82,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [for (final l in authors) _tile(l)],
        ),
        if (sections.isNotEmpty) ...[
          _head('الأقسام'),
          GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: .82,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final l in sections) _tile(l)],
          ),
        ],
      ] else ...[
        for (final l in authors) _row(l),
        if (sections.isNotEmpty) ...[
          _head('الأقسام'),
          for (final l in sections) _row(l),
        ],
      ],
    ]);
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
      );

  /// اسم المكتبة كما يُعرض: مكتبات المؤلفين تُسبق بـ«مكتبة»، والأقسام بأسمائها.
  static String displayName(LibraryEntry l) => l.isAuthor ? 'مكتبة ${l.name}' : l.name;

  /// بطاقة المكتبة: المكوّن المشترك نفسه الذي ترسم به مكتبة الجهاز، لا نسخة تشبهه.
  Widget _row(LibraryEntry l) {
    final file = photos[l.name];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: LibraryCard(
        name: displayName(l),
        meta: '${l.visibleBooks.length} ملف${l.otherCount > 0 ? ' · ${l.otherCount} ملف آخر' : ''}',
        cover: file == null
            ? null
            : Image.asset('assets/authors/$file', fit: BoxFit.cover, errorBuilder: (_, __, ___) => libLetterTile(l.name)),
        letter: file == null ? l.name : null,
        trailing: [
          _icon(Icons.info_outline, 'نبذة المؤلف', () => showAuthorSheet(context, l, file)),
          // زر التحميل مكان زر الاختيارات: ينزّل كل ملفات المكتبة لتُفتح بلا إنترنت.
          _icon(dlLib == l.id ? Icons.downloading : Icons.download_for_offline_outlined,
              dlLib == l.id ? 'جارٍ التنزيل' : 'تحميل المكتبة أوفلاين',
              dlLib == l.id ? () {} : () => _downloadLibrary(l)),
        ],
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LibraryEntryScreen(entry: l, photo: file))),
      ),
    );
  }
  /// صورة المؤلف كما في الكتالوج: تُقرأ من الأصول لتُحفظ مع المكتبة على الجهاز.
  Future<Uint8List?> _authorBytes(String? file) => authorBytesOf(file);

  /// تنزيل مكتبة كاملة أوفلاين: كل ملفاتها واحدًا بعد الآخر، مع تخطي المنزَّل.
  Future<void> _downloadLibrary(LibraryEntry l) async {
    if (dlLib.isNotEmpty) return;
    final books = [for (final b in l.visibleBooks) if (b.openable && (b.hasLink || b.hasParts)) b];
    if (books.isEmpty) {
      _note('لا ملفات قابلة للتنزيل في هذه المكتبة.');
      return;
    }
    setState(() => dlLib = l.id);
    var done = 0, skipped = 0, failed = 0;
    try {
      for (final b in books) {
        if (LibraryLocal.find(b.title) != null) {
          skipped++;
          continue;
        }
        try {
          if (b.hasParts) {
            await LibraryLocal.downloadParts(displayName(l), title: b.title, urls: b.downloadUrls, format: b.format);
          } else {
            await LibraryLocal.download(displayName(l), title: b.title, link: b.link, format: b.format);
          }
          done++;
          // المصغّرة تُبنى مع التنزيل، فتظهر البطاقة بغلافها فورًا في «على الجهاز».
          final nf = LibraryLocal.find(b.title);
          if (nf != null) {
            try {
              await _thumbOf(nf);
            } catch (e) {
              quietCatch(e);
            }
          }
        } catch (_) {
          failed++;
        }
      }
      // تُحفظ هوية المكتبة معها: الصورة والنبذة واللينكات، فتُعرض في «على الجهاز» كبطاقة الكتالوج.
      await LibraryLocal.saveLibraryMeta(
        displayName(l),
        photo: await _authorBytes(photos[l.name]),
        bio: l.bio,
        links: l.links,
      );
      _note('تم تنزيل المكتبة: $done ملفًا${skipped > 0 ? '، و$skipped كان منزَّلًا' : ''}${failed > 0 ? '، وفشل $failed' : ''}.');
    } finally {
      if (mounted) setState(() => dlLib = '');
    }
  }

  void _note(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }


}

/// أيقونة صف أزرار بطاقة الكتاب: مقاس ثابت صغير، فلا يفيض الصف ولا يُقطع «فتح».
Widget _actIcon(IconData i, String tip, VoidCallback onTap, {Color? color}) => Tooltip(
      message: tip,
      child: InkResponse(
        onTap: onTap,
        radius: 18,
        child: SizedBox(
          width: 26,
          height: 30,
          child: Icon(i, size: 17, color: color ?? AsfarPalette.muted),
        ),
      ),
    );

Widget _icon(IconData i, String tip, VoidCallback onTap, {Color? color, bool tight = false}) => IconButton(
      onPressed: onTap,
      icon: Icon(i, size: tight ? 17 : 20, color: color ?? AsfarPalette.muted),
      tooltip: tip,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: tight ? 24 : 34, minHeight: tight ? 27 : 34),
      visualDensity: VisualDensity.compact,
    );

/// روابط جاهزة للبث بعد تتبّع التحويل (أرشيف الإنترنت يرد 302 على سيرفر عقدة).
/// روابط البثّ النهائية بعد تتبّع التحويل، ومتى حُصل عليها.
/// مهم: روابط GitHub Releases تتحوّل إلى رابط موقّع على release-assets.githubusercontent.com
/// وصلاحيته ساعة واحدة (وسم se في الرابط). تخزينه بلا تاريخ كان يجعل الكتاب
/// يُفتح على رابط منتهٍ بعد ساعة، فيقف التحميل عند جزء صغير ثم يفشل.
final Map<String, ({String url, DateTime at})> _streamUrls = {};
const _streamTtl = Duration(minutes: 15);

/// هل انتهت صلاحية رابط موقّع؟ يُقرأ وسم se (وقت انتهاء UTC) إن وُجد.
bool streamUrlExpired(String url, {DateTime? now}) {
  try {
    final se = Uri.parse(url).queryParameters['se'];
    if (se == null || se.isEmpty) return false;
    final end = DateTime.tryParse(se);
    if (end == null) return false;
    return (now ?? DateTime.now().toUtc()).isAfter(end.subtract(const Duration(minutes: 2)));
  } catch (_) {
    return false;
  }
}

/// الرابط النهائي الذي يمكن القراءة منه بالتدريج (Range).
///
/// أرشيف الإنترنت يرد 302 من archive.org/download إلى سيرفر عقدة (dn…ca.archive.org)،
/// وقارئ الـPDF يحتاج الرابط النهائي مع بقاء هيدر Range. لذلك نتتبّع التحويل صراحةً
/// (HEAD بلا followRedirects، ثم نأخذ Location)، ونتحقق بعدها بطلب أول بايت أن
/// القراءة بأجزاء شغالة فعلًا. على الويب لا نعمل fetch (لا CORS من الأرشيف) ونُرجع
/// الرابط كما هو ليفتحه المتصفح مباشرة.
Future<String> streamableUrl(String url, {Duration timeout = const Duration(seconds: 20)}) async {
  final src = url.trim();
  if (kIsWeb || !src.startsWith('http')) return src;
  final known = _streamUrls[src];
  if (known != null &&
      DateTime.now().difference(known.at) < _streamTtl &&
      !streamUrlExpired(known.url)) {
    return known.url;
  }
  final client = http.Client();
  try {
    var cur = Uri.parse(src);
    for (var hop = 0; hop < 5; hop++) {
      final head = http.Request('HEAD', cur)..followRedirects = false;
      final res = await client.send(head).timeout(timeout);
      final loc = res.headers['location'] ?? '';
      try {
        await res.stream.drain<void>();
      } catch (_) {}
      if (res.statusCode >= 300 && res.statusCode < 400 && loc.isNotEmpty) {
        cur = cur.resolve(loc);
        continue;
      }
      if (res.statusCode != 200 && res.statusCode != 206) throw Exception('HTTP ${res.statusCode}');
      final probe = http.Request('GET', cur)
        ..followRedirects = false
        ..headers['Range'] = 'bytes=0-0';
      final pr = await client.send(probe).timeout(timeout);
      try {
        await pr.stream.drain<void>();
      } catch (_) {}
      if (pr.statusCode != 206 && pr.statusCode != 200) throw Exception('HTTP ${pr.statusCode}');
      final finalUrl = cur.toString();
      _streamUrls[src] = (url: finalUrl, at: DateTime.now());
      return finalUrl;
    }
    throw Exception('too many redirects');
  } finally {
    client.close();
  }
}

/// حجم الأجزاء الكلي من الكتالوج نفسه (بالبايت)، أو null إن لم تكن الأجزاء محدّدة الحجم.
int? partsBytesOf(LibraryBook b) {
  var n = 0;
  for (final p in b.parts) {
    if (p.bytes <= 0) return null;
    n += p.bytes;
  }
  return n > 0 ? n : null;
}

/// تأكيد صريح قبل تنزيل كتاب على أجزاء: حجمه الكلي واضح، والتنزيل هو الإجراء
/// الوحيد الذي يبدأ من هنا. لا يبدأ شيء قبل موافقته.
Future<bool> confirmPartsDownload(BuildContext context, LibraryBook b) async {
  final bytes = partsBytesOf(b);
  final gb = bytes == null ? '' : (bytes / (1024 * 1024 * 1024)).toStringAsFixed(2);
  final mb = bytes == null ? '' : (bytes / (1024 * 1024)).round().toString();
  final size = bytes == null
      ? (sizeLabel(b).isEmpty ? 'غير معروف الحجم' : sizeLabel(b))
      : '$gb ج.ب ($mb م.ب)';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AsfarPalette.card,
      title: Text('تنزيل كتاب على أجزاء', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
      content: Text(
        '«${b.title}» مقسّم إلى ${b.parts.length} أجزاء، وحجمه الكلي $size.\n\n'
        'لا يوجد له رابط واحد يمكن القراءة منه أونلاين، فالتنزيل الكامل هو الطريقة الوحيدة لفتحه، '
        'ويحتاج مساحة على الهاتف ووقتًا بحسب سرعة النت.',
        style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.text),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('تنزيل $size')),
      ],
    ),
  );
  return ok == true;
}

/// حجم الكتاب كما يُعرض على البطاقة؛ فراغ إذا لم يكن في الكتالوج حجم، فلا يُكتب رقم مخترع.
String sizeLabel(LibraryBook b) {
  if (b.sizeMb <= 0) return '';
  if (b.sizeMb >= 1024) return '${(b.sizeMb / 1024).toStringAsFixed(2)} GB';
  if (b.sizeMb >= 100) return '${b.sizeMb.round()} MB';
  return '${b.sizeMb.toStringAsFixed(1)} MB';
}

/// رابط غلاف الكتاب إن كان الكتالوج يعطي رابطًا مباشرًا، وإلا فراغ.
/// عنوان أصول الأغلفة: نفس الملفات المرفقة، مرفوعة في إصدار واحد، فتُقرأ من
/// الشبكة وتُحفظ على الجهاز حين لا تُقرأ من المرفقات.
const coversBase = 'https://github.com/Mustafa7310/asfar-flutter/releases/download/covers-v1/';

/// رابط غلاف الكتاب: من الكتالوج إن كان رابطًا، أو مشتقًا من مسار الغلاف
/// (`authors/س/ملف.jpg` بعد حذف مقطع covers) ببصمة SHA-1 هي اسم الأصل.
String coverUrl(LibraryBook b) {
  final c = b.cover.trim();
  if (c.startsWith('http://') || c.startsWith('https://')) return c;
  if (c.isEmpty || !c.toLowerCase().endsWith('.jpg')) return '';
  final parts = c.split('/').where((x) => x.isNotEmpty && x != 'covers').toList();
  if (parts.length < 2) return '';
  final h = sha1.convert(utf8.encode(parts.join('/'))).toString().substring(0, 16);
  return '${coversBase}c_$h.jpg';
}

/// غلاف الكتاب: يُنزَّل مرة واحدة ويُحفظ على الجهاز، فلا يُطلب من الشبكة ثانية.
class CoverCache {
  static final _mem = <String, File>{};

  static Future<File?> get(String url) async {
    final hit = _mem[url];
    if (hit != null && await hit.exists()) return hit;
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/covers');
      await dir.create(recursive: true);
      final name = sha1.convert(url.codeUnits).toString();
      final f = File('${dir.path}/$name.img');
      if (await f.exists() && await f.length() > 512) {
        _mem[url] = f;
        return f;
      }
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200 || r.bodyBytes.length < 512) return null;
      await f.writeAsBytes(r.bodyBytes, flush: true);
      _mem[url] = f;
      return f;
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }
}

/// وجه الغلاف البديل حين لا صورة: شكل أنيق بلا مربّع أسود فاضي — أيقونة كتاب
/// وصيغة الملف، ولا يتكرر العنوان (العنوان مرة واحدة تحت البطاقة).
Widget bookCoverFallback(LibraryBook b) => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF23252B), Color(0xFF17181C)]),
        ),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.menu_book_outlined, size: 26, color: AsfarPalette.muted.withValues(alpha: .75)),
          const SizedBox(height: 8),
          Text(b.format.trim().isEmpty ? 'كتاب' : b.format.trim().toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: .5, color: AsfarPalette.muted)),
        ]),
      );

/// المنصة من نص الرابط: مفتاح للأيقونة واسم للعرض.
(String, String) _platform(String label, String url) {
  final l = label.trim();
  final u = url.toLowerCase();
  if (l.contains('يوتيوب') || l.contains('فيديو') || u.contains('youtu')) return ('youtube', 'يوتيوب');
  if (l == 'X' || l.contains('إكس') || l.contains('تويتر') || u.contains('x.com') || u.contains('twitter')) return ('x', 'X');
  if (l.contains('فيسبوك') || u.contains('facebook')) return ('facebook', 'فيسبوك');
  if (l.contains('تليجرام') || l.contains('تيليجرام') || u.contains('t.me') || u.contains('telegram')) return ('telegram', 'تيليجرام');
  if (l.contains('إنستجرام') || l.contains('انستجرام') || u.contains('instagram')) return ('instagram', 'إنستجرام');
  return ('web', l.isEmpty ? 'رابط' : l);
}

/// ما يميّز حسابين على المنصة نفسها: المعرّف من الرابط لا اسم المنصة المكرر.
String _handle(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return '';
  if (u.host.contains('youtu.be')) return 'فيديو';
  final seg = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.isEmpty) return u.host.replaceFirst('www.', '');
  if (seg.contains('channel')) return 'قناة';
  if (seg.contains('user') && seg.length > 1) return '@${seg[seg.indexOf('user') + 1]}';
  final last = seg.last;
  return last.startsWith('@') ? last : '@$last';
}

/// أيقونات المنصات: مرسومة هنا بلا حزمة خارجية.
Widget _brand(String key, Color c, double s) {
  switch (key) {
    case 'instagram':
      return CustomPaint(size: Size(s, s), painter: _InstaPainter(c));
    case 'telegram':
      return Icon(Icons.send, size: s, color: c);
    case 'youtube':
      return Icon(Icons.smart_display, size: s, color: c);
    case 'x':
      return Icon(Icons.close, size: s, color: c);
    case 'facebook':
      return Icon(Icons.facebook, size: s, color: c);
    default:
      return Icon(Icons.public, size: s, color: c);
  }
}

class _InstaPainter extends CustomPainter {
  _InstaPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round;
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(1, 1, size.width - 2, size.height - 2), const Radius.circular(6));
    canvas.drawRRect(r, p);
    canvas.drawCircle(Offset(size.width / 2, size.height / 2), size.width * .22, p);
    canvas.drawCircle(Offset(size.width * .76, size.height * .24), size.width * .055, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _InstaPainter old) => old.color != color;
}

/// ورقة النبذة واللينكات: صورة المؤلف وحرفه، نبذة، ثم «تابعه على» بأيقونات المنصات.
Future<void> showAuthorSheet(BuildContext context, LibraryEntry l, String? photo) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AsfarPalette.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        // الرابط نفسه لا يُعرض مرتين: تُطبَّع الروابط (بلا استعلام) ويُحذف المكرر.
        final seen = <String>{};
        final links = <MapEntry<String, String>>[];
        for (final k in l.links) {
          final key = '${_platform(k.key, k.value).$1}|${k.value.split('?').first.replaceAll(RegExp(r'/+$'), '')}';
          if (seen.add(key)) links.add(k);
        }
        final counts = <String, int>{};
        for (final k in links) {
          final p = _platform(k.key, k.value).$1;
          counts[p] = (counts[p] ?? 0) + 1;
        }
        // ترتيب حسب المنصة: روابط المنصة نفسها جنب بعضها (يوتيوب ثم X ثم
        // فيسبوك ثم تليجرام ثم إنستجرام ثم بقية المواقع)، وكل منصة بترتيب ورودها.
        const order = ['youtube', 'x', 'facebook', 'telegram', 'instagram', 'web'];
        links.sort((a, b) {
          final pa = _platform(a.key, a.value).$1, pb = _platform(b.key, b.value).$1;
          return order.indexOf(pa).compareTo(order.indexOf(pb));
        });
        return Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AsfarPalette.border, borderRadius: BorderRadius.circular(2)))),
                const SizedBox(height: 16),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_LibraryCatalogScreenState.displayName(l),
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                      const SizedBox(height: 5),
                      Text('مكتبة المؤلف · ${l.visibleBooks.length} ملف · ${l.otherCount} مجلد',
                          style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: photo == null
                          ? libLetterTile(l.name, side: 56)
                          : Image.asset('assets/authors/$photo', fit: BoxFit.cover, errorBuilder: (_, __, ___) => libLetterTile(l.name, side: 56)),
                    ),
                  ),
                ]),
                if (l.bio.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  // النبذة كاملة وبفقراتها، لا سطرًا مقطوعًا ولا حدًّا للأحرف.
                  for (final para in l.bio.split(RegExp(r'\n+')).map((x) => x.trim()).where((x) => x.isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(para, textAlign: TextAlign.justify, style: TextStyle(fontSize: 12.5, height: 1.9, color: AsfarPalette.text)),
                    ),
                ],
                if (l.links.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text('تابعه على', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: [
                      for (final k in links)
                        _linkCircle(ctx, k, (counts[_platform(k.key, k.value).$1] ?? 0) > 1),
                    ],
                  ),
                ],
              ]),
            ),
          ),
        );
      },
    );

Widget _linkCircle(BuildContext context, MapEntry<String, String> k, bool showHandle) {
  final p = _platform(k.key, k.value);
  return InkWell(
    onTap: () => launchUrl(Uri.parse(k.value), mode: LaunchMode.externalApplication),
    borderRadius: BorderRadius.circular(30),
    child: SizedBox(
      width: 68,
      child: Column(children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: AsfarPalette.inset, border: Border.all(color: AsfarPalette.border)),
          child: _brand(p.$1, AsfarPalette.text, 20),
        ),
        const SizedBox(height: 6),
        Text(p.$2, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: AsfarPalette.text)),
        if (showHandle)
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(_handle(k.value),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 9, color: AsfarPalette.muted)),
          ),
      ]),
    ),
  );
}

/// صفحة مكتبة المؤلف: بطاقة المكتبة أعلاها، ثم شبكة كتبها بأغلفتها وأزرارها.
class LibraryEntryScreen extends StatefulWidget {
  final LibraryEntry entry;
  final String? photo;
  const LibraryEntryScreen({super.key, required this.entry, this.photo});
  @override
  State<LibraryEntryScreen> createState() => _LibraryEntryScreenState();
}

class _LibraryEntryScreenState extends State<LibraryEntryScreen> {
  Set<String> local = {};
  String busy = '';

  @override
  void initState() {
    super.initState();
    _loadLocal();
  }

  Future<void> _loadLocal() async {
    await LibraryLocal.load();
    if (!mounted) return;
    setState(() => local = {for (final f in LibraryLocal.files) LibraryLocal.base('${f['name']}')});
  }

  bool _isLocal(LibraryBook b) => local.contains(LibraryLocal.base(b.title));

  void _say(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _download(LibraryBook b, {bool open = false}) async {
    if (!b.openable) return;
    if (!b.hasLink && !b.hasParts) {
      _say('هذا الملف محفوظ على القرص ولا رابط عام له بعد، فالتنزيل من الجهاز أو من مكتبة المصدر.');
      return;
    }
    // كتاب على أجزاء: لا يبدأ أي تنزيل قبل تأكيد صريح بحجمه الكلي.
    if (b.hasParts && !await confirmPartsDownload(context, b)) return;
    if (!mounted) return;
    setState(() => busy = b.id);
    try {
      final name = b.hasParts
          ? await LibraryLocal.downloadParts(_LibraryCatalogScreenState.displayName(widget.entry),
              title: b.title, urls: b.downloadUrls, format: b.format)
          : await LibraryLocal.download(_LibraryCatalogScreenState.displayName(widget.entry),
              title: b.title, link: b.link, format: b.format);
      await _loadLocal();
      await _makeThumb(b);
      // مكتبة الجهاز تأخذ هوية مكتبة الكتالوج: الصورة والنبذة واللينكات.
      await LibraryLocal.saveLibraryMeta(
        _LibraryCatalogScreenState.displayName(widget.entry),
        photo: await authorBytesOf(widget.photo),
        bio: widget.entry.bio,
        links: widget.entry.links,
      );
      _say('نُزّل «$name» إلى مكتبة الجهاز، ويفتح من البطاقة بلا إنترنت.');
      if (open && mounted) await _openLocalByTitle(b.title);
    } catch (e) {
      _say(LibraryStore.linkFail(e));
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }

  /// الصورة المصغّرة للكتاب = أول صفحة في الملف نفسه، تُصنع بعد التنزيل وتُحفظ.
  Future<void> _makeThumb(LibraryBook b) async {
    final f = LibraryLocal.find(b.title);
    if (f == null) return;
    final t = await _thumbOf(f);
    if (t == null) return;
    if (mounted) setState(() {});
  }

  Future<void> _openLocalByTitle(String title) async {
    final f = LibraryLocal.find(title);
    if (f == null) return;
    await _openLocal(f);
  }

  Future<void> _openLocal(Map<String, dynamic> f) async {
    final file = await LibraryStore.getBlob('book', '${f['id']}');
    if (file == null) return _say('الملف غير موجود على الجهاز.');
    final ext = LibraryStore.ext('${f['name']}');
    final name = '${f['name']}';
    // ما يقرأه التطبيق (pdf/epub/docx/cbz) يُفتح داخله، والباقي يُرسل لتطبيق آخر.
    if (ext != 'pdf' && opensInApp(name)) {
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: BookViewerPage(path: file.path, title: name),
        ),
      ));
      return;
    }
    if (ext != 'pdf') {
      await launchUrl(Uri.file(file.path), mode: LaunchMode.externalApplication);
      return;
    }
    final fid = '${f['id']}', fname = '${f['name']}';
    await LibraryLast.save(fid, fname, 1);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AsfarPalette.bg,
          appBar: AppBar(backgroundColor: AsfarPalette.bg, elevation: 0, iconTheme: IconThemeData(color: AsfarPalette.text),
              title: Text(fname, style: TextStyle(fontSize: 14, color: AsfarPalette.text))),
          body: PdfMarkViewer(
            path: file.path,
            bookId: fid,
            title: fname,
            initialPage: 1,
            onPage: (n) => LibraryLast.save(fid, fname, n),
          ),
        ),
      ),
    ));
  }

  Future<void> _rename(LibraryBook b) async {
    final f = LibraryLocal.find(b.title);
    if (f == null) return _notLocal('تعديل');
    final c = TextEditingController(text: '${f['name']}');
    final n = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('اسم الملف', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        content: TextField(controller: c, autofocus: true, style: TextStyle(fontSize: 13.5, color: AsfarPalette.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (n == null || n.isEmpty) return;
    await LibraryLocal.rename(b.title, n);
    await _loadLocal();
    _say('حُفظ الاسم الجديد.');
  }

  Future<void> _move(LibraryBook b) async {
    if (LibraryLocal.find(b.title) == null) return _notLocal('نقل');
    final opts = <(String, String)>[('المكتبة (بلا مجلد)', ''), for (final f in LibraryLocal.folders) ('${f['name']}', '${f['id']}')];
    final a = await showLightMenu<String>(context, opts);
    if (a == null) return;
    await LibraryLocal.moveTo(b.title, a);
    await _loadLocal();
    _say('نُقل الملف.');
  }

  Future<void> _delete(LibraryBook b) async {
    if (LibraryLocal.find(b.title) == null) return _notLocal('حذف');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حذف الملف من الجهاز', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        content: Text('سيُحذف «${b.title}» من مكتبة الجهاز. الكتاب يبقى في الكتالوج ويمكن تنزيله ثانية.',
            style: TextStyle(fontSize: 12.5, height: 1.8, color: AsfarPalette.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف', style: TextStyle(color: Color(0xFFEF4444)))),
        ],
      ),
    );
    if (ok != true) return;
    await LibraryLocal.remove(b.title);
    await _loadLocal();
    _say('حُذف الملف من الجهاز.');
  }

  void _notLocal(String what) =>
      _say('هذا الملف من الكتالوج وليس على الجهاز، فلا يمكن $whatه الآن. نزّله أولًا بزر التنزيل.');

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final books = e.visibleBooks;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          iconTheme: IconThemeData(color: AsfarPalette.text),
          title: Text(_LibraryCatalogScreenState.displayName(e), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          LibraryCard(
            name: _LibraryCatalogScreenState.displayName(e),
            meta: '${books.length} ملف${e.otherCount > 0 ? ' · ${e.otherCount} ملف آخر' : ''}',
            cover: widget.photo == null
                ? null
                : Image.asset('assets/authors/${widget.photo}', fit: BoxFit.cover, errorBuilder: (_, __, ___) => libLetterTile(e.name)),
            letter: widget.photo == null ? e.name : null,
            trailing: [_icon(Icons.more_horiz, 'خيارات', () => showAuthorSheet(context, e, widget.photo))],
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: .8),
            itemCount: books.length,
            itemBuilder: (_, i) => _book(context, books[i]),
          ),
        ]),
      ),
    );
  }


  /// بطاقة الكتاب: بنفس بطاقة كتاب الجهاز (نصف قطر ١٦، الغلاف يملأ الأعلى،
  /// العنوان مرة واحدة، سطر الصيغة والحجم، ثم «فتح» وأزرار الشاشة).
  Widget _book(BuildContext context, LibraryBook b) {
    final isLocal = _isLocal(b);
    // بطاقة بلا نسخة مقروءة: تبقى في مكانها باهتة بوسم «غير متوفر حالياً»،
    // ولا تُفتح ولا تُنزَّل. لا تُحذف ولا تُخفى من الكتالوج.
    if (b.unavailable) {
      return Opacity(
        opacity: .55,
        child: BookCard(
          title: b.title,
          meta: [if (b.format.isNotEmpty) b.format.toUpperCase(), 'غير متوفر حالياً'].join(' · '),
          cover: _BookCover(book: b),
          onOpen: null,
          metaAction: Icon(Icons.block, size: 16, color: AsfarPalette.muted),
        ),
      );
    }
    // البطاقة بلا أزرار: الضغطة تفتح الكتاب في القارئ، وأيقونة التنزيل في سطر
    // الصيغة والحجم نفسه (أو علامة صح إذا كان منزَّلًا).
    return BookCard(
      title: b.title,
      meta: [
        if (b.format.isNotEmpty) b.format.toUpperCase(),
        if (sizeLabel(b).isNotEmpty) sizeLabel(b),
        if (!b.openable) 'مغلق',
      ].join(' · '),
      cover: _BookCover(book: b),
      onOpen: b.openable ? () => _open(context, b) : null,
      // الضغط المطوّل: قائمة البطاقة نفسها لإدارة الملف (تعديل الاسم، نقل، حذف)
      // — للملفات الموجودة على الجهاز فقط. لا أزرار ظاهرة تُضاف إلى البطاقة.
      onLongPress: isLocal ? () => _bookMenu(context, b) : null,
      metaAction: busy == b.id
          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
          : GestureDetector(
              onTap: isLocal ? null : () => _download(b),
              child: Icon(
                isLocal ? Icons.check_circle : Icons.download_for_offline_outlined,
                size: 18,
                color: isLocal ? AsfarPalette.accent : AsfarPalette.muted,
              ),
            ),
    );
  }

  /// قائمة إدارة الملف من البطاقة نفسها: تعديل الاسم، نقل إلى مجلد، حذف من الجهاز.
  /// تستخدم نافذة التطبيق الخفيفة نفسها، فلا شريط أيقونات جديد ولا قائمة نظام.
  Future<void> _bookMenu(BuildContext context, LibraryBook b) async {
    if (LibraryLocal.find(b.title) == null) {
      _notLocal('إدارة الملف');
      return;
    }
    final a = await showLightMenu<String>(context, const [
      ('تعديل الاسم', 'rename'),
      ('نقل إلى مجلد', 'move'),
      ('حذف من الجهاز', 'delete'),
    ], width: 190);
    if (!mounted || a == null) return;
    if (a == 'rename') {
      await _rename(b);
    } else if (a == 'move') {
      await _move(b);
    } else if (a == 'delete') {
      await _delete(b);
    }
  }

  /// فتح الكتاب: من الملف على الجهاز إن وُجد (بلا إنترنت)، وإلا يُفتح **أونلاين**
  /// من رابطه مباشرة بلا تنزيل. التنزيل إجراء منفصل اختياري (أيقونة التنزيل).
  Future<void> _open(BuildContext context, LibraryBook b) async {
    if (!b.openable) return;
    final local = LibraryLocal.find(b.title);
    if (local != null) {
      await _openLocal(local);
      return;
    }
    if (b.hasLink) {
      await _openOnline(b);
      return;
    }
    if (b.hasParts) {
      // ملف مقسّم أجزاء: لا رابط واحد يمكن القراءة منه بالتدريج، فيُنزَّل ويُلصق.
      await _download(b, open: true);
      return;
    }
    _say('الملف محفوظ على القرص ولا رابط عام له بعد، فالتنزيل من الجهاز أو من مكتبة المصدر.');
  }

  /// تجهيز الرابط النهائي مع شريط انتظار، وإعادة المحاولة عند الفشل.
  /// لا تنزيل تلقائي في أي حالة: إما رابط جاهز للبث، أو رسالة وزر إعادة المحاولة.
  Future<String?> _resolveWithUi(String url) async {
    while (true) {
      if (!mounted) return null;
      showDialog<void>(
        context: context,
        useRootNavigator: true,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: AsfarPalette.card,
            content: Row(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2)),
              const SizedBox(width: 14),
              Text('يُجهَّز رابط الكتاب…', style: TextStyle(fontSize: 13, color: AsfarPalette.text)),
            ]),
          ),
        ),
      );
      String? out;
      Object? err;
      try {
        out = await streamableUrl(url);
      } catch (e) {
        err = e;
      }
      if (!mounted) return null;
      Navigator.of(context, rootNavigator: true).pop();
      if (out != null) return out;
      if (err != null) quietCatch(err);
      final again = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (ctx) => AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('تعذّر تجهيز رابط الكتاب', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          content: Text('تحقق من الاتصال بالإنترنت ثم أعد المحاولة.',
              style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.text)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إعادة المحاولة')),
          ],
        ),
      );
      if (again != true) return null;
    }
  }

  /// فتح كتاب كتالوج من رابطه بلا تنزيل كامل:
  /// - PDF: يُفتح من الرابط بـ range وتحميل تدريجي، فالصفحات تُجلب عند الحاجة.
  /// - epub/cbz/docx: أرشيفات مضغوطة لا تُقرأ بالتدريج، فتُجلب لملف مؤقت مرة واحدة
  ///   (وهو تنزيل مؤقت لا يُحسب كتابًا منزَّلًا ولا يظهر في مكتبة الجهاز).
  /// - غير ذلك: يُفتح في تطبيق آخر من رابطه.
  Future<void> _openOnline(LibraryBook b) async {
    final url = b.link.trim();
    final name = b.title;
    final ext = LibraryStore.ext(b.filename.trim().isNotEmpty ? b.filename : name);
    final isPdf = ext == 'pdf' || b.format.trim().toLowerCase() == 'pdf';
    if (isPdf) {
      // الرابط النهائي قبل تمريره للقارئ: تتبّع تحويل أرشيف الإنترنت مع بقاء Range.
      final ready = await _resolveWithUi(url);
      if (ready == null || !mounted) return;
      await LibraryLast.save(b.id, name, 1);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: AsfarPalette.bg,
            appBar: AppBar(
              backgroundColor: AsfarPalette.bg,
              elevation: 0,
              iconTheme: IconThemeData(color: AsfarPalette.text),
              title: Text(name, style: TextStyle(fontSize: 14, color: AsfarPalette.text)),
            ),
            body: PdfMarkViewer(
              path: '',
              url: ready,
              bookId: b.id,
              title: name,
              initialPage: 1,
              onPage: (n) => LibraryLast.save(b.id, name, n),
            ),
          ),
        ),
      ));
      return;
    }
    if (!opensInApp(name)) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      return;
    }
    setState(() => busy = b.id);
    try {
      final dir = Directory('${(await getTemporaryDirectory()).path}/online_books')..createSync(recursive: true);
      final key = b.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
      final f = File('${dir.path}/$key.$ext');
      if (!await f.exists() || await f.length() == 0) {
        final r = await http.get(Uri.parse(url)).timeout(const Duration(minutes: 3));
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw Exception('${r.statusCode}');
        await f.writeAsBytes(r.bodyBytes, flush: true);
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => Directionality(
          textDirection: TextDirection.rtl,
          child: BookViewerPage(path: f.path, title: name),
        ),
      ));
    } catch (e) {
      quietCatch(e);
      _say('تعذّر فتح الكتاب الآن. تحقق من الاتصال بالإنترنت ثم أعد المحاولة.');
    } finally {
      if (mounted) setState(() => busy = '');
    }
  }
}

/// أول صفحة من ملف منزَّل: تُرسم مرة وتُحفظ، فتصير غلاف البطاقة نفسها.
Future<File?> _thumbOf(Map<String, dynamic> f) async {
  final ext = LibraryStore.ext('${f['name']}');
  if (ext != 'pdf' && ext != 'epub') return null;
  final src = await LibraryStore.getBlob('book', '${f['id']}');
  if (src == null) return null;
  Uint8List? t;
  if (ext == 'pdf') {
    t = await pdfThumb(src, width: 600);
  } else {
    // أول صورة في أول فصل من الكتاب: هي غلافه في الغالب.
    try {
      final chapters = await parseEpub(await src.readAsBytes(), '${f['name']}');
      for (final c in chapters) {
        for (final b in c.blocks) {
          if (b.image != null && b.image!.isNotEmpty) {
            t = b.image;
            break;
          }
        }
        if (t != null) break;
      }
    } catch (e) {
      quietCatch(e);
    }
  }
  if (t == null) return null;
  await LibraryLocal.saveThumb('${f['id']}', t);
  final dir = await getTemporaryDirectory();
  final out = File('${dir.path}/bthumb_${f['id']}.png');
  await out.writeAsBytes(t, flush: true);
  return out;
}

class _BookCover extends StatefulWidget {
  const _BookCover({required this.book});
  final LibraryBook book;
  @override
  State<_BookCover> createState() => _BookCoverState();
}

class _BookCoverState extends State<_BookCover> {
  File? file;
  bool done = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  /// الغلاف هو **أول صفحة من الملف نفسه**، سواء كانت غلافًا أو لا.
  /// لا صورة غلاف مخزَّنة ولا بديل يشبه الغلاف: قبل التنزيل لا صفحة أولى،
  /// فتُعرض بطاقة محايدة بلون السطح ونوع الملف وحده.
  Future<void> _resolve() async {
    final f = LibraryLocal.find(widget.book.title);
    if (f != null) {
      final t = await LibraryStore.getBlob('bthumb', '${f['id']}');
      if (t != null && mounted) {
        setState(() {
          file = t;
          done = true;
        });
        return;
      }
      // منزَّل بلا مصغّرة محفوظة: تُرسم أول صفحة الآن وتُحفظ.
      try {
        final th = await _thumbOf(f);
        if (th != null && mounted) {
          setState(() {
            file = th;
            done = true;
          });
          return;
        }
      } catch (e) {
        quietCatch(e);
      }
    }
    // قبل التنزيل: أول صفحة من الملف نفسه مولَّدة على الخادم، تُخزَّن وتُعرض.
    final url = widget.book.thumb.trim();
    if (url.startsWith('http')) {
      try {
        final got = await CoverCache.get(url).timeout(const Duration(seconds: 6));
        if (got != null && mounted) {
          setState(() {
            file = got;
            done = true;
          });
          return;
        }
      } catch (e) {
        quietCatch(e);
      }
    }
    if (mounted) setState(() => done = true);
  }

  @override
  Widget build(BuildContext context) {
    final f = file;
    if (f != null) {
      // تملأ البطاقة كلها: الغلاف هو البطاقة.
      return Image.file(f, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _plain());
    }
    if (!done) {
      return Container(
        color: AsfarPalette.inset,
        alignment: Alignment.center,
        child: const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    return _plain();
  }

  /// قبل التنزيل: سطح محايد ونوع الملف فقط — لا صورة تشبه الغلاف.
  Widget _plain() => Container(
        color: AsfarPalette.inset,
        alignment: Alignment.center,
        child: Text(widget.book.format.toUpperCase(),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
      );
}
