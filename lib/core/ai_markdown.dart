import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'theme.dart';

/// Port of the web page's ai.markdownHTML (+ asfar39 table pass) and the .asfar-ai-rich styles.
/// Block rules follow the page: fenced code, tables, hr, # ## ### headings, > quotes, - + * lists,
/// 1. / 1) lists, paragraphs split on blank lines. Inline: **bold**, __bold__, *italic*, `code`,
/// «..» and “..” scripture spans, plus bare scripture references (book chapter:verse).
class AiMarkdown extends StatelessWidget {
  final String text;
  final double fontSize;
  const AiMarkdown(this.text, {super.key, this.fontSize = 14});

  static const _books =
      'تكوين|الخروج|لاويين|العدد|التثنية|متى|مرقس|لوقا|يوحنا|أعمال الرسل|رومية|المزمور|المزامير';
  static final _refRe = RegExp('((?:$_books)\\s+\\d+\\s*:\\s*\\d+(?:[-–,؛]\\s*\\d+)*)');
  static final _inlineRe = RegExp(
      r'\*\*(.+?)\*\*|__(.+?)__|`([^`]+)`|(?<![*\w])\*([^*\n]+)\*(?!\*)|«([^»]+)»|“([^”]+)”|\[([^\]]+)\]\((https?://[^\s)]+)\)');

