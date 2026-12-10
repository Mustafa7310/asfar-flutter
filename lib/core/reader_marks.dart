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
import '../core/log.dart';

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
  return hlWordWrap(
    words: ws,
    hl: hl,
    colorOf: (n) => ReaderMarks.hlColors[n],
    style: style,
    onTap: (k) async {
      await store.toggle(passage, k, activeColor);
      await onChanged();
    },
  );
}

/// نافذة ملاحظة مرتبطة بموضع تمييز: نفس نافذة ملاحظة الكتاب المقدس (VerseMarks.showActions)
/// بلا مربعات التمييز، وتُحفظ ضمن الملاحظات العامة.
Future<void> showReaderMarkNote(BuildContext context, {required String noteKey, required String refLabel, String verseText = ''}) =>
    VerseMarks.showActions(context, noteKey, refLabel, headerTitle: 'ملاحظة', showHighlight: false);


/// التمييز الموحد في كل التطبيق (شكل التقليد اليهودي): مربع شفاف مستدير الزوايا، والكلمات
/// المتجاورة بنفس اللون تتصل فورًا في مربع واحد حتى أثناء تفعيل زر التمييز، والنقر على كلمة
/// يبقى لها وحدها. [extraBg]/[extraStyle] لتلوين اختلافات المقارنة (لا تُدمج).
Widget hlWordWrap({
  required List<String> words,
  required Map<int, String> hl,
  required Color? Function(String name) colorOf,
  required TextStyle style,
  void Function(int k)? onTap,
  Color? Function(int k)? extraBg,
  TextStyle? Function(int k)? extraStyle,
}) {
  bool same(int a, int b) => a >= 0 && b < words.length && hl[a] != null && hl[a] == hl[b];
  // طبقتان متطابقتان في التخطيط: السفلى ترسم الخلفيات (معتمة ثم تُخفَّف مرة واحدة ٤٥٪ فلا يظهر تراكب ولا خط التقاء)،
  // والعليا للنص والنقر. الأطراف المتصلة تمتد قليلًا فتلتحم بلا نتوءات.
  return Builder(builder: (context) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final back = <Widget>[], front = <Widget>[];
  for (var k = 0; k < words.length; k++) {
    final c = hl[k];
    final col = c == null ? null : colorOf(c);
    final prev = col != null && same(k - 1, k), next = col != null && same(k, k + 1);
    final pad = EdgeInsetsDirectional.fromSTEB(prev ? 2 : 3, 1, next ? 2 : 3, 1);
    final end = EdgeInsetsDirectional.only(end: next ? 0 : 4);
    final bg = col == null ? extraBg?.call(k) : null;
    if (col != null) {
      back.add(Padding(padding: end, child: CustomPaint(painter: _HlPainter(col.withValues(alpha: 1), prev, next, rtl), child: Padding(padding: pad, child: Text(words[k], style: style.copyWith(color: const Color(0x00000000)))))));
    } else {
      back.add(Padding(padding: end, child: Text(words[k], style: style.copyWith(color: const Color(0x00000000)))));
    }
    final Widget box = col != null
        ? Padding(padding: pad, child: Text(words[k], style: style))
        : bg == null
            ? Text(words[k], style: style)
            : Container(decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)), child: Text(words[k], style: extraStyle?.call(k) ?? style));
    final Widget w = onTap == null ? box : GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onTap(k), child: box);
    front.add(Padding(padding: end, child: w));
  }
  Widget wrap(List<Widget> c) => Wrap(runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: c);
  if (hl.isEmpty) return wrap(front);
  return Stack(children: [
    Positioned.fill(child: IgnorePointer(child: Opacity(opacity: .45, child: wrap(back)))),
    wrap(front),
  ]);
  });
}

class _HlPainter extends CustomPainter {
  final Color color;
  final bool joinStart, joinEnd, rtl;
  _HlPainter(this.color, this.joinStart, this.joinEnd, this.rtl);
  @override
  void paint(Canvas canvas, Size size) {
    final left = rtl ? joinEnd : joinStart, right = rtl ? joinStart : joinEnd;
    const ov = 1.0; // يمتد الجانب المتصل بكسرًا فيلتحم بلا خط ولا نتوء
    final rect = Rect.fromLTRB(left ? -ov : 0, 0, size.width + (right ? ov : 0), size.height);
    const r = Radius.circular(6), z = Radius.zero;
    canvas.drawRRect(
      RRect.fromRectAndCorners(rect, topLeft: left ? z : r, bottomLeft: left ? z : r, topRight: right ? z : r, bottomRight: right ? z : r),
      Paint()..color = color,
    );
  }
  @override
  bool shouldRepaint(_HlPainter o) => o.color != color || o.joinStart != joinStart || o.joinEnd != joinEnd || o.rtl != rtl;
}
