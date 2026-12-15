import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../data/library_catalog.dart';

/// تبويب «كتبي» بالنظام الجديد: مكتبات المؤلفين والأقسام من الكتالوج،
/// ولكل مكتبة صفحتها: نبذة المؤلف ولينكاته وشبكة كتبه بأغلفتها إن وُجدت.
class LibraryCatalogScreen extends StatefulWidget {
  const LibraryCatalogScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  State<LibraryCatalogScreen> createState() => _LibraryCatalogScreenState();
}

class _LibraryCatalogScreenState extends State<LibraryCatalogScreen> {
  LibraryCatalog? cat;
  Map<String, String> photos = {};
  String q = '';
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final c = await LibraryCatalog.load();
      final p = await LibraryCatalog.authorImages();
      if (!mounted) return;
      setState(() {
        cat = c;
        photos = p;
        err = c == null || c.libraries.isEmpty ? 'تعذر تحميل الكتالوج، ولا نسخة محفوظة على الجهاز بعد.' : null;
      });
    } catch (e) {
      if (mounted) setState(() => err = 'تعذر تحميل الكتالوج.');
    }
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

  Widget _list(LibraryCatalog c) {
    final authors = [for (final l in c.authors) if (q.isEmpty || l.name.contains(q)) l];
    final sections = [for (final l in c.sections) if (q.isEmpty || l.name.contains(q)) l];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      TextField(
        style: TextStyle(fontSize: 13.5, color: AsfarPalette.text),
        decoration: InputDecoration(
          hintText: 'ابحث في المكتبات…',
          hintStyle: TextStyle(fontSize: 13, color: AsfarPalette.muted),
          isDense: true, filled: true, fillColor: AsfarPalette.inset,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
        ),
        onChanged: (t) => setState(() => q = t.trim()),
      ),
      const SizedBox(height: 10),
      Text('${c.authors.length} مكتبة مؤلف و${c.sections.length} قسمًا. الكتالوج يُحدَّث من الشبكة ويُخزَّن على الجهاز.',
          style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted)),
      if (sections.isNotEmpty) ...[
        _head('الأقسام'),
        for (final l in sections) _row(l),
      ],
      if (authors.isNotEmpty) ...[
        _head('المؤلفون'),
        for (final l in authors) _row(l),
      ],
    ]);
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
      );

  Widget _row(LibraryEntry l) {
    final file = photos[l.name];
    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LibraryEntryScreen(entry: l, photo: file))),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
        child: Row(children: [
          _avatar(l, file),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 2),
              Text('${l.visibleBooks.length} ملفًا${l.otherCount > 0 ? ' · ${l.otherCount} أخرى' : ''}',
                  style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
            ]),
          ),
          Icon(Icons.chevron_left, size: 18, color: AsfarPalette.muted),
        ]),
      ),
    );
  }

  Widget _avatar(LibraryEntry l, String? file) {
    if (file != null) {
      return ClipOval(
        child: Image.asset('assets/authors/$file', width: 42, height: 42, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _initials(l.name)),
      );
    }
    return _initials(l.name);
  }

  Widget _initials(String name) => Container(
        width: 42, height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: AsfarPalette.inset, shape: BoxShape.circle),
        child: Text(name.trim().isEmpty ? '؟' : name.trim().characters.first,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.muted)),
      );
}

/// حجم الكتاب كما يُعرض على البطاقة؛ فراغ إذا لم يكن في الكتالوج حجم، فلا يُكتب رقم مخترع.
String sizeLabel(LibraryBook b) {
  if (b.sizeMb <= 0) return '';
  if (b.sizeMb >= 1024) return '${(b.sizeMb / 1024).toStringAsFixed(2)} جيجا';
  if (b.sizeMb >= 100) return '${b.sizeMb.round()} ميجا';
  return '${b.sizeMb.toStringAsFixed(1)} ميجا';
}

class LibraryEntryScreen extends StatelessWidget {
  final LibraryEntry entry;
  final String? photo;
  const LibraryEntryScreen({super.key, required this.entry, this.photo});

  @override
  Widget build(BuildContext context) {
    final books = entry.visibleBooks;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          iconTheme: IconThemeData(color: AsfarPalette.text),
          title: Text(entry.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        ),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (photo != null)
              ClipOval(child: Image.asset('assets/authors/$photo', width: 56, height: 56, fit: BoxFit.cover))
            else
              Container(
                width: 56, height: 56,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.inset, shape: BoxShape.circle),
                child: Text(entry.name.characters.first, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AsfarPalette.muted)),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${books.length} ملفًا${entry.otherCount > 0 ? ' · ${entry.otherCount} ملفًا آخر' : ''}',
                    style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                if (entry.bio.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(entry.bio, style: TextStyle(fontSize: 12.5, height: 1.85, color: AsfarPalette.text)),
                ],
              ]),
            ),
          ]),
          if (entry.links.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final l in entry.links)
                ActionChip(
                  label: Text(l.key, style: TextStyle(fontSize: 11.5, color: AsfarPalette.text)),
                  backgroundColor: AsfarPalette.inset,
                  onPressed: () => launchUrl(Uri.parse(l.value), mode: LaunchMode.externalApplication),
                ),
            ]),
          ],
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: .62),
            itemCount: books.length,
            itemBuilder: (_, i) => _book(context, books[i]),
          ),
        ]),
      ),
    );
  }

  Widget _titleFace(LibraryBook b) => Center(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(b.title,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, height: 1.6, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
      );

  Widget _book(BuildContext context, LibraryBook b) => GestureDetector(
        onTap: () async {
          if (!b.openable) return;
          if (b.hasLink) {
            await launchUrl(Uri.parse(b.link), mode: LaunchMode.externalApplication);
            return;
          }
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('الملف محفوظ على القرص ولا رابط عام له بعد، فالتنزيل من الجهاز أو من مكتبة المصدر.')));
        },
        child: Container(
          decoration: BoxDecoration(
              color: AsfarPalette.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: AsfarPalette.inset,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                ),
                child: Stack(children: [
                  if (coverAsset(b) != null)
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
                        child: Image.asset(coverAsset(b)!, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => _titleFace(b)),
                      ),
                    )
                  else
                    _titleFace(b),
                  // الحجم على البطاقة نفسها، قبل الفتح أو التنزيل.
                  if (sizeLabel(b).isNotEmpty)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                            color: AsfarPalette.bg.withValues(alpha: .78), borderRadius: BorderRadius.circular(999)),
                        child: Text(sizeLabel(b),
                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                      ),
                    ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(b.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                Text(
                    [
                      if (b.format.isNotEmpty) b.format.toUpperCase(),
                      if (b.pages > 0) '${b.pages} صفحة',
                      if (!b.openable) 'مغلق',
                      if (b.openable && !b.hasLink) 'بلا رابط',
                    ].join(' · '),
                    style: TextStyle(fontSize: 10, color: AsfarPalette.muted)),
              ]),
            ),
          ]),
        ),
      );
}
