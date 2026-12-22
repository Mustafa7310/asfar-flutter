import 'dart:convert';
import 'dart:typed_data';

import 'notebook_doc.dart';

/// كاتب DOCX بلا حزم خارجية: ملف Word مصغّر (OOXML) داخل ZIP بلا ضغط.
/// يدعم: العناوين، الفقرات، الاقتباس، القوائم، الجداول، والحاشيات في آخر المستند،
/// مع سميك/مائل/تحته خط/مشطوب والألوان. الصور تُستبدل بسطر «[صورة]» لأنها
/// محفوظة داخل التطبيق لا كملفات منفصلة.
class DocxWriter {
  static Uint8List build({required NbDoc doc, required String title, String author = ''}) {
    final body = StringBuffer();
    if (title.trim().isNotEmpty) body.write(_p([NbSpan(title.trim(), const NbStyle(bold: true, size: 34))], styleId: 'Title'));
    if (author.trim().isNotEmpty) body.write(_p([NbSpan(author.trim(), const NbStyle())], styleId: 'Subtitle'));
    for (final b in doc.blocks) {
      switch (b.kind) {
        case NbKind.h1:
        case NbKind.h2:
        case NbKind.h3:
        case NbKind.h4:
        case NbKind.h5:
        case NbKind.h6:
          final lvl = b.kind.index - NbKind.h1.index + 1;
          body.write(_p(b.spans, styleId: 'Heading$lvl', align: b.align));
        case NbKind.quote:
          body.write(_p(b.spans, styleId: 'Quote', align: b.align));
        case NbKind.bullet:
        case NbKind.number:
          body.write(_p([NbSpan('• ', const NbStyle()), ...b.spans], align: b.align));
        case NbKind.table:
          body.write(_table(b));
        case NbKind.rule:
          body.write('<w:p><w:pPr><w:pBdr><w:bottom w:val="single" w:sz="6" w:color="999999"/></w:pBdr></w:pPr></w:p>');
        case NbKind.image:
          body.write(_p([NbSpan('[صورة]', const NbStyle())]));
        case NbKind.raw:
          if (b.text.trim().isNotEmpty) body.write(_p([NbSpan(b.text.trim(), const NbStyle())]));
        case NbKind.footnote:
          body.write(_p([NbSpan('${b.noteNo}. ', const NbStyle(bold: true)), ...b.spans], styleId: 'Quote'));
        default:
          body.write(_p(b.spans, align: b.align, lineHeight: b.lineHeight, font: b.font));
      }
    }
    final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>$body<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="1417" w:right="1417" w:bottom="1417" w:left="1417"/></w:sectPr></w:body></w:document>';
    return _zip({
      '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
          '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
          '</Types>',
      '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
          '</Relationships>',
      'word/_rels/document.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
          '</Relationships>',
      'word/styles.xml': _styles,
      'word/document.xml': document,
    });
  }

  static const _styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/>'
      '<w:pPr><w:bidi/><w:jc w:val="right"/></w:pPr><w:rPr><w:sz w:val="24"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/>'
      '<w:pPr><w:bidi/><w:jc w:val="center"/></w:pPr><w:rPr><w:b/><w:sz w:val="40"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Subtitle"><w:name w:val="Subtitle"/><w:basedOn w:val="Normal"/>'
      '<w:pPr><w:bidi/><w:jc w:val="center"/></w:pPr><w:rPr><w:sz w:val="22"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
      '<w:pPr><w:bidi/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="36"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/>'
      '<w:pPr><w:bidi/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading3"><w:name w:val="heading 3"/><w:basedOn w:val="Normal"/>'
      '<w:pPr><w:bidi/><w:outlineLvl w:val="2"/></w:pPr><w:rPr><w:b/><w:sz w:val="28"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/>'
      '<w:pPr><w:bidi/><w:ind w:start="425"/></w:pPr><w:rPr><w:i/><w:color w:val="555555"/></w:rPr></w:style>'
      '</w:styles>';

