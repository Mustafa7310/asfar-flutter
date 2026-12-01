import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  /// The page's verse popover shows exactly these four color buttons plus «إزالة».
  static const colorOrder = ['yellow', 'green', 'blue', 'red'];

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

  /// The page's verse-actions popover (verse-action-popover): a header with the verse
  /// number, the reference «Book ch : v · Version» and a ✕; a «تمييز:» row with four
  /// color buttons + «إزالة»; the note editor with حفظ الملاحظة / حذف الملاحظة; and the
  /// p92 icon row. [onCommentary] wires «فتح تفسير الموضع الحالي» (Bible only).
  static Future<void> showActions(BuildContext context, String key, String refLabel, {String? bookName, int? chapter, int? verse, String? versionName, VoidCallback? onChanged, VoidCallback? onCommentary, VoidCallback? onInterlinear}) async {
    final hi = await highlights();
    final notesMap = await notes();
    final note = TextEditingController(text: notesMap[key] ?? '');
    if (!context.mounted) return;
    final verseNo = verse != null ? '$verse' : key.split('|').last;
    await showModalBottomSheet(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) {
        var highlight = hi[key];
        void copied() {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم النسخ'), duration: Duration(milliseconds: 1200)));
        }

        Widget iconBtn(String label, IconData icon, VoidCallback f) => GestureDetector(
              onTap: f,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 15, color: AsfarPalette.text),
                  const SizedBox(width: 5),
                  Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                ]),
              ),
            );
        return StatefulBuilder(builder: (c, setS) {
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
            child: SafeArea(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('العدد ${arabicNum(verseNo)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                          Text(refLabel + (versionName != null ? ' · $versionName' : ''), style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                        ]),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.pop(c),
                        child: Container(
                          width: 32, height: 32, alignment: Alignment.center,
                          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                          child: Text('✕', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Row(children: [
                      Text('تمييز:', style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
                      const SizedBox(width: 8),
                      for (final name in colorOrder)
                        GestureDetector(
                          onTap: () async {
                            await setHighlight(key, highlight == name ? 'none' : name);
                            setS(() => highlight = highlight == name ? null : name);
                            onChanged?.call();
                          },
                          child: Container(
                            width: 32, height: 32, margin: const EdgeInsetsDirectional.only(end: 7),
                            decoration: BoxDecoration(
                              color: colors[name],
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: highlight == name ? AsfarPalette.accent : AsfarPalette.border, width: highlight == name ? 2.5 : 1),
                            ),
                          ),
                        ),
                      GestureDetector(
                        onTap: () async {
                          await setHighlight(key, 'none');
                          setS(() => highlight = null);
                          onChanged?.call();
                        },
                        child: Container(
                          height: 32, padding: const EdgeInsets.symmetric(horizontal: 9), alignment: Alignment.center,
                          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(9)),
                          child: Text('إزالة', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    TextField(
                      controller: note,
                      maxLines: 5,
                      style: TextStyle(color: AsfarPalette.text, fontSize: 14, height: 1.7),
                      decoration: const InputDecoration(hintText: 'اكتب ملاحظتك على هذا الموضع...'),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () async {
                            await setNote(key, note.text);
                            onChanged?.call();
                            if (c.mounted) Navigator.pop(c);
                          },
                          child: Container(
                            height: 40, alignment: Alignment.center,
                            decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                            child: const Text('حفظ الملاحظة', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () async {
                          await setNote(key, null);
                          onChanged?.call();
                          if (c.mounted) Navigator.pop(c);
                        },
                        child: Container(
                          height: 40, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                          child: Text('حذف الملاحظة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if (onCommentary != null) iconBtn('فتح تفسير الموضع الحالي', Icons.menu_book_outlined, () { Navigator.pop(c); onCommentary(); }),
                      iconBtn('نسخ', Icons.copy_outlined, () {
                        Clipboard.setData(ClipboardData(text: '$refLabel\n${note.text}'.trim()));
                        copied();
                      }),
                      if (onInterlinear != null) iconBtn('اللغة الأصلية', Icons.translate, () { Navigator.pop(c); onInterlinear(); }),
                      iconBtn('إغلاق', Icons.close, () => Navigator.pop(c)),
                    ]),
                  ]),
                ),
              ),
            ),
          );
        });
      },
    );
  }

  static String arabicNum(String n) {
    const ar = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return n.split('').map((c) => int.tryParse(c) != null ? ar[int.parse(c)] : c).join();
  }
}