  static bool get _dark => ThemeController.instance.dark;
  static Color get headingColor => _dark ? const Color(0xFFFB923C) : const Color(0xFF1D4ED8);
  static Color get scriptureColor => _dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);

  static List<String> _cells(String line) {
    var s = line.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|') && !s.endsWith(r'\|')) s = s.substring(0, s.length - 1);
    return s.split(RegExp(r'(?<!\\)\|')).map((e) => e.trim().replaceAll(r'\|', '|')).toList();
  }

  static bool _isSep(List<String> c) => c.isNotEmpty && c.every((s) => RegExp(r'^:?-{3,}:?$').hasMatch(s));

  @override
  Widget build(BuildContext context) {
    final lines = text.replaceAll('\r', '').split('\n');
    final out = <Widget>[];
    final para = <String>[];
    void flushPara() {
      if (para.isEmpty) return;
      final t = para.join('\n').trim();
      para.clear();
      if (t.isEmpty) return;
      out.add(Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: _rich(t, _base())));
    }

    var i = 0;
    while (i < lines.length) {
      final l = lines[i];
      final tl = l.trim();
      if (tl.startsWith('```')) {
        flushPara();
        final buf = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          buf.add(lines[i]);
          i++;
        }
        i++;
        out.add(_codeBlock(buf.join('\n')));
        continue;
      }
      if (tl.isEmpty) {
        flushPara();
        i++;
        continue;
      }
      // table
      final header = _cells(l);
      if (l.contains('|') && header.length > 1 && i + 1 < lines.length) {
        final sep = _cells(lines[i + 1]);
        if (sep.length == header.length && _isSep(sep)) {
          flushPara();
          final rows = <List<String>>[];
          i += 2;
          while (i < lines.length && lines[i].contains('|') && lines[i].trim().isNotEmpty) {
            rows.add(_cells(lines[i]));
            i++;
          }
          out.add(_table(header, rows));
          continue;
        }
      }
      if (RegExp(r'^\s*[-*_]{3,}\s*$').hasMatch(l)) {
        flushPara();
        out.add(Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Divider(height: 1, color: AsfarPalette.border)));
        i++;
        continue;
      }
      final h = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(tl);
      if (h != null) {
        flushPara();
        final lvl = h.group(1)!.length;
        final size = lvl == 1 ? fontSize * 1.45 : lvl == 2 ? fontSize * 1.3 : lvl == 3 ? fontSize * 1.15 : fontSize * 1.05;
        final st = _base().copyWith(fontSize: size, fontWeight: FontWeight.w800, height: 1.55, color: lvl <= 3 ? headingColor : AsfarPalette.text);
        out.add(Padding(padding: EdgeInsets.only(top: fontSize * 1.1, bottom: fontSize * .45), child: _rich(h.group(2)!, st)));
        i++;
        continue;
      }
      if (tl.startsWith('>')) {
        flushPara();
        final buf = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          buf.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        out.add(_quote(buf.join('\n')));
        continue;
      }
      if (RegExp(r'^\s*[-+*]\s+').hasMatch(l)) {
        flushPara();
        final items = <String>[];
        while (i < lines.length && RegExp(r'^\s*[-+*]\s+').hasMatch(lines[i])) {
          items.add(lines[i].replaceFirst(RegExp(r'^\s*[-+*]\s+'), ''));
          i++;
        }
        out.add(_list(items, null));
        continue;
      }
      if (RegExp(r'^\s*\d+[.)]\s+').hasMatch(l)) {
        flushPara();
        final items = <String>[];
        final nums = <String>[];
        while (i < lines.length && RegExp(r'^\s*\d+[.)]\s+').hasMatch(lines[i])) {
          final m = RegExp(r'^\s*(\d+)[.)]\s+(.*)$').firstMatch(lines[i])!;
          nums.add(m.group(1)!);
          items.add(m.group(2)!);
          i++;
        }
        out.add(_list(items, nums));
        continue;
      }
      para.add(l);
      i++;
    }
    flushPara();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }

  TextStyle _base() => TextStyle(fontSize: fontSize, height: 1.95, color: AsfarPalette.text);

  Widget _rich(String t, TextStyle st) => SelectableText.rich(TextSpan(children: spans(t, st)), textAlign: TextAlign.start);

  /// Inline spans, reusable by other screens.
  static List<InlineSpan> spans(String t, TextStyle st) {
    final out = <InlineSpan>[];
    var at = 0;
    for (final m in _inlineRe.allMatches(t)) {
      if (m.start > at) out.addAll(_plain(t.substring(at, m.start), st));
      if (m.group(1) != null || m.group(2) != null) {
        out.addAll(spans(m.group(1) ?? m.group(2)!, st.copyWith(fontWeight: FontWeight.w800)));
      } else if (m.group(3) != null) {
        out.add(TextSpan(
            text: m.group(3),
            style: st.copyWith(fontFamily: 'monospace', fontSize: (st.fontSize ?? 14) * .9, backgroundColor: AsfarPalette.inset)));
      } else if (m.group(4) != null) {
        out.addAll(spans(m.group(4)!, st.copyWith(fontStyle: FontStyle.italic)));
      } else if (m.group(5) != null) {
        out.add(TextSpan(text: '«${m.group(5)}»', style: st.copyWith(color: scriptureColor)));
      } else if (m.group(6) != null) {
        out.add(TextSpan(text: '“${m.group(6)}”', style: st.copyWith(color: scriptureColor)));
      } else if (m.group(7) != null) {
        final url = m.group(8)!;
        out.add(TextSpan(
            text: m.group(7),
            style: st.copyWith(color: AsfarPalette.accent, decoration: TextDecoration.underline),
            recognizer: TapGestureRecognizer()..onTap = () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)));
      }
      at = m.end;
    }
    if (at < t.length) out.addAll(_plain(t.substring(at), st));
    return out;
  }

  static List<InlineSpan> _plain(String t, TextStyle st) {
    final out = <InlineSpan>[];
    var at = 0;
    for (final m in _refRe.allMatches(t)) {
      if (m.start > at) out.add(TextSpan(text: t.substring(at, m.start), style: st));
      out.add(TextSpan(text: m.group(0), style: st.copyWith(color: scriptureColor)));
      at = m.end;
    }
    if (at < t.length) out.add(TextSpan(text: t.substring(at), style: st));
    return out;
  }

  Widget _codeBlock(String code) => Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10), border: Border.all(color: AsfarPalette.border)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SelectableText(code, textDirection: TextDirection.ltr, style: TextStyle(fontFamily: 'monospace', fontSize: fontSize * .9, height: 1.6, color: AsfarPalette.text)),
        ),
      );

  Widget _quote(String t) {
    final c = _dark ? const Color(0xFF4ADE80) : AsfarPalette.accent;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.symmetric(vertical: fontSize * .55),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: _dark ? const Color(0x144ADE80) : AsfarPalette.inset,
        border: BorderDirectional(start: BorderSide(color: c, width: 3)),
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      child: _rich(t, _base().copyWith(color: _dark ? const Color(0xFF4ADE80) : AsfarPalette.text)),
    );
  }

  Widget _list(List<String> items, List<String>? nums) => Padding(
        padding: EdgeInsetsDirectional.only(start: fontSize * 1.5 - 8, top: 4, bottom: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var k = 0; k < items.length; k++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: nums == null ? 16 : 26,
                  child: Text(nums == null ? '•' : '${nums[k]}.', style: _base().copyWith(color: AsfarPalette.muted)),
                ),
                Expanded(child: _rich(items[k], _base())),
              ]),
            ),
        ]),
      );

  Widget _table(List<String> header, List<List<String>> rows) {
    final bd = BorderSide(color: AsfarPalette.border.withValues(alpha: .6));
    // نص الخلايا أكبر قليلًا من نص الرسالة (طلب المستخدم) مع بقاء عرض الجدول كعرض الرسالة:
    // الأعمدة بعرض نسبي حسب أطول محتوى فيلتفّ النص بدل التصغير التناسبي.
    final cs = TextStyle(fontSize: fontSize * 1.1, height: 1.6, color: AsfarPalette.text);
    Widget cell(String s, bool th) => Padding(
          padding: const EdgeInsets.all(9),
          child: _rich(s, th ? cs.copyWith(fontWeight: FontWeight.w700) : cs),
        );
    final weights = <int, TableColumnWidth>{
      for (var n = 0; n < header.length; n++)
        n: FlexColumnWidth(([header[n].length, ...rows.map((r) => n < r.length ? r[n].length : 0)].reduce((a, b) => a > b ? a : b)).clamp(6, 40).toDouble())
    };
    final tbl = Table(
      columnWidths: weights,
      border: TableBorder(top: bd, bottom: bd, left: bd, right: bd, horizontalInside: bd, verticalInside: bd),
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      children: [
        TableRow(decoration: BoxDecoration(color: AsfarPalette.inset), children: [for (final h in header) cell(h, true)]),
        for (final r in rows)
          TableRow(children: [for (var n = 0; n < header.length; n++) cell(n < r.length ? r[n] : '', false)]),
      ],
    );
    // الجدول يملأ عرض الرسالة بالضبط؛ النص يلتف داخل الخلايا بدل قصّ أو تمرير أفقي.
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      child: LayoutBuilder(
        builder: (context, cons) => SizedBox(width: cons.maxWidth, child: tbl),
      ),
    );
  }
}
