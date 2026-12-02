import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/notify.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('accent follows each ready palette in dark mode', () {
    expect(Notify.accentFor('p2', true), const Color(0xFFF5B700));
    expect(Notify.accentFor('p3', true), const Color(0xFFFF5100));
    expect(Notify.accentFor('p4', true), const Color(0xFFC2304F));
    expect(Notify.accentFor('p5', true), const Color(0xFF2A8057));
  });

  test('accent follows each ready palette in light mode', () {
    expect(Notify.accentFor('p2', false), const Color(0xFFF5B700));
    expect(Notify.accentFor('p3', false), const Color(0xFFFF5100));
    expect(Notify.accentFor('p4', false), const Color(0xFF6D011A));
    expect(Notify.accentFor('p5', false), const Color(0xFF1A422F));
  });

  test('accentColor defaults to the app orange (p3 dark)', () {
    expect(Notify.accentColor(), const Color(0xFFFF5100));
  });

  test('progressText formats a rounded percent with the Arabic sign', () {
    expect(Notify.progressText(0), 'جارٍ التنزيل 0٪');
    expect(Notify.progressText(0.456), 'جارٍ التنزيل 46٪');
    expect(Notify.progressText(1), 'جارٍ التنزيل 100٪');
  });
}