  static String _p(List<NbSpan> spans, {String? styleId, String? align, double? lineHeight, String font = ''}) {
    final pr = StringBuffer('<w:pPr>');
    pr.write('<w:bidi/>');
    if (styleId != null) pr.write('<w:pStyle w:val="$styleId"/>');
    if (align != null && align.isNotEmpty) pr.write('<w:jc w:val="${_jc(align)}"/>');
    if (lineHeight != null) pr.write('<w:spacing w:line="${(lineHeight * 240).round()}" w:lineRule="auto"/>');
    if (font.isNotEmpty) pr.write('<w:rFonts w:ascii="${_esc(font)}" w:hAnsi="${_esc(font)}"/>');
    pr.write('</w:pPr>');
    final runs = StringBuffer();
    for (final s in spans) {
      if (s.text.isEmpty) continue;
      final r = StringBuffer('<w:r><w:rPr>');
      if (s.style.bold) r.write('<w:b/>');
      if (s.style.italic) r.write('<w:i/>');
      if (s.style.underline) r.write('<w:u w:val="single"/>');
      if (s.style.strike) r.write('<w:strike/>');
      if (s.style.color != null) r.write('<w:color w:val="${s.style.color!.replaceAll('#', '')}"/>');
      if (s.style.bg != null) r.write('<w:shd w:val="clear" w:fill="${s.style.bg!.replaceAll('#', '')}"/>');
      if (s.style.size != null) r.write('<w:sz w:val="${(s.style.size! * 2).round()}"/>');
      r.write('</w:rPr>');
      for (final line in s.text.split('\n')) {
        r.write('<w:t xml:space="preserve">${_esc(line)}</w:t>');
      }
      r.write('</w:r>');
      runs.write(r);
    }
    return '<w:p>$pr$runs</w:p>';
  }

  static String _table(NbBlock b) {
    final rows = b.rows ?? const <List<String>>[];
    if (rows.isEmpty) return '';
    final cols = rows.map((r) => r.length).fold<int>(1, (a, c) => c > a ? c : a);
    final sb = StringBuffer('<w:tbl><w:tblPr><w:bidiVisual/><w:tblW w:w="0" w:type="auto"/>'
        '<w:tblBorders><w:top w:val="single" w:sz="4"/><w:bottom w:val="single" w:sz="4"/>'
        '<w:insideH w:val="single" w:sz="4"/><w:insideV w:val="single" w:sz="4"/></w:tblBorders></w:tblPr>');
    for (var r = 0; r < rows.length; r++) {
      sb.write('<w:tr>');
      for (var c = 0; c < cols; c++) {
        final txt = c < rows[r].length ? rows[r][c] : '';
        final bold = b.headerRow && r == 0;
        sb.write('<w:tc><w:tcPr><w:tcW w:w="0" w:type="auto"/></w:tcPr>');
        sb.write(_p([NbSpan(txt, NbStyle(bold: bold))]));
        sb.write('</w:tc>');
      }
      sb.write('</w:tr>');
    }
    sb.write('</w:tbl><w:p></w:p>');
    return sb.toString();
  }

  static String _jc(String a) => switch (a) {
        'center' => 'center',
        'left' => 'start',
        'justify' => 'both',
        _ => 'end',
      };

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  // ---------------------------------------------------------------------------
  // ZIP بلا ضغط (stored) — كافٍ لملف DOCX ولا يحتاج حزمة خارجية.
  // ---------------------------------------------------------------------------

  static Uint8List _zip(Map<String, String> files) {
    final out = BytesBuilder();
    final central = BytesBuilder();
    var offset = 0;
    for (final e in files.entries) {
      final name = utf8.encode(e.key);
      final data = utf8.encode(e.value);
      final crc = _crc32(data);
      final local = BytesBuilder();
      local.add(_u32(0x04034b50));
      local.add(_u16(20));
      local.add(_u16(0x0800)); // UTF-8
      local.add(_u16(0)); // stored
      local.add(_u16(0));
      local.add(_u16(0));
      local.add(_u32(crc));
      local.add(_u32(data.length));
      local.add(_u32(data.length));
      local.add(_u16(name.length));
      local.add(_u16(0));
      local.add(name);
      local.add(data);
      final bytes = local.toBytes();
      out.add(bytes);
      central.add(_u32(0x02014b50));
      central.add(_u16(20));
      central.add(_u16(20));
      central.add(_u16(0x0800));
      central.add(_u16(0));
      central.add(_u16(0));
      central.add(_u16(0));
      central.add(_u32(crc));
      central.add(_u32(data.length));
      central.add(_u32(data.length));
      central.add(_u16(name.length));
      central.add(_u16(0));
      central.add(_u16(0));
      central.add(_u16(0));
      central.add(_u16(0));
      central.add(_u32(0));
      central.add(_u32(offset));
      central.add(name);
      offset += bytes.length;
    }
    final cd = central.toBytes();
    out.add(cd);
    out.add(_u32(0x06054b50));
    out.add(_u16(0));
    out.add(_u16(0));
    out.add(_u16(files.length));
    out.add(_u16(files.length));
    out.add(_u32(cd.length));
    out.add(_u32(offset));
    out.add(_u16(0));
    return out.toBytes();
  }

  static List<int> _u16(int v) => [v & 0xff, (v >> 8) & 0xff];
  static List<int> _u32(int v) => [v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff];

  static int _crc32(List<int> data) {
    var crc = 0xffffffff;
    for (final b in data) {
      crc ^= b;
      for (var k = 0; k < 8; k++) {
        crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
      }
    }
    return crc ^ 0xffffffff;
  }
}
