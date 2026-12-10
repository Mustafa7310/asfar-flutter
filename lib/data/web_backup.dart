import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads a backup made by the Asfar web app ({"format":"asfar-backup","version":1|2,"localStorage":{...}}).
/// Only the web's personal-data allowlist is applied, as strings, so the Android screens can read the same keys.
/// API keys and AI configuration are never imported. IndexedDB parts (translations, church, notebook, lexicons)
/// are not imported here.
const webPersonalKeys = [
  'asfar_downloads_manifest_v1', 'asfar_nb_bubble_v1', 'asfar_reader_theme_v1', 'asfar_tts_v1', 'asfar_palette_v1',
  'asfar_notes_meta_v45', 'asfar_notebook_sync_v1', 'asfar_cloud_profile_v1', 'asfar_profile_photo_v1',
  'asfar_ai_history_v1', 'asfar_ai_preferences', 'asfar_compare_font_size_v1', 'asfar_compare_export_theme_v1',
  'asfar_videos_v1', 'asfar_quotes_v1', 'asfar_library_v1', 'asfar_compare_selected_order_v1', 'asfar_compare_version_order_v1',
  'asfar_compare_word_highlights_v1', 'asfar_custom_note_topics_v1', 'asfar_last_reading_section_v1', 'asfar_lexical_notes_v1',
  'asfar_prefs_v1', 'asfar_quran_font_size_v1', 'asfar_read_font_size_v1', 'asfar_reading_positions_v1', 'asfar_saved_v1',
  'asfar_theme_mode', 'asfar_tradition_fonts_v1', 'asfar_ui_font_size_v1', 'asfar_verse_highlights_v1', 'asfar_verse_note_dates_v1',
  'asfar_verse_note_topics_v1', 'asfar_verse_notes_v1', 'asfar_church_legacy_annotations_v1', 'asfar_church_migrated_annotations_v1',
  'asfar_ai_tools_v1', 'asfar_ai_yt_channels_v1', 'asfar_parallels_user_v1', 'asfar_concepts_user_v1', 'asfar_verse_note_kinds_v1',
  'asfar_projects_v1', 'asfar_srs_v1', 'asfar_notebook_backup_v1', 'asfar_library_last_v1',
];

/// مفاتيح متغيّرة الاسم تُستورد ببادئتها (علامات الكتب لكل قسم).
const webPersonalPrefixes = ['asfar_rmarks_'];

bool webKeyAllowed(String k) => webPersonalKeys.contains(k) || webPersonalPrefixes.any(k.startsWith);

class WebBackupResult {
  final Map<String, String> keys;
  final int translations;
  final bool zip;
  const WebBackupResult(this.keys, this.translations, this.zip);
}

class WebBackup {
  /// Returns null when [raw] is not a web backup. A zip (starts with "PK") is reported with zip=true and no keys.
  static WebBackupResult? parse(String raw) {
    if (raw.startsWith('PK')) return const WebBackupResult({}, 0, true);
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['format'] != 'asfar-backup' || j['localStorage'] is! Map) return null;
      final ls = Map<String, dynamic>.from(j['localStorage'] as Map);
      final keys = <String, String>{};
      for (final e in ls.entries) {
        final k = '${e.key}';
        final v = e.value;
        if (v is String && webKeyAllowed(k)) keys[k] = v;
      }
      final tr = j['translations'];
      return WebBackupResult(keys, tr is List ? tr.length : 0, false);
    } catch (_) {
      return null;
    }
  }

  /// Writes the keys the backup carries, and only those. [replace] keeps its name
  /// for callers, but it no longer deletes allowlisted keys the file does not
  /// contain: a web backup from an older version does not know the newer keys
  /// (notebook, book marks), and wiping them lost real data.
  static Future<int> apply(Map<String, String> keys, {required bool replace}) async {
    final p = await SharedPreferences.getInstance();
    for (final e in keys.entries) {
      if (!webKeyAllowed(e.key)) continue;
      await p.setString(e.key, e.value);
    }
    return keys.length;
  }
}
