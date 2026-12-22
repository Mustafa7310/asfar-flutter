import 'notifications.dart';
import 'package:flutter/material.dart';
import '../core/theme.dart';
import 'home.dart' show svgIcon;

const navItems = [
  ['home', 'الرئيسية'],
  ['compare', 'مقارنة'],
  ['read', 'قراءة'],
  ['library', 'المكتبة'],
  ['ai', 'المساعد'],
  ['notes', 'ملاحظات'],
];

class AsfarBottomBar extends StatelessWidget {
  final String current;
  final void Function(String id) onTap;
  const AsfarBottomBar({super.key, required this.current, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: AsfarPalette.bg, border: Border(top: BorderSide(color: AsfarPalette.border))),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 63,
          child: Row(children: [
            for (final n in navItems)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onTap(n[0]),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      width: 49, height: 26,
                      decoration: BoxDecoration(
                        color: current == n[0] ? AsfarPalette.accent.withValues(alpha: .14) : null,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Center(child: svgIcon('nav_${n[0]}', current == n[0] ? AsfarPalette.accent : AsfarPalette.muted, 22)),
                    ),
                    const SizedBox(height: 3),
                    Text(n[1], style: TextStyle(fontSize: 11.5, fontWeight: current == n[0] ? FontWeight.w800 : FontWeight.w600, color: current == n[0] ? AsfarPalette.accentText : AsfarPalette.muted)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class ScreenHeader extends StatelessWidget {
  final String title;
  final VoidCallback onBack, onMenu;
  const ScreenHeader({super.key, required this.title, required this.onBack, required this.onMenu});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: AsfarPalette.header, border: Border(bottom: BorderSide(color: AsfarPalette.border))),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              GestureDetector(onTap: onBack, child: SizedBox(width: 40, height: 40, child: Center(child: svgIcon('back', AsfarPalette.text, 29)))),
              const SizedBox(width: 9),
              asfarUiScaled(Text(title, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 17, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
              const Spacer(),
              const NotifBell(),
              GestureDetector(onTap: onMenu, child: SizedBox(width: 40, height: 40, child: Center(child: svgIcon('menu_list', AsfarPalette.text, 22)))),
            ]),
          ),
        ),
      ),
    );
  }
}
