import 'dart:ffi';
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:flutter/services.dart' show FontLoader;

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart';

import '../core/log.dart';

/// طبقة نص الصفحة بخصائصها الحقيقية من ملف PDF نفسه.
///
/// ملف PDF يحمل الخط والحجم واللون وموضع كل حرف في موارد الصفحة ومجرى المحتوى،
/// والمكتبة العليا (pdfrx) لا تُظهر منها إلا النص والمستطيلات. هنا نقرأ الخصائص
/// مباشرة من pdfium (المحرّك نفسه الذي يقرأ به التطبيق الملف) فنحصل على:
/// - لون التعبئة الفعلي لكل حرف (FPDFText_GetFillColor)
/// - حجم الخط بالنقاط (FPDFText_GetFontSize)
/// - اسم الخط وأعلامه: عريض/مائل (FPDFText_GetFontInfo)
/// - موضع الحرف في إحداثيات الصفحة (FPDFText_GetCharBox)
///
/// ما لا يُعطيه هذا الطريق: برنامج الخط المضمّن نفسه (الملف المضمّن عادة مجموعة
/// جزئية، وتحميله يحتاج فحص جدول cmap أولًا). فاسم الخط يُطابق بأقرب عائلة
/// متاحة على الجهاز، ولو ما فيهاش عائلة مطابقة يُستعمل خط التطبيق.
/// خط من خطوط الصفحة وحالته: مدمج من الملف، أو مطابقة بالاسم، أو غير قابل للاستعمال.
class PdfFontFace {
  final String name;
  final bool embedded;
  final String? family;
  final String note;
  const PdfFontFace({required this.name, required this.embedded, this.family, required this.note});
  static const none = PdfFontFace(name: '', embedded: false, note: '');
}

/// يسجّل برامج الخطوط المضمّنة في المحرّك مرة واحدة لكل خط، بشرط أن يكون
/// الملف خطًا كامل الوصف (sfnt) وأن يغطي جدول cmap فيه كل حروف الصفحة.
/// غير ذلك يرجع للمطابقة بالاسم، فلا تظهر مربعات فاضية.
class _FontRegistry {
  static final _byKey = <String, PdfFontFace>{};
  static int _loaded = 0;
  static const _maxFaces = 16;
  static const _maxBytes = 8 * 1024 * 1024;

  static Future<PdfFontFace> resolve(String name, Uint8List? data, Set<int> codepoints) async {
    PdfFontFace fallback(String note) => PdfFontFace(name: name, embedded: false, family: pdfFontFamily(name), note: note);
    if (data == null || data.isEmpty) return fallback('مطابقة بالاسم');
    if (data.length > _maxBytes) return fallback('حجم الخط كبير');
    if (!pdfIsSfnt(data)) return fallback('ليس TrueType/OpenType');
    final key = '${name}_${data.length}_${pdfHash(data)}';
    final cached = _byKey[key];
    if (cached != null) return cached;
    final missing = pdfCmapUncovered(data, codepoints);
    if (missing.isNotEmpty) {
      final face = fallback('تغطية ناقصة (${missing.length} حرفًا)');
      _byKey[key] = face;
      return face;
    }
    if (_loaded >= _maxFaces) return fallback('تجاوز حد الخطوط المسجّلة');
    final family = 'asfar_pdf_${pdfHash(data)}';
    try {
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.view(data.buffer, data.offsetInBytes, data.lengthInBytes)));
      await loader.load();
      _loaded++;
      final face = PdfFontFace(name: name, embedded: true, family: family, note: 'مدمج من الملف');
      _byKey[key] = face;
      return face;
    } catch (_) {
      return fallback('تعذر تحميل الخط');
    }
  }
}

/// هل الملف خط sfnt (TrueType/OpenType) قابلًا للتحميل، أم CFF مجرد أو غيره؟
bool pdfIsSfnt(Uint8List d) {
  if (d.length < 12) return false;
  final tag = (d[0] << 24) | (d[1] << 16) | (d[2] << 8) | d[3];
  return tag == 0x00010000 || tag == 0x4F54544F /*OTTO*/ || tag == 0x74727565 /*true*/;
}

