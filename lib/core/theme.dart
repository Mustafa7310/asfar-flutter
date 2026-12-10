import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/log.dart';

/// The web 0.11.0 ready themes (ثيمات جاهزة): p2 ذهبي, p3 برتقالي (default), p4 عنابي, p5 زمردي.
/// Colors measured from the page's data-palette blocks (light = body:not(.dark-mode), dark = body.dark-mode).
class AsfarScheme {
  final Color bg, header, card, inset, text, muted, border, accent, onAccent, diffBg, diffFg;
  const AsfarScheme({
    required this.bg,
    required this.card,
    required this.inset,
    required this.text,
    required this.muted,
    required this.border,
    required this.accent,
    required this.onAccent,
    required this.diffBg,
    required this.diffFg,
  }) : header = const Color(0x00000000);
}

class AsfarPalettes {
  static const order = ['p2', 'p3', 'p4', 'p5'];
  static const names = {'p2': 'ذهبي', 'p3': 'برتقالي', 'p4': 'عنابي', 'p5': 'زمردي'};

  static AsfarScheme of(String id, bool dark) {
    switch (id) {
      case 'p2':
        return dark
            ? _s(0xFF1C1C1C, 0xFF262626, 0xFF131313, 0xFFFFF8E6, 0xFFA9A394, 0xFFF5B700, 0xFF1C1C1C, 0x30F5B700, 0xFFF5B700)
            : _s(0xFFFFF8E6, 0xFFFFFCF2, 0xFFF3EAD0, 0xFF1C1C1C, 0xFF6B6558, 0xFFF5B700, 0xFF1C1C1C, 0x30F5B700, 0xFFF5B700);
      case 'p4':
        return dark
            ? _s(0xFF000000, 0xFF150609, 0xFF000000, 0xFFFFFFFF, 0xFFA89AA0, 0xFFC2304F, 0xFFFFFFFF, 0x30C2304F, 0xFFF08CA0)
            : _s(0xFFFFFFFF, 0xFFFFFFFF, 0xFFF4EDEF, 0xFF000000, 0xFF5E5558, 0xFF6D011A, 0xFFFFFFFF, 0x306D011A, 0xFF6D011A);
      case 'p5':
        return dark
            ? _s(0xFF02110C, 0xFF0A2419, 0xFF010906, 0xFFF3EBD6, 0xFF9FAE9F, 0xFF2A8057, 0xFFFFFFFF, 0x302A8057, 0xFF7FC49C)
            : _s(0xFFF3EBD6, 0xFFFAF5E6, 0xFFE6DDC2, 0xFF02110C, 0xFF4F5A50, 0xFF1A422F, 0xFFF3EBD6, 0x301A422F, 0xFF1A422F);
      case 'p3':
      default:
        return dark
            ? _s(0xFF060607, 0xFF111113, 0xFF020203, 0xFFFAFAFA, 0xFF9A9BA0, 0xFFFF5100, 0xFFFFFFFF, 0x2EFF6B00, 0xFFFFB380)
            : _s(0xFFFAFAFA, 0xFFFFFFFF, 0xFFEDEDEF, 0xFF060607, 0xFF5F6166, 0xFFFF5100, 0xFFFFFFFF, 0x30FF5100, 0xFFFF5100);
    }
  }

  static AsfarScheme _s(int bg, int card, int inset, int text, int muted, int accent, int onAccent, int diffBg, int diffFg) {
    final dark = ((text >> 16) & 0xFF) > 0x80; // light text => dark scheme
    return AsfarScheme(
      bg: Color(bg),
      card: Color(card),
      inset: Color(inset),
      text: Color(text),
      muted: Color(muted),
      border: dark ? const Color(0x17FAFAFA) : const Color(0x0F000000), // rgba(250,250,250,.09) / rgba(0,0,0,.06)
      accent: Color(accent),
      onAccent: Color(onAccent),
      diffBg: Color(diffBg),
      diffFg: Color(diffFg),
    );
  }
}

/// Light/dark/system (تغيير الوضع) + ready palette (ثيمات جاهزة), persisted like the page
/// (THEME_MODE + the p102 palette key; default داكن + برتقالي as the app always shipped).
class ThemeController extends ChangeNotifier with WidgetsBindingObserver {
  ThemeController._();
  static final ThemeController instance = ThemeController._();

  ThemeMode mode = ThemeMode.dark;
  String palette = 'p3';
  // حجم خط الواجهة (asfar_ui_font_size_v1): default 16, range 13-21 like the page
  int uiFontSize = 16;
  Brightness _platform = WidgetsBinding.instance.platformDispatcher.platformBrightness;
  bool _started = false;

  static const _kMode = 'asfar_theme_mode';
  static const _kPalette = 'asfar_palette';

