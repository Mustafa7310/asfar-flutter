import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';

/// Floating bubbles (notebook + Abd) shown over other apps through the native
/// foreground service in android/.../BubbleOverlayService.kt.
///
/// Parity with the 0.10.8 page:
/// - notebook bubble defaults ON (same key as the page, asfar_nb_bubble_v1),
///   Abd bubble defaults OFF;
/// - both bubbles use the theme accent (user edit, Dec 1);
/// - the notebook toggle is one synced setting between the side menu and the
///   Notebook settings, applied to the overlay immediately (user edit, Dec 1).
class Bubbles {
  Bubbles._();

  static const _ch = MethodChannel('asfar/bubbles');
  static const notebookKey = 'asfar_nb_bubble_v1';
  static const abdKey = 'asfar_ab_bubble_v1';

  /// Synced toggle state. The side menu and the Notebook settings both bind to
  /// these, so a change in one is visible in the other and reaches the native
  /// overlay at once.
  static final notebookOn = ValueNotifier<bool>(true);
  static final abdOn = ValueNotifier<bool>(false);

  static bool _ready = false;
  static VoidCallback? _onOpenNotebook;
  static VoidCallback? _onOpenAbd;
  static bool _pendingNotebook = false, _pendingAbd = false;

  /// Call once at startup with the routing for bubble taps (open the notebook
  /// quick-notes and the Abd screen). Re-applies the saved toggles and the
  /// accent to the native overlay service, and honours a cold start launched
  /// by a bubble tap while the process was dead.
  static Future<void> init({VoidCallback? onOpenNotebook, VoidCallback? onOpenAbd}) async {
    _onOpenNotebook = onOpenNotebook;
    _onOpenAbd = onOpenAbd;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'openNotebook':
          _onOpenNotebook?.call();
        case 'openAbd':
          _onOpenAbd?.call();
      }
    });
    final p = await SharedPreferences.getInstance();
    notebookOn.value = p.getBool(notebookKey) ?? true;
    abdOn.value = p.getBool(abdKey) ?? false;
    _ready = true;
    await _push();
    try {
      final open = await _ch.invokeMethod<String>('getInitialOpen');
      if (open == 'notebook') _onOpenNotebook?.call();
      if (open == 'ai') _onOpenAbd?.call();
    } catch (_) {}
  }

  static Future<void> setNotebook(bool v) => _set(notebook: true, value: v);
  static Future<void> setAbd(bool v) => _set(notebook: false, value: v);

  static Future<void> _set({required bool notebook, required bool value}) async {
    if (value && !await hasOverlayPermission()) {
      // The system only grants "display over other apps" from its own settings
      // screen. Remember the intent; onAppResumed finishes it on return.
      if (notebook) {
        _pendingNotebook = true;
      } else {
        _pendingAbd = true;
      }
      await requestOverlayPermission();
      return;
    }
    (notebook ? notebookOn : abdOn).value = value;
    final p = await SharedPreferences.getInstance();
    await p.setBool(notebook ? notebookKey : abdKey, value);
    await _push();
  }

  /// Call from the app lifecycle observer on resume: finishes enabling a
  /// bubble whose trip to the system overlay-permission screen just returned.
  static Future<void> onAppResumed() async {
    if (!_pendingNotebook && !_pendingAbd) return;
    if (!await hasOverlayPermission()) return;
    if (_pendingNotebook) {
      _pendingNotebook = false;
      await setNotebook(true);
    }
    if (_pendingAbd) {
      _pendingAbd = false;
      await setAbd(true);
    }
  }

  static Future<bool> hasOverlayPermission() async {
    try {
      return await _ch.invokeMethod<bool>('hasOverlayPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens the system "display over other apps" settings screen for this app.
  static Future<void> requestOverlayPermission() async {
    try {
      await _ch.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  /// Pushes the current toggle state and theme accent to the native bubbles.
  /// Call again whenever the theme accent changes.
  static Future<void> sync() => _push();

  static Future<void> _push() async {
    if (!_ready) return;
    try {
      await _ch.invokeMethod('sync', {
        'notebook': notebookOn.value,
        'abd': abdOn.value,
        'accent': AsfarPalette.accent.toARGB32(),
      });
    } catch (_) {}
  }
}

/// A switch bound to the synced bubble toggles. One for the notebook bubble
/// (side menu and Notebook settings), one for the Abd bubble.
class BubbleSwitch extends StatelessWidget {
  final bool notebook;
  const BubbleSwitch({super.key, this.notebook = true});

  @override
  Widget build(BuildContext context) {
    final listenable = notebook ? Bubbles.notebookOn : Bubbles.abdOn;
    return ValueListenableBuilder<bool>(
      valueListenable: listenable,
      builder: (context, on, _) => Switch(
        value: on,
        activeTrackColor: AsfarPalette.accent,
        onChanged: (v) => notebook ? Bubbles.setNotebook(v) : Bubbles.setAbd(v),
      ),
    );
  }
}