/// بصمة سريعة للخط (لتمييز الملفات وتسمية العائلة).
int pdfHash(Uint8List d) {
  var h = 0x811C9DC5;
  final n = d.length < 4096 ? d.length : 4096;
  for (var i = 0; i < n; i++) {
    h = (h ^ d[i]) * 0x01000193 & 0xFFFFFFFF;
  }
  return h;
}

int _u16(Uint8List d, int o) => (d[o] << 8) | d[o + 1];
int _u32(Uint8List d, int o) => (d[o] << 24) | (d[o + 1] << 16) | (d[o + 2] << 8) | d[o + 3];

/// الحروف التي لا يغطيها جدول cmap في الخط. قائمة فارغة = تغطية كاملة.
List<int> pdfCmapUncovered(Uint8List d, Set<int> codepoints) {
  final missing = <int>[];
  try {
    final numTables = _u16(d, 4);
    var cmapOff = -1;
    for (var i = 0; i < numTables; i++) {
      final rec = 12 + i * 16;
      if (rec + 16 > d.length) break;
      if (d[rec] == 0x63 && d[rec + 1] == 0x6D && d[rec + 2] == 0x61 && d[rec + 3] == 0x70) {
        cmapOff = _u32(d, rec + 8);
        break;
      }
    }
    if (cmapOff < 0 || cmapOff + 4 > d.length) return codepoints.toList();
    final nSub = _u16(d, cmapOff + 2);
    var best = -1, bestFormat = 0;
    for (var i = 0; i < nSub; i++) {
      final r = cmapOff + 4 + i * 8;
      if (r + 8 > d.length) break;
      final platform = _u16(d, r), encoding = _u16(d, r + 2);
      final off = cmapOff + _u32(d, r + 4);
      if (off + 2 > d.length) continue;
      final format = _u16(d, off);
      final unicode = platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10));
      if (!unicode) continue;
      if (format == 12 && bestFormat != 12) {
        best = off;
        bestFormat = 12;
      } else if (format == 4 && bestFormat == 0) {
        best = off;
        bestFormat = 4;
      }
    }
    if (best < 0) return codepoints.toList();
    for (final cp in codepoints) {
      if (!_hasGlyph(d, best, bestFormat, cp)) missing.add(cp);
    }
  } catch (_) {
    return codepoints.toList();
  }
  return missing;
}

bool _hasGlyph(Uint8List d, int off, int format, int cp) {
  if (format == 12) {
    final nGroups = _u32(d, off + 12);
    var lo = 0, hi = nGroups - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final g = off + 16 + mid * 12;
      if (g + 12 > d.length) return false;
      final start = _u32(d, g), end = _u32(d, g + 4), glyph = _u32(d, g + 8);
      if (cp < start) {
        hi = mid - 1;
      } else if (cp > end) {
        lo = mid + 1;
      } else {
        return glyph + (cp - start) != 0;
      }
    }
    return false;
  }
  // format 4
  final segX2 = _u16(d, off + 6);
  final seg = segX2 ~/ 2;
  final endBase = off + 14;
  final startBase = endBase + segX2 + 2;
  final deltaBase = startBase + segX2;
  final rangeBase = deltaBase + segX2;
  for (var i = 0; i < seg; i++) {
    final end = _u16(d, endBase + i * 2);
    if (cp > end) continue;
    final start = _u16(d, startBase + i * 2);
    if (cp < start) return false;
    final delta = _u16(d, deltaBase + i * 2);
    final ro = _u16(d, rangeBase + i * 2);
    if (ro == 0) return ((cp + delta) & 0xFFFF) != 0;
    final gi = rangeBase + i * 2 + ro + (cp - start) * 2;
    if (gi + 2 > d.length) return false;
    var glyph = _u16(d, gi);
    if (glyph == 0) return false;
    glyph = (glyph + delta) & 0xFFFF;
    return glyph != 0;
  }
  return false;
}

