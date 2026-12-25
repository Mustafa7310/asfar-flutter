/// نظام التمييز والملاحظات على مستوى الكلمة لصفحات القراءة النصية
/// (التقليد اليهودي والكنسي، تفاسير القرآن والكتاب، السنة):
/// نفس نظام صفحة المقارنة — زر تمييز ثم نقر الكلمات، دمج المتجاور بنفس اللون،
/// وبعد إيقاف الزر يفتح النقر على التمييز نافذة ملاحظة مرتبطة بموضع التمييز
/// (كما في صفحتي قراءة القرآن والكتاب المقدس).
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'verse_marks.dart';
import 'hl_text.dart';
import '../core/log.dart';

/// مخزن تمييزات قسم واحد: مفتاح الموضع (توفره الصفحة) إلى {فهرس الكلمة: اللون}.
class ReaderMarks {
  ReaderMarks(this.section);

  /// 'jewish' أو 'church' أو 'qtafsir' أو 'btafsir' أو 'sunna'.
  final String section;

  /// اللوحة المشتركة (VerseMarks.palette) لا نسخة ثانية هنا.
  static const hlColors = VerseMarks.palette;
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
                    if (int.tryParse('${w.key}') != null) (int.tryParse('${w.key}') ?? 0): '${w.value}',
                },
          });
      }
    } catch (e) { quietCatch(e); }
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

  /// فهارس كلمات المدى الذي يبدأ عند [first] (متجاورة بنفس اللون).
  List<int> runIndexes(String passage, int first) {
    final m = marks[passage] ?? const <int, String>{};
    final c = m[first];
    if (c == null) return const [];
    final out = <int>[];
    var k = first;
    while (m[k] == c) {
      out.add(k);
      k++;
    }
    return out;
  }

  /// يلوّن مدى التمييز كله بلون جديد، أو يزيله ([color] == null).
  /// تستخدمه نافذة الملاحظة الموحّدة، فتغيّر اللون من داخل النافذة كما في القرآن.
  Future<void> recolorRun(String passage, int first, String? color) async {
    final idx = runIndexes(passage, first);
    if (idx.isEmpty) return;
    final m = marks.putIfAbsent(passage, () => {});
    for (final k in idx) {
      if (color == null) {
        m.remove(k);
      } else {
        m[k] = color;
      }
    }
    if (m.isEmpty) marks.remove(passage);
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

/// نص قابل للنقر كلمةً كلمة في وضع التمييز؛ خارج الوضع يفتح النقر على تمييز نافذة
/// الملاحظة. يرسم بمرسام التمييز الموحّد (HlText) نفسه الذي يستعمله القرآن والكتاب
/// المقدس والمقارنة: مستطيلات مستديرة تحت النص، والنقر يُترجم من موضع الحرف.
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
  final spans = <InlineSpan>[];
  final runs = <({int start, int end, Color color})>[];
  final starts = <int>[];
  var pos = 0;
  for (var k = 0; k < ws.length; k++) {
    starts.add(pos);
    final col = VerseMarks.colors[hl[k]];
    if (col != null) runs.add((start: pos, end: pos + ws[k].length, color: col));
    spans.add(TextSpan(text: ws[k], style: style));
    pos += ws[k].length;
    spans.add(TextSpan(text: ' ', style: style));
    pos += 1;
  }
  int wordAt(int off) {
    var k = 0;
    for (var i = 0; i < starts.length; i++) {
      if (starts[i] <= off) {
        k = i;
      } else {
        break;
      }
    }
    return k;
  }
  return HlText(
    spans: spans,
    align: TextAlign.start,
    style: style,
    runs: runs,
    onTapAt: (off) {
      final k = wordAt(off);
      if (highlightMode) {
        store.toggle(passage, k, activeColor).then((_) => onChanged());
      } else {
        onOpenNote(ReaderMarks.noteKey(passage, hl[k] ?? activeColor, ReaderMarks.runStart(hl, k)), refLabel);
      }
    },
  );
}

/// نافذة ملاحظة مرتبطة بموضع تمييز: نفس نافذة ملاحظة القرآن والكتاب المقدس
/// (VerseMarks.showActions) بالحرف — نفس البطاقة ونفس الحقول ونفس الأزرار
/// ونفس أوضاع العرض والتعديل. الفرق الوحيد أن صف ألوان التمييز لا يظهر هنا:
/// ألوان هذه المقاطع تُحفظ في مخزن ReaderMarks لا في VerseMarks، فالصف هنا
/// سيكتب في مخزن لا تقرأه الشاشة (زر بلا أثر). يُفتح لو وُصل بالمخزن الصحيح.
Future<void> showReaderMarkNote(
  BuildContext context, {
  required String noteKey,
  required String refLabel,
  String verseText = '',
  String headerTitle = 'ملاحظة',
  /// قسم صاحب المقطع (sunna / qtafsir / btafsir / church / jewish): به يُقرأ
  /// مخزن التمييز الصحيح وتُكتب ألوانه من داخل النافذة.
  String? section,
}) async {
  // المفتاح بصيغة ReaderMarks.noteKey: passage|highlight|color-firstIdx
  String? passage;
  int? first;
  if (section != null) {
    final at = noteKey.lastIndexOf('|highlight|');
    if (at > 0) {
      passage = noteKey.substring(0, at);
      final tail = noteKey.substring(at + '|highlight|'.length).split('-');
      if (tail.length == 2) first = int.tryParse(tail[1]);
    }
  }
  ReaderMarks? store;
  String? current;
  if (passage != null && first != null) {
    store = ReaderMarks(section!);
    await store.load();
    current = store.of(passage)[first];
  }
  if (!context.mounted) return;
  await VerseMarks.showActions(
    context,
    noteKey,
    refLabel,
    headerTitle: headerTitle,
    showHighlight: true,
    highlightOverride: current,
    onSetColor: store == null ? null : (c) => store!.recolorRun(passage!, first!, c),
  );
}



