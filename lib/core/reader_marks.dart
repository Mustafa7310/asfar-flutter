/// نظام التمييز والملاحظات على مستوى الكلمة لصفحات القراءة النصية
/// (التقليد اليهودي والكنسي، تفاسير القرآن والكتاب، السنة):
/// نفس نظام صفحة المقارنة — زر تمييز ثم نقر الكلمات، دمج المتجاور بنفس اللون،
/// وبعد إيقاف الزر يفتح النقر على التمييز نافذة ملاحظة مرتبطة بموضع التمييز
/// (كما في صفحتي قراءة القرآن والكتاب المقدس).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';
import 'at_insert.dart';
import 'verse_marks.dart';

/// مخزن تمييزات قسم واحد: مفتاح الموضع (توفره الصفحة) إلى {فهرس الكلمة: اللون}.
class ReaderMarks {
  ReaderMarks(this.section);

  /// 'jewish' أو 'church' أو 'qtafsir' أو 'btafsir' أو 'sunna'.
  final String section;

  static const hlColors = {'yellow': Color(0xFFFACC15), 'red': Color(0xFFEF4444), 'green': Color(0xFF22C55E), 'blue': Color(0xFF3B82F6)};
  static const colorOrder = ['yellow', 'red', 'green', 'blue'];

  final Map<String, Map<int, String>> marks = {};

  String get _key => 'asfar_rmarks_${section}_v1';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecode(raw);
      if (j is Map) {
        marks
          ..clear()
          ..addAll({
            for (final e in j.entries)
              if (e.value is Map)
                '${e.key}': {
                  for (final w in (e.value as Map).entries)
                    if (int.tryParse('${w.key}') != null) int.parse('${w.key}'): '${w.value}',
                },
          });
      }
    } catch (_) {}
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(marks.map((a, b) => MapEntry(a, b.map((x, y) => MapEntry('$x', y))))));
  }

  Map<int, String> of(String passage) => marks[passage] ?? const {};

  Future<void> toggle(String passage, int wordIdx, String color) async {
    final m = marks.putIfAbsent(passage, () => {});
    if (m.containsKey(wordIdx)) {
      m.remove(wordIdx);
      if (m.isEmpty) marks.remove(passage);
    } else {
      m[wordIdx] = color;
    }
    await _save();
  }

  /// مفتاح الملاحظة المرتبطة بمدى تمييز: مفتاح الموضع الرباعي نفسه + |highlight|لون-أول-كلمة
  /// (يتبع صيغة الموقع jewishHighlightNoteKey حتى تظهر في صفحة الملاحظات بإحالة مقروءة).
  static String noteKey(String passage, String color, int firstIdx) => '$passage|highlight|$color-$firstIdx';

  /// فهرس أول كلمة في المدى الذي تضم الكلمة [idx] ولونها لونها.
  static int runStart(Map<int, String> m, int idx) {
    final c = m[idx];
    var k = idx;
    while (k > 0 && m[k - 1] == c) {
      k--;
    }
    return k;
  }

  /// أزِل ملاحظات مرتبطة بتمييزات لم تعد موجودة في هذا الموضع.
  Future<void> pruneNotes(String passage) async {
    final m = marks[passage] ?? const <int, String>{};
    final notes = await VerseMarks.notes();
    for (final k in notes.keys.where((k) => k.startsWith('$passage|highlight|')).toList()) {
      final tail = k.substring(k.lastIndexOf('|highlight|') + '|highlight|'.length).split('-');
      if (tail.length != 2) continue;
      final color = tail[0];
      final first = int.tryParse(tail[1]) ?? -1;
      if (m[first] != color || runStart(m, first) != first) await VerseMarks.setNote(k, null);
    }
  }
}

/// يبني مدى نص مع دمج الكلمات المتجاورة بنفس اللون في مربع واحد (نظام المقارنة).
List<InlineSpan> readerMarkSpans(List<String> words, Map<int, String> hl, TextStyle style) {
  final pieces = <(String, TextStyle)>[];
  var k = 0;
  while (k < words.length) {
    final c = hl[k];
    final col = ReaderMarks.hlColors[c];
    if (col != null) {
      var t = words[k];
      var j = k + 1;
      while (j < words.length && hl[j] == c) {
        t += ' ${words[j]}';
        j++;
      }
      pieces.add((t, style.copyWith(backgroundColor: col.withValues(alpha: .45))));
      k = j;
    } else {
      pieces.add((words[k], style));
      k++;
    }
  }
  return [
    for (var i = 0; i < pieces.length; i++) ...[
      if (i > 0) TextSpan(text: ' ', style: style),
      TextSpan(text: pieces[i].$1, style: pieces[i].$2),
    ],
  ];
}