class PdfTextLine {
  final String text;

  /// المستطيل في إحداثيات الصفحة (نقطة، والمحور الرأسي لأعلى كما في PDF).
  final double left, right, bottom, top;

  /// لون التعبئة كما في الملف (ARGB كامل العتامة).
  final int color;

  /// حجم الخط بالنقاط كما في الملف.
  final double sizePt;

  /// اسم الخط كما في الملف، وأعلامه.
  final String font;
  final bool bold, italic;

  /// الخط المستعمل فعليًا لهذا السطر.
  final PdfFontFace face;

  const PdfTextLine({
    this.face = PdfFontFace.none,
    required this.text,
    required this.left,
    required this.right,
    required this.bottom,
    required this.top,
    required this.color,
    required this.sizePt,
    required this.font,
    required this.bold,
    required this.italic,
  });

  double get width => right - left;
  double get height => top - bottom;
}

class PdfPageTextLayer {
  final double widthPt, heightPt;
  final List<PdfTextLine> lines;
  final List<PdfFontFace> fonts;
  const PdfPageTextLayer({required this.widthPt, required this.heightPt, required this.lines, required this.fonts});
}

/// عائلة خط معروفة على الجهاز، لمطابقة اسم خط الملف.
String? pdfFontFamily(String name) {
  final n = name.toLowerCase();
  if (n.contains('amiri')) return 'Amiri';
  if (n.contains('scheherazade')) return 'Scheherazade';
  if (n.contains('naskh') || n.contains('noto')) return 'Noto Naskh Arabic';
  if (n.contains('traditional')) return 'Traditional Arabic';
  if (n.contains('simplified')) return 'Simplified Arabic';
  if (n.contains('arial')) return 'Arial';
  if (n.contains('times')) return 'Times New Roman';
  if (n.contains('courier')) return 'Courier New';
  if (n.contains('georgia')) return 'Georgia';
  if (n.contains('verdana')) return 'Verdana';
  if (n.contains('tahoma')) return 'Tahoma';
  if (n.contains('calibri')) return 'Calibri';
  if (n.contains('cambria')) return 'Cambria';
  if (n.contains('messiri')) return 'AsfarMessiri';
  if (n.contains('quran')) return 'AsfarQuranUnicode';
  return null;
}

class _Char {
  final int code;
  final double left, right, bottom, top, size;
  final int color;
  final String font;
  final bool bold, italic;
  const _Char(this.code, this.left, this.right, this.bottom, this.top, this.size, this.color, this.font, this.bold, this.italic);
}

