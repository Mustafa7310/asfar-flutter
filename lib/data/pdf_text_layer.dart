import 'dart:ffi';
import 'dart:ui' show Color;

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

  const PdfTextLine({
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
  final Set<String> fonts;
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
    if (n <= 0) return PdfPageTextLayer(widthPt: w, heightPt: h, lines: const [], fonts: const {});

    final chars = <_Char>[];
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
      chars.add(_Char(
        code, left, right, bottom, top,
        size <= 0 ? (top - bottom) : size,
        color,
        font,
        (flags & 0x40000) != 0 || (flags & 0x10) != 0, // FPDF_FONT_BOLD
        (flags & 0x80000) != 0 || (flags & 0x40) != 0, // FPDF_FONT_ITALIC
      ));
    }
    if (chars.isEmpty) return PdfPageTextLayer(widthPt: w, heightPt: h, lines: const [], fonts: const {});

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
    final fonts = <String>{};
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
        out.add(_line(t2, l, r, bt, tp2, row.first, fonts));
      } else {
        out.add(_line(text, l, r, bt, tp2, row.first, fonts));
      }
    }
    return PdfPageTextLayer(widthPt: w, heightPt: h, lines: out, fonts: fonts);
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

PdfTextLine _line(String text, double l, double r, double bottom, double top, _Char first, Set<String> fonts) {
  if (first.font.isNotEmpty) fonts.add(first.font);
  return PdfTextLine(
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