/// نص قابل للنقر كلمةً كلمة في وضع التمييز؛ خارج الوضع يفتح النقر على تمييز نافذة الملاحظة.
Widget readerMarkText({
  required String text,
  required TextStyle style,
  required String passage,
  required ReaderMarks store,
  required bool highlightMode,
  required String activeColor,
  required Future<void> Function() onChanged,
  required Future<void> Function(String noteKey, String refLabel) onOpenNote,
  required String refLabel,
  bool rtl = true,
}) {
  final ws = text.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  final hl = store.of(passage);
  if (!highlightMode && hl.isEmpty) {
    return Text(text, style: style, textDirection: rtl ? TextDirection.rtl : TextDirection.ltr);
  }
  if (!highlightMode) {
    // وضع القراءة (بند ٩): الكلمات المتجاورة بنفس اللون تندمج في مربع واحد
    // مستدير الزوايا متصل، والنقر عليه يفتح ملاحظة المدى.
    final runs = <(int, int, String)>[]; // (start, endExclusive, color)
    var k = 0;
    while (k < ws.length) {
      final c = hl[k];
      if (c == null) { k++; continue; }
      var j = k + 1;
      while (j < ws.length && hl[j] == c) { j++; }
      runs.add((k, j, c));
      k = j;
    }
    final children = <Widget>[];
    var w = 0;
    for (final r in runs) {
      while (w < r.$1) { children.add(Text(ws[w], style: style)); w++; }
      final start = r.$1;
      final color = r.$3;
      children.add(GestureDetector(
        onTap: () => onOpenNote(ReaderMarks.noteKey(passage, color, ReaderMarks.runStart(hl, start)), refLabel),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
          decoration: BoxDecoration(
            color: ReaderMarks.hlColors[color]?.withValues(alpha: .45),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text([for (var i = r.$1; i < r.$2; i++) ws[i]].join(' '), style: style),
        ),
      ));
      w = r.$2;
    }
    while (w < ws.length) { children.add(Text(ws[w], style: style)); w++; }
    return Wrap(spacing: 4, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: children);
  }
  return Wrap(spacing: 4, runSpacing: 2, children: [
    for (var k = 0; k < ws.length; k++)
      GestureDetector(
        onTap: () async {
          await store.toggle(passage, k, activeColor);
          await onChanged();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
          decoration: BoxDecoration(
            color: ReaderMarks.hlColors[hl[k]]?.withValues(alpha: .45),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(ws[k], style: style),
        ),
      ),
  ]);
}

/// نافذة ملاحظة مرتبطة بموضع تمييز (تُحفظ ضمن الملاحظات العامة عبر VerseMarks).
Future<void> showReaderMarkNote(BuildContext context, {required String noteKey, required String refLabel, String verseText = ''}) async {
  final saved = (await VerseMarks.notes())[noteKey] ?? '';
  final ctl = TextEditingController(text: saved);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: AsfarPalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text('ملاحظة على التمييز', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(refLabel, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
        if (verseText.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(verseText, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
        ],
        const SizedBox(height: 10),
        AtInsertField(
          controller: ctl,
          maxLines: 5,
          minLines: 3,
          style: TextStyle(color: AsfarPalette.text, fontSize: 14, height: 1.6),
          decoration: const InputDecoration(hintText: 'اكتب ملاحظتك هنا — اكتب @ لإدراج شاهد…', isDense: true),
        ),
      ]),
      actions: [
        if (saved.isNotEmpty)
          TextButton(
            onPressed: () async {
              await VerseMarks.setNote(noteKey, null);
              if (d.mounted) Navigator.pop(d);
            },
            child: const Text('حذف الملاحظة', style: TextStyle(color: Color(0xFFB91C1C))),
          ),
        TextButton(onPressed: () => Navigator.pop(d), child: Text('إلغاء', style: TextStyle(color: AsfarPalette.muted))),
        TextButton(
          onPressed: () async {
            final t = ctl.text.trim();
            await VerseMarks.setNote(noteKey, t.isEmpty ? null : t);
            if (d.mounted) Navigator.pop(d);
          },
          child: Text('حفظ', style: TextStyle(color: AsfarPalette.accentText, fontWeight: FontWeight.w700)),
        ),
      ],
    ),
  );
  ctl.dispose();
}
