import 'package:flutter/material.dart';

/// Colors copied from the 0.10.8 page CSS variables (dark default, orange accent).
class AsfarPalette {
  final Color bgMain, bgSurface, bgInset, shadowDark, shadowLight, borderSoft;
  final Color accent, accentHover, textMain, textMuted, diffBg, diffText;
  final Brightness brightness;
  const AsfarPalette({
    required this.bgMain, required this.bgSurface, required this.bgInset,
    required this.shadowDark, required this.shadowLight, required this.borderSoft,
    required this.accent, required this.accentHover, required this.textMain,
    required this.textMuted, required this.diffBg, required this.diffText,
    required this.brightness,
  });

  static const dark = AsfarPalette(
    bgMain: Color(0xFF090A0B), bgSurface: Color(0xFF121316), bgInset: Color(0xFF050506),
    shadowDark: Color(0xD9000000), shadowLight: Color(0x0BFFFFFF), borderSoft: Color(0x12FFFFFF),
    accent: Color(0xFFFF6B00), accentHover: Color(0xFFE05E00),
    textMain: Color(0xFFF4F4F5), textMuted: Color(0xFF8A9096),
    diffBg: Color(0x2EFF6B00), diffText: Color(0xFFFFB380), brightness: Brightness.dark);

  static const light = AsfarPalette(
    bgMain: Color(0xFFE6E9EF), bgSurface: Color(0xFFE6E9EF), bgInset: Color(0xFFDDE1E9),
    shadowDark: Color(0x80A3ABB8), shadowLight: Color(0xD9FFFFFF), borderSoft: Color(0x0F000000),
    accent: Color(0xFFFF6B00), accentHover: Color(0xFFE05E00),
    textMain: Color(0xFF2C323D), textMuted: Color(0xFF6C7489),
    diffBg: Color(0x24FF6B00), diffText: Color(0xFFB34700), brightness: Brightness.light);

  List<BoxShadow> get raised => [
        BoxShadow(color: shadowDark, offset: const Offset(5, 5), blurRadius: 14),
        BoxShadow(color: shadowLight, offset: const Offset(-4, -4), blurRadius: 10),
      ];

  ThemeData toTheme() => ThemeData(
        brightness: brightness,
        scaffoldBackgroundColor: bgMain,
        fontFamily: 'Masiri',
        colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
            .copyWith(primary: accent, surface: bgSurface),
        useMaterial3: true,
      );
}

class AsfarTheme extends InheritedWidget {
  final AsfarPalette palette;
  const AsfarTheme({super.key, required this.palette, required super.child});
  static AsfarPalette of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<AsfarTheme>()!.palette;
  @override
  bool updateShouldNotify(AsfarTheme old) => old.palette != palette;
}
