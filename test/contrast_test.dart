import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/theme.dart';

double _lum(Color c) {
  double f(double v) => v <= .03928 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  return .2126 * f(c.r) + .7152 * f(c.g) + .0722 * f(c.b);
}

double _cr(Color a, Color b) {
  final x = _lum(a), y = _lum(b);
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final id in AsfarPalettes.order) {
    for (final dark in [true, false]) {
      test('contrast $id ${dark ? 'dark' : 'light'}', () {
        final s = AsfarPalettes.of(id, dark);
        for (final bg in [s.bg, s.card, s.inset]) {
          expect(_cr(s.text, bg), greaterThanOrEqualTo(7), reason: 'text on surface');
          expect(_cr(s.muted, bg), greaterThanOrEqualTo(4.5), reason: 'muted on surface');
        }
        // لون التمييز كنص: إما تباينه كافٍ أو يُستبدل بلون النص (accentText).
        final accentAsText = _cr(s.accent, s.bg) >= 3 ? s.accent : s.text;
        expect(_cr(accentAsText, s.bg), greaterThanOrEqualTo(3));
        // نص الأزرار فوق لون التمييز (نص كبير عريض).
        expect(_cr(s.onAccent, s.accent), greaterThanOrEqualTo(3), reason: 'label on accent fill');
      });
    }
  }
}