  Future<void> load() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    try {
      final p = await SharedPreferences.getInstance();
      final m = p.getString(_kMode) ?? 'dark';
      mode = m == 'light' ? ThemeMode.light : m == 'system' ? ThemeMode.system : ThemeMode.dark;
      final pal = p.getString(_kPalette) ?? 'p3';
      palette = AsfarPalettes.order.contains(pal) ? pal : 'p3';
      uiFontSize = ((p.getInt('asfar_ui_font_size_v1') ?? 16)).clamp(13, 21);
    } catch (e) { quietCatch(e); }
    notifyListeners();
  }

  /// Re-reads the saved theme (the floating-window engine calls this when the
  /// main app changed the theme).
  Future<void> reload() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      final m = p.getString(_kMode) ?? 'dark';
      mode = m == 'light' ? ThemeMode.light : m == 'system' ? ThemeMode.system : ThemeMode.dark;
      final pal = p.getString(_kPalette) ?? 'p3';
      palette = AsfarPalettes.order.contains(pal) ? pal : 'p3';
      uiFontSize = ((p.getInt('asfar_ui_font_size_v1') ?? 16)).clamp(13, 21);
    } catch (e) { quietCatch(e); }
    notifyListeners();
  }

  @override
  void didChangePlatformBrightness() {
    _platform = WidgetsBinding.instance.platformDispatcher.platformBrightness;
    if (mode == ThemeMode.system) notifyListeners();
  }

  bool get dark => mode == ThemeMode.dark || (mode == ThemeMode.system && _platform == Brightness.dark);

  AsfarScheme get scheme => AsfarPalettes.of(palette, dark);

  void setMode(ThemeMode m) {
    mode = m;
    SharedPreferences.getInstance().then((p) => p.setString(_kMode, m == ThemeMode.light ? 'light' : m == ThemeMode.system ? 'system' : 'dark'));
    notifyListeners();
  }

  void stepUiFont(int delta) {
    uiFontSize = (uiFontSize + delta).clamp(13, 21);
    SharedPreferences.getInstance().then((p) => p.setInt('asfar_ui_font_size_v1', uiFontSize));
    notifyListeners();
  }

  void setPalette(String id) {
    if (!AsfarPalettes.order.contains(id)) return;
    palette = id;
    SharedPreferences.getInstance().then((p) => p.setString(_kPalette, id));
    notifyListeners();
  }
}

/// Dynamic palette: every screen keeps reading AsfarPalette.*; values follow the current scheme.
class AsfarPalette {
  static AsfarScheme get _s => ThemeController.instance.scheme;
  static Color get bg => _s.bg;
  static Color get header => _s.bg.withValues(alpha: .816);
  static Color get card => _s.card;
  static Color get inset => _s.inset;
  static Color get text => _s.text;
  static Color get muted => _s.muted;
  static Color get border => _s.border;
  static Color get accent => _s.accent;

  /// لون التمييز عند استعماله كلون نص أو أيقونة: إن كان تباينه مع الخلفية أقل من ٣ (كالذهبي في الوضع الفاتح)
  /// يُستعمل لون النص العادي بدلًا منه حتى لا يضيع النص.
  static Color get accentText => _contrast(_s.accent, _s.bg) >= 3.0 ? _s.accent : _s.text;
  static double _lum(Color c) {
    double f(double v) => v <= .03928 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
    return .2126 * f(c.r) + .7152 * f(c.g) + .0722 * f(c.b);
  }

  static double _contrast(Color a, Color b) {
    final x = _lum(a), y = _lum(b);
    return (math.max(x, y) + .05) / (math.min(x, y) + .05);
  }
  static Color get onAccent => _s.onAccent;
  static Color get diffBg => _s.diffBg;
  static Color get diffFg => _s.diffFg;
}

/// Keeps a subtree at the platform text scale (used by readers that have
/// their own font-size control, so the UI font size doesn't double-apply).
Widget asfarFixedTextScale(Widget child) => Builder(
      builder: (c) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.noScaling), child: child),
    );

/// Section body text keeps its own size buttons: cancel the app-wide UI scale.
double asfarBody(double s) => s * 16 / ThemeController.instance.uiFontSize;

/// Re-applies the side-menu UI font size to a heading inside a reader that is
/// otherwise kept at fixed scale (section text keeps its own buttons).
Widget asfarUiScaled(Widget child) => Builder(
      builder: (c) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(ThemeController.instance.uiFontSize / 16)),
        child: child,
      ),
    );

ThemeData asfarTheme() {
  final s = ThemeController.instance.scheme;
  final dark = ThemeController.instance.dark;
  return ThemeData(
    brightness: dark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: s.bg,
    colorScheme: (dark ? const ColorScheme.dark() : const ColorScheme.light()).copyWith(primary: s.accent, onPrimary: s.onAccent, surface: s.card),
    useMaterial3: true,
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: s.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: s.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: s.border)),
      titleTextStyle: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: s.text),
      contentTextStyle: TextStyle(fontSize: 13.5, height: 1.7, color: s.muted),
    ),
  );
}