/// يقرأ خصائص صفحة كاملة. يرجع null لو تعذّر (ملف محمي، أو محرّك غير متاح)،
/// والواجهة عندئذٍ تستعمل الطريق الاحتياطي بلا خصائص.
Future<PdfPageTextLayer?> readPageTextLayer(String path, int pageNumber) async {
  PDFium? p;
  FPDF_DOCUMENT? doc;
  FPDF_PAGE? page;
  FPDF_TEXTPAGE? tp;
  Pointer<Utf8>? pathPtr;
  final buf = calloc<Uint8>(512);
  final leftP = calloc<Double>(), rightP = calloc<Double>(), bottomP = calloc<Double>(), topP = calloc<Double>();
  final rP = calloc<UnsignedInt>(), gP = calloc<UnsignedInt>(), bP = calloc<UnsignedInt>(), aP = calloc<UnsignedInt>();
  final flagsP = calloc<Int>();
  try {
    p = getPdfium();
    pathPtr = path.toNativeUtf8();
    doc = p.FPDF_LoadDocument(pathPtr.cast<Char>(), nullptr);
    if (doc == null) return null;
    page = p.FPDF_LoadPage(doc, pageNumber - 1);
    if (page == null) return null;
    final w = p.FPDF_GetPageWidth(page);
    final h = p.FPDF_GetPageHeight(page);
    tp = p.FPDFText_LoadPage(page);
    if (tp == null) return null;
    final n = p.FPDFText_CountChars(tp);
    if (n <= 0) return PdfPageTextLayer(widthPt: w, heightPt: h, lines: const [], fonts: const []);

    final chars = <_Char>[];
    final handles = <String, FPDF_FONT>{};
    final codepoints = <String, Set<int>>{};
    for (var i = 0; i < n; i++) {
      final code = p.FPDFText_GetUnicode(tp, i);
      if (code == 0) continue;
      if (p.FPDFText_GetCharBox(tp, i, leftP, rightP, bottomP, topP) == 0) continue;
      final left = leftP.value, right = rightP.value, bottom = bottomP.value, top = topP.value;
      if (right <= left && top <= bottom) continue;
      final size = p.FPDFText_GetFontSize(tp, i);
      var color = 0xFF000000;
      if (p.FPDFText_GetFillColor(tp, i, rP, gP, bP, aP) != 0) {
        final a = aP.value & 0xFF, r = rP.value & 0xFF, g = gP.value & 0xFF, b = bP.value & 0xFF;
        color = (a << 24) | (r << 16) | (g << 8) | b;
        if (a == 0) color = (color | 0xFF000000); // بعض الملفات لا تملأ قناة العتامة
      }
      var font = '';
      var flags = 0;
      final flen = p.FPDFText_GetFontInfo(tp, i, buf.cast<Void>(), 512, flagsP);
      if (flen > 0) {
        final bytes = buf.asTypedList(flen > 512 ? 512 : flen);
        final end = bytes.indexOf(0);
        font = String.fromCharCodes(bytes.sublist(0, end < 0 ? bytes.length : end));
        flags = flagsP.value;
      }
      if (font.isNotEmpty) {
        codepoints.putIfAbsent(font, () => <int>{}).add(code);
        if (!handles.containsKey(font)) {
          final obj = p.FPDFText_GetTextObject(tp, i);
          if (obj != null) {
            final fh = p.FPDFTextObj_GetFont(obj);
            if (fh != null) handles[font] = fh;
          }
        }
      }
      chars.add(_Char(
        code, left, right, bottom, top,
        size <= 0 ? (top - bottom) : size,
        color,
        font,
        (flags & 0x40000) != 0 || (flags & 0x10) != 0, // FPDF_FONT_BOLD
        (flags & 0x80000) != 0 || (flags & 0x40) != 0, // FPDF_FONT_ITALIC
      ));
    }
    if (chars.isEmpty) return PdfPageTextLayer(widthPt: w, heightPt: h, lines: const [], fonts: const []);

    // برامج الخطوط: تُقرأ مرة لكل خط في الصفحة، ثم تُسجَّل إن كانت تغطيتها كاملة.
    final faces = <String, PdfFontFace>{};
    for (final name in codepoints.keys) {
      Uint8List? data;
      final fh = handles[name];
      if (fh != null) {
        final sizeP = calloc<Size>();
        try {
          if (p.FPDFFont_GetFontData(fh, nullptr, 0, sizeP) != 0 && sizeP.value > 0 && sizeP.value <= 8 * 1024 * 1024) {
            final total = sizeP.value;
            final bufF = calloc<Uint8>(total);
            try {
              if (p.FPDFFont_GetFontData(fh, bufF, total, sizeP) != 0 && sizeP.value > 0) {
                data = Uint8List.fromList(bufF.asTypedList(sizeP.value));
              }
            } finally {
              calloc.free(bufF);
            }
          }
        } finally {
          calloc.free(sizeP);
        }
      }
      faces[name] = await _FontRegistry.resolve(name, data, codepoints[name] ?? const {});
    }

    // تجميع الحروف في سطور بحسب تقارب القاعدة، ثم ترتيبها حسب الاتجاه.
    chars.sort((a, b) => b.bottom.compareTo(a.bottom));
    final rows = <List<_Char>>[];
    for (final c in chars) {
      if (rows.isNotEmpty) {
        final last = rows.last;
        final base = last.map((e) => e.bottom).reduce((x, y) => x < y ? x : y);
        final ref = last.first.size <= 0 ? 10.0 : last.first.size;
        if ((c.bottom - base).abs() < ref * .55) {
          last.add(c);
          continue;
        }
      }
      rows.add([c]);
    }
    final usedFaces = <String, PdfFontFace>{};
    final out = <PdfTextLine>[];
    for (final row in rows) {
      final text = String.fromCharCodes(row.map((c) => c.code)).replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;
      final arabic = row.where((c) => c.code >= 0x0600 && c.code <= 0x06FF).length;
      final rtl = arabic * 2 >= row.length;
      row.sort((a, b) => rtl ? b.left.compareTo(a.left) : a.left.compareTo(b.left));
      var l = row.first.left, r = row.first.right, tp2 = row.first.top, bt = row.first.bottom;
      for (final c in row) {
        l = c.left < l ? c.left : l;
        r = c.right > r ? c.right : r;
        tp2 = c.top > tp2 ? c.top : tp2;
        bt = c.bottom < bt ? c.bottom : bt;
      }
      if (rtl) {
        // الحروف تُقرأ من اليمين لليسار: نعيد بناء النص بترتيب القراءة.
        final ordered = [...row]..sort((a, b) => b.left.compareTo(a.left));
        final t2 = String.fromCharCodes(ordered.map((c) => c.code)).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (t2.isEmpty) continue;
        out.add(_line(t2, l, r, bt, tp2, row.first, faces[row.first.font] ?? PdfFontFace.none, usedFaces));
      } else {
        out.add(_line(text, l, r, bt, tp2, row.first, faces[row.first.font] ?? PdfFontFace.none, usedFaces));
      }
    }
    return PdfPageTextLayer(widthPt: w, heightPt: h, lines: out, fonts: usedFaces.values.toList());
  } catch (e) {
    quietCatch(e);
    return null;
  } finally {
    if (tp != null && p != null) p.FPDFText_ClosePage(tp);
    if (page != null && p != null) p.FPDF_ClosePage(page);
    if (doc != null && p != null) p.FPDF_CloseDocument(doc);
    if (pathPtr != null) malloc.free(pathPtr);
    calloc.free(buf);
    calloc.free(leftP);
    calloc.free(rightP);
    calloc.free(bottomP);
    calloc.free(topP);
    calloc.free(rP);
    calloc.free(gP);
    calloc.free(bP);
    calloc.free(aP);
    calloc.free(flagsP);
  }
}

