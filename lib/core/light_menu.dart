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
  final screen = MediaQuery.of(anchor).size;
  final rtl = Directionality.of(anchor) == TextDirection.rtl;
  final spot = _anchorSpot(anchor, screen);
  final itemsH = items.length * 44.0 + 12;
  final below = spot.dy + 6;
  final fitsBelow = below + itemsH < screen.height - 12;
  final top = fitsBelow ? below : (spot.dy - 6 - itemsH).clamp(12.0, screen.height);
  var left = rtl ? spot.dx - width : spot.dx;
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
                        style: TextStyle(fontSize: 14, fontWeight: it.$2 == selected ? FontWeight.w800 : FontWeight.w600, color: it.$2 == selected ? AsfarPalette.accentText : AsfarPalette.text),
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

/// نقطة خروج القائمة: زر صغير محدَّد، أو آخر لمسة إن كان السياق الممرَّر
/// سياق الشاشة كلها (وهو ما كان يرمي القائمة إلى أعلى الشاشة).
Offset _anchorSpot(BuildContext anchor, Size screen) {
  final ro = anchor.findRenderObject();
  if (ro is RenderBox && ro.hasSize && ro.attached) {
    final size = ro.size;
    final wholePage = size.width >= screen.width * .92 && size.height >= screen.height * .5;
    if (!wholePage) {
      final o = ro.localToGlobal(Offset.zero);
      return Offset(o.dx + size.width, o.dy + size.height);
    }
  }
  return LastTap.pos;
}

/// آخر نقطة لمس في التطبيق؛ تُستعمل لفتح القائمة الخفيفة بجانب الزر الذي ضُغط.
class LastTap {
  static Offset pos = const Offset(200, 300);
}

/// يلف التطبيق ليسجّل آخر لمسة.
Widget lastTapRecorder(Widget child) => Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => LastTap.pos = e.position,
      child: child,
    );

/// القائمة الخفيفة الموحدة للقوائم الطويلة: تخرج بجانب آخر لمسة، قابلة للتمرير، ومعها بحث اختياري.
/// تحل محل كل أوراق الاختيار السفلية (_sheet).
Future<T?> showLightMenuAtTap<T>(
  BuildContext context,
  List<(String, T)> items, {
  T? selected,
  bool search = false,
  double width = 260,
}) {
  final screen = MediaQuery.of(context).size;
  final pad = MediaQuery.of(context).padding;
  final tap = LastTap.pos;
  // الارتفاع الفعلي المتوقع (لا الحد الأقصى) كي لا تطير القائمة القصيرة بعيدًا عن الزر.
  final est = items.length * 44.0 + 12 + (search ? 52 : 0);
  final roomBelow = screen.height - pad.bottom - 8 - (tap.dy + 18);
  final roomAbove = tap.dy - 18 - pad.top - 8;
  final fitsBelow = est <= roomBelow || roomBelow >= roomAbove;
  final maxH = (fitsBelow ? roomBelow : roomAbove).clamp(120.0, screen.height * .6);
  var left = (tap.dx - width / 2).clamp(8.0, screen.width - width - 8);
  final top = tap.dy + 18;
  final bottom = screen.height - (tap.dy - 18);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, _, __) {
      var q = '';
      return Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (ctx, set) {
          final list = q.isEmpty ? items : [for (final i in items) if (i.$1.toLowerCase().contains(q.toLowerCase())) i];
          return Stack(children: [
            Positioned(
              top: fitsBelow ? top : null,
              bottom: fitsBelow ? null : bottom,
              left: left,
              width: width,
              child: Material(
                color: AsfarPalette.card,
                elevation: 8,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  constraints: BoxConstraints(maxHeight: maxH),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (search)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                        child: TextField(
                          onChanged: (v) => set(() => q = v),
                          style: TextStyle(color: AsfarPalette.text, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'بحث', hintStyle: TextStyle(color: AsfarPalette.muted),
                            filled: true, fillColor: AsfarPalette.inset, isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    Flexible(
                      child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(vertical: 6), children: [
                        for (final it in list)
                          InkWell(
                            onTap: () => Navigator.pop(ctx, it.$2),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              alignment: AlignmentDirectional.centerStart,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Text(
                                it.$1,
                                style: TextStyle(fontSize: 14, fontWeight: it.$2 == selected ? FontWeight.w800 : FontWeight.w600, color: it.$2 == selected ? AsfarPalette.accentText : AsfarPalette.text),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ]);
        }),
      );
    },
  );
}

/// بديل DropdownButton بلا قائمة النظام: حقل يعرض القيمة الحالية ويفتح القائمة الخفيفة.
/// يقبل نفس عناصر DropdownMenuItem (أبناؤها نصوص) فيحل محله مباشرة.
class LightDropdown<T> extends StatelessWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final bool isExpanded;
  final Color? dropdownColor;
  final TextStyle? style;
  const LightDropdown({super.key, this.value, required this.items, this.onChanged, this.isExpanded = false, this.dropdownColor, this.style});

  String _label(DropdownMenuItem<T> i) {
    final c = i.child;
    return c is Text ? (c.data ?? c.textSpan?.toPlainText() ?? '') : '';
  }

  @override
  Widget build(BuildContext context) {
    final cur = items.where((i) => i.value == value).toList();
    final list = [for (final i in items) (_label(i), i.value as T)];
    final box = Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
      child: Row(children: [
        Expanded(child: Text(cur.isEmpty ? '' : _label(cur.first), maxLines: 1, overflow: TextOverflow.ellipsis, style: style ?? TextStyle(fontSize: 13.5, color: AsfarPalette.text))),
        Icon(Icons.expand_more, size: 20, color: AsfarPalette.muted),
      ]),
    );
    return Builder(
      builder: (c) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null
            ? null
            : () async {
                final v = await showLightMenuAtTap<T>(c, list, selected: value, search: list.length > 14);
                if (v != null) onChanged!(v);
              },
        child: box,
      ),
    );
  }
}
