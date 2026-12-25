import 'dart:io';

import 'package:flutter/material.dart';

import '../data/quotes_catalog.dart';
import 'theme.dart';

/// صورة اقتباس من الكتالوج: تُقرأ من المخزّن على الجهاز إن وُجدت، وإلا تُنزَّل مرة
/// واحدة وتُحفظ. لا مربّع أسود: مؤشّر تحميل، ثم أيقونة كسر عند الفشل.
///
/// مكوّن واحد يرسم كل مصغّرات الاقتباسات: شبكة «اقتباساتي» ومنتقي الإدراج، فلا
/// تختلف المصغّرات بين الشاشتين.
class QThumb extends StatefulWidget {
  final String url, id;
  final int cacheWidth;
  final BoxFit fit;
  const QThumb({super.key, required this.url, required this.id, this.cacheWidth = 300, this.fit = BoxFit.cover});
  @override
  State<QThumb> createState() => _QThumbState();
}

class _QThumbState extends State<QThumb> {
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
