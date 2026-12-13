import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// معجم الكلمات: شكل الكلمة ومعناها، تُفتح من النص بنقرة.
/// ما ليس له معنى مسجَّل يُقال صريحًا، ولا يُخترع له معنى.
class Words {
  static Map<String, String> _map = {};
  static bool _loaded = false;

  static Future<void> ensure() async {
    if (_loaded) return;
    try {
      final doc = jsonDecode(await rootBundle.loadString('assets/words.json')) as Map<String, dynamic>;
      _map = {for (final e in (doc['words'] as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      _map = {};
    }
    _loaded = true;
  }

  static String? gloss(String word) => _map[word];

  static int get size => _map.length;
}
