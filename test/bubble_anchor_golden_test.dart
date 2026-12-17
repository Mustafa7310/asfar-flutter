import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/theme.dart';

/// خط عربي حقيقي في الرسم، وإلا ظهرت الحروف مربعات.
Future<void> _loadArabic() async {
  final data = File('assets/fonts/Masiri.ttf').readAsBytesSync();
  final loader = FontLoader('AsfarMessiri')..addFont(Future.value(ByteData.view(data.buffer)));
  await loader.load();
}

const _ar = TextStyle(fontFamily: 'AsfarMessiri');

/// رسم تحقّق لتخطيط الفقاعة الثابتة: نفس معادلة الخدمة الأصلية
/// (خط الربع أفقيًا من جهة القراءة، منتصف الشاشة رأسيًا، والنافذة تحتها).
/// ليس لقطة جهاز: النافذة والفقاعة عرضان أصليان في أندرويد، فهذا رَسم للمواصفات.
class _Mock extends StatelessWidget {
  final Size size;
  final double frac;
  const _Mock(this.size, {this.frac = 0.75});

  @override
  Widget build(BuildContext context) {
    const bubble = 34.0;
    const gap = 6.0;
    final w = size.width, h = size.height;
    // نفس حساب anchorX/anchorY في BubbleOverlayService.
    final bx = (w * frac - bubble / 2).clamp(0.0, w - bubble);
    final by = (h / 2 - bubble / 2).clamp(0.0, h - bubble);
    final winW = (w * 0.80).clamp(240.0, w);
    final topY = by + bubble + gap;
    final winH = (h * 0.75).clamp(280.0, h - topY);
    final winX = (bx + bubble / 2 - winW / 2).clamp(0.0, w - winW);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: w,
        height: h,
        color: AsfarPalette.bg,
        child: Stack(children: [
          Positioned.fill(child: Padding(padding: const EdgeInsets.all(14), child: Text('محتوى التطبيق خلف الفقاعة', style: _ar.copyWith(color: AsfarPalette.muted, fontSize: 12)))),
          // خط الربع الأفقي (مرجع بصري فقط)
          Positioned(left: w * frac, top: 0, bottom: 0, child: Container(width: 1, color: AsfarPalette.border)),
          Positioned(
            left: winX, top: topY, width: winW, height: winH,
            child: Container(
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.accent, width: 2)),
              child: Center(child: Text('النافذة (${winW.round()}×${winH.round()})', style: _ar.copyWith(color: AsfarPalette.text, fontSize: 13))),
            ),
          ),
          Positioned(
            left: bx, top: by, width: bubble, height: bubble,
            child: Container(
              decoration: BoxDecoration(color: AsfarPalette.accent, shape: BoxShape.circle),
              child: Center(child: Text('א', style: TextStyle(color: AsfarPalette.onAccent, fontSize: 15, fontWeight: FontWeight.w800))),
            ),
          ),
          Positioned(
            left: 10, bottom: 10,
            child: Text('العرض ${w.round()} · الفقاعة عند ${(w * frac).round()} (${frac > .5 ? "ربع من اليمين" : "ربع من اليسار"}) · المنتصف رأسيًا ${(h / 2).round()}',
                style: _ar.copyWith(fontSize: 10, color: AsfarPalette.muted)),
          ),
        ]),
      ),
    );
  }
}

void main() {
  setUpAll(() async {
    await _loadArabic();
  });

  testWidgets('bubble anchor at phone width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(411, 891));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const _Mock(Size(411, 891)));
    await expectLater(find.byType(_Mock), matchesGoldenFile('goldens/bubble_anchor_411.png'));
  });

  testWidgets('bubble anchor at a wider window', (tester) async {
    await tester.binding.setSurfaceSize(const Size(700, 891));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const _Mock(Size(700, 891)));
    await expectLater(find.byType(_Mock), matchesGoldenFile('goldens/bubble_anchor_700.png'));
  });

  testWidgets('alternative reading: quarter from the left', (tester) async {
    await tester.binding.setSurfaceSize(const Size(411, 891));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const _Mock(Size(411, 891), frac: 0.25));
    await expectLater(find.byType(_Mock), matchesGoldenFile('goldens/bubble_anchor_alt_411.png'));
  });
}
