import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'account_sync.dart';
import 'personal.dart';
import 'theme.dart';

/// Verse highlights and notes in the web's 0.11.0 formats so account sync carries them:
/// asfar_verse_highlights_v1 {noteKey: color}, asfar_verse_notes_v1 {noteKey: text},
/// asfar_verse_note_dates_v1 {noteKey: epochMillis}. noteKey is "version|book|chapter|verse".
class VerseMarks {
  VerseMarks._();

  /// The page's highlight colors (read-verse-span data-read-highlight values).
  static const colors = <String, Color>{
    'yellow': Color(0x61FFDC46),
    'green': Color(0x4D46BE78),
    'blue': Color(0x4D468CEB),
    'red': Color(0x47EB4B4B),
    'pink': Color(0x24EC4899),
  };
  static const colorOrder = ['yellow', 'green', 'blue', 'red', 'pink'];

  static Future<Map<String, String>> highlights() async {
    final raw = (await SharedPreferences.getInstance()).getString(Personal.highlightsKey);
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  static Future<Map<String, String>> notes() async {
    final raw = (await SharedPreferences.getInstance()).getString(Personal.notesKey);
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  static Future<void> setHighlight(String key, String? color) async {
    final p = await SharedPreferences.getInstance();
    final m = await highlights();
    if (color == null || color == 'none') {
      m.remove(key);
    } else {
      m[key] = color;
    }
    await p.setString(Personal.highlightsKey, jsonEncode(m));
    Personal.bump();
    AccountSync.poke();
  }

  /// Empty or null text deletes the note, like the page.
  static Future<void> setNote(String key, String? text) async {
    final p = await SharedPreferences.getInstance();
    final notesMap = await notes();
    final dates = <String, int>{};
    final rawD = p.getString(Personal.noteDatesKey);
    if (rawD != null) {
      try {
        dates.addAll({for (final e in (jsonDecode(rawD) as Map).entries) e.key as String: (e.value as num).toInt()});
      } catch (_) {}
    }
    if (text == null || text.trim().isEmpty) {
      notesMap.remove(key);
      dates.remove(key);
    } else {
      notesMap[key] = text.trim();
      dates[key] = DateTime.now().millisecondsSinceEpoch;
    }
    await p.setString(Personal.notesKey, jsonEncode(notesMap));
    await p.setString(Personal.noteDatesKey, jsonEncode(dates));
    Personal.bump();
    AccountSync.poke();
  }

  /// The page's verse-actions popover: five highlight colors (+إزالة) and the note editor.
  /// [onCommentary] adds the page's «تفسير» button (Bible only, never the Quran).
  static Future<void> showActions(BuildContext context, String key, String refLabel, {VoidCallback? onChanged, VoidCallback? onCommentary}) async {
    final hi = await highlights();
    final notesMap = await notes();
    final note = TextEditingController(text: notesMap[key] ?? '');
    if (!context.mounted) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(refLabel, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              const SizedBox(height: 14),
              Row(children: [
                for (final name in colorOrder)
                  GestureDetector(
                    onTap: () async {
                      await setHighlight(key, hi[key] == name ? 'none' : name);
                      onChanged?.call();
                      if (c.mounted) Navigator.pop(c);
                    },
                    child: Container(
                      width: 40, height: 40, margin: const EdgeInsetsDirectional.only(end: 10),
                      decoration: BoxDecoration(
                        color: colors[name],
                        shape: BoxShape.circle,
                        border: Border.all(color: hi[key] == name ? AsfarPalette.accent : AsfarPalette.border, width: hi[key] == name ? 2.5 : 1),
                      ),
                    ),
                  ),
                const Spacer(),
                if (hi[key] != null)
                  GestureDetector(
                    onTap: () async {
                      await setHighlight(key, 'none');
                      onChanged?.call();
                      if (c.mounted) Navigator.pop(c);
                    },
                    child: const Text('إزالة التظليل', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
                  ),
              ]),
              if (onCommentary != null) ...[
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: () {
                    Navigator.pop(c);
                    onCommentary();
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
                    child: const Center(child: Text('تفسير', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: note,
                maxLines: 4,
                style: const TextStyle(color: AsfarPalette.text, fontSize: 14),
                decoration: const InputDecoration(hintText: 'اكتب ملاحظة على هذا الموضع'),
              ),
              const SizedBox(height: 12),
              Row(children: [
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
                TextButton(
                  onPressed: () async {
                    await setNote(key, note.text);
                    onChanged?.call();
                    if (c.mounted) Navigator.pop(c);
                  },
                  child: const Text('حفظ', style: TextStyle(color: AsfarPalette.accent)),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
