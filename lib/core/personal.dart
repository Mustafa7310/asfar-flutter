import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Web 0.11.0 personal-data keys and the live counts shown in the side menu.
/// Values are stored in the web's exact formats so account sync can carry them.
class Personal {
  Personal._();

  static const notesKey = 'asfar_verse_notes_v1';
  static const noteDatesKey = 'asfar_verse_note_dates_v1';
  static const noteTopicsKey = 'asfar_verse_note_topics_v1';
  static const noteKindsKey = 'asfar_verse_note_kinds_v1';
  static const highlightsKey = 'asfar_verse_highlights_v1';
  static const savedKey = 'asfar_saved_v1';
  static const accountKey = 'asfar_cloud_account_v1';

  /// Bumped whenever notes, saved items or the account change, locally or through sync.
  static final changed = ValueNotifier<int>(0);
  static void bump() => changed.value++;

  static Future<Map<String, dynamic>> _map(String key) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return {};
    try {
      final j = jsonDecode(raw);
      return j is Map ? Map<String, dynamic>.from(j) : {};
    } catch (_) {
      return {};
    }
  }

  static Future<int> notesCount() async => (await _map(notesKey)).length;

  static Future<int> savedCount() async {
    final items = (await _map(savedKey))['items'];
    return items is List ? items.length : 0;
  }

  static Future<String> accountName() async {
    final raw = (await SharedPreferences.getInstance()).getString(accountKey);
    if (raw == null) return 'ضيف';
    try {
      final n = (jsonDecode(raw) as Map)['name'];
      return (n is String && n.isNotEmpty) ? n : 'ضيف';
    } catch (_) {
      return 'ضيف';
    }
  }

  /// Eastern Arabic digits, like the page's toArNum.
  static String arNum(int n) {
    const d = '٠١٢٣٤٥٦٧٨٩';
    return n.toString().split('').map((c) => int.tryParse(c) != null ? d[(int.tryParse(c) ?? 0)] : c).join();
  }
}
