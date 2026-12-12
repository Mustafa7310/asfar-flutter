import 'dart:io';
import 'dart:typed_data';

import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';

import 'package:asfar/data/pdf_text_layer.dart';

/// فحص حارس تغطية الخط: لا نحمّل خطًا مضمّنًا إلا إذا كان sfnt ويغطي كل حروف الصفحة،
/// وإلا نرجع للمطابقة بالاسم بدل مربعات فاضية.
Uint8List _font(String name) => Uint8List.fromList(File('assets/fonts/$name').readAsBytesSync());

void main() {
  test('تمييز sfnt من CFF', () {
    expect(pdfIsSfnt(_font('AsfarQuranUnicode.ttf')), isTrue);
    expect(pdfIsSfnt(_font('Masiri.ttf')), isTrue);
    expect(pdfIsSfnt(Uint8List.fromList([1, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0])), isFalse, reason: 'CFF ليس sfnt');
    expect(pdfIsSfnt(Uint8List.fromList([0, 1])), isFalse);
  });

  test('خط عربي يغطي حروفه', () {
    final basmala = 'بسم الله الرحمن الرحيم'.runes.toSet();
    expect(pdfCmapUncovered(_font('AsfarQuranUnicode.ttf'), basmala), isEmpty);
  });

  test('خط عبري يغطي حروفه', () {
    expect(pdfCmapUncovered(_font('AsfarHebrew.ttf'), 'בראשית'.runes.toSet()), isEmpty);
  });

  test('الحروف غير الموجودة تُكشف ناقصة', () {
    expect(pdfCmapUncovered(_font('AsfarQuranUnicode.ttf'), {0x4E2D, 0x6587}).length, 2, reason: 'CJK غير موجود');
    expect(pdfCmapUncovered(_font('AsfarHebrew.ttf'), {0x4E2D}), isNotEmpty);
    expect(pdfCmapUncovered(_font('AsfarQuranUnicode.ttf'), {0x10FFFF}), isNotEmpty);
  });

  test('البصمة ثابتة وتفرّق بين خطين', () {
    final a = pdfHash(_font('AsfarQuranUnicode.ttf'));
    final b = pdfHash(_font('Masiri.ttf'));
    expect(a, isNot(b));
    expect(pdfHash(_font('Masiri.ttf')), b);
  });

  test('مطابقة عائلات الخطوط بالاسم', () {
    expect(pdfFontFamily('TraditionalArabic-Bold'), 'Traditional Arabic');
    expect(pdfFontFamily('Amiri-Regular'), 'Amiri');
    expect(pdfFontFamily('ArialMT'), 'Arial');
    expect(pdfFontFamily('XYZUnknownFont'), isNull);
  });

  test('لون النص: الأبيض على خلفية فاتحة لا يختفي', () {
    const white = 0xFFFFFFFF;
    final c = pdfTextColor(white, const Color(0xFFFFFFFF));
    expect(c.computeLuminance(), lessThan(0.3));
    // لون داكن على خلفية فاتحة يبقى كما هو
    const red = 0xFFCC0000;
    expect(pdfTextColor(red, const Color(0xFFFFFFFF)).toARGB32(), red);
  });
}
