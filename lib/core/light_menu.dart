import 'package:flutter/material.dart';

import 'theme.dart';

/// القائمة الخفيفة البسيطة التي تخرج من الزر (قراره، دفعة ٢ بند ١٣): نمط واحد
/// لكل قوائم الاختيار. تُفتح تحت الزر الذي يمرَّر سياقه، وتنقلب لفوق إن لم
/// يتسع المكان، وتُغلق بالنقر خارجها.
Future<T?> showLightMenu<T>(
  BuildContext anchor,
  List<(String, T)> items, {
  T? selected,
  double width = 190,
}) {
  final box = anchor.findRenderObject() as RenderBox;
  final topLeft = box.localToGlobal(Offset.zero);
  final size = box.size;
  final screen = MediaQuery.of(anchor).size;
  final rtl = Directionality.of(anchor) == TextDirection.rtl;
  final itemsH = items.length * 44.0 + 12;
  final below = topLeft.dy + size.height + 6;
  final fitsBelow = below + itemsH < screen.height - 12;
  final top = fitsBelow ? below : (topLeft.dy - 6 - itemsH).clamp(12.0, screen.height);
  var left = rtl ? topLeft.dx + size.width - width : topLeft.dx;
  left = left.clamp(8.0, screen.width - width - 8);
  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, _, __) => Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Stack(children: [
        Positioned(
          top: top,
          left: left,
          width: width,
          child: Material(
            color: AsfarPalette.card,
            elevation: 8,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final it in items)
                  InkWell(
                    onTap: () => Navigator.pop(ctx, it.$2),
                    child: Container(
                      height: 44, alignment: AlignmentDirectional.centerStart, padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Text(
                        it.$1,
                        style: TextStyle(fontSize: 14, fontWeight: it.$2 == selected ? FontWeight.w800 : FontWeight.w600, color: it.$2 == selected ? AsfarPalette.accent : AsfarPalette.text),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    ),
  );
}
