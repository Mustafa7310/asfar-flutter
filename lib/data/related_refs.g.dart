import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// One cross-reference target "b.ch.v1[-v2]" (book 1..66), from the site's p91 dataset.
class RelatedRef {
  final int b, ch, v1, v2;
  const RelatedRef(this.b, this.ch, this.v1, this.v2);
}

/// The site's «مراجع مرتبطة» dataset: 26,747 verses mapped to their related
/// references, shipped in assets/bible/related_refs.json.gz (same bytes as the site).
class RelatedRefsData {
  static Map<String, List<RelatedRef>>? _m;

  static Future<Map<String, List<RelatedRef>>> _load() async {
    if (_m != null) return _m!;
    final data = await rootBundle.load('assets/bible/related_refs.json.gz');
    final m = await compute(_decodeRelatedRefs, data.buffer.asUint8List());
    _m = m;
    return m;
  }

  /// Related references for a verse (book 1..66).
  static Future<List<RelatedRef>> forVerse(int book, int chapter, int verse) async {
    final m = await _load();
    return m['$book.$chapter.$verse'] ?? const [];
  }
}

Map<String, List<RelatedRef>> _decodeRelatedRefs(Uint8List b) {
  final j = jsonDecode(utf8.decode(gzip.decode(b))) as Map<String, dynamic>;
  return {
    for (final e in j.entries) e.key: [for (final s in (e.value as List)) _parseRelatedRef(s.toString())],
  };
}

RelatedRef _parseRelatedRef(String s) {
  final dash = s.split('-');
  final p = dash[0].split('.').map(int.parse).toList();
  return RelatedRef(p[0], p[1], p[2], dash.length > 1 ? int.parse(dash[1]) : p[2]);
}
