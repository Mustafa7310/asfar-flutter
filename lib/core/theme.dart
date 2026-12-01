import 'package:flutter/material.dart';

/// Dark palette measured from the 0.10.8 page in headless Chrome.
class AsfarPalette {
  static const bg = Color(0xFF060607);
  static const header = Color(0xD0060607); // rgba(6,6,7,.816)
  static const card = Color(0xFF111113);
  static const inset = Color(0xFF020203);
  static const text = Color(0xFFFAFAFA);
  static const muted = Color(0xFF9A9BA0);
  static const border = Color(0x17FAFAFA); // rgba(250,250,250,.09)
  static const accent = Color(0xFFFF5100);
}

ThemeData asfarTheme() => ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AsfarPalette.bg,
      colorScheme: const ColorScheme.dark(primary: AsfarPalette.accent, surface: AsfarPalette.card),
      useMaterial3: true,
    );