PdfTextLine _line(String text, double l, double r, double bottom, double top, _Char first, PdfFontFace face, Map<String, PdfFontFace> usedFaces) {
  if (first.font.isNotEmpty) usedFaces[first.font] = face;
  return PdfTextLine(
    face: face,
    text: text,
    left: l,
    right: r,
    bottom: bottom,
    top: top,
    color: first.color,
    sizePt: first.size,
    font: first.font,
    bold: first.bold,
    italic: first.italic,
  );
}

/// لون النص كما في الملف، مع ضمان وضوحه على خلفية القارئ:
/// الأبيض على خلفية فاتحة (كملف مطبوع على ورق) يصير لون النص العادي.
Color pdfTextColor(int argb, Color background) {
  final a = (argb >> 24) & 0xFF;
  final c = Color(argb | 0xFF000000);
  if (a == 0) return background.computeLuminance() > .5 ? const Color(0xFF111111) : const Color(0xFFEDEDED);
  final l = c.computeLuminance();
  final bl = background.computeLuminance();
  // فرق سطوع أقل من ٠٫٢٥ يعني نصًا شبه مختفٍ على الخلفية: نستعمل لون القارئ.
  if ((l - bl).abs() < .25) return bl > .5 ? const Color(0xFF111111) : const Color(0xFFEDEDED);
  return c;
}
