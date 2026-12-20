import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../screens/abd.dart';
import 'account_sync.dart';
import 'theme.dart';
import '../screens/notebook.dart' show NotebookStore;
import '../core/log.dart';

/// Floating bubbles (notebook + Abd) shown over other apps through the native
/// foreground service in android/.../BubbleOverlayService.kt. A tap opens a
/// floating, draggable, resizable window that runs [bubbleMainAi] /
/// [bubbleMainNotes] in a cached secondary engine.
///
/// - the toggles live in the synced keys asfar_notebook_bubble41 and
///   asfar_assistant_bubble39 as the plain strings 'on'/'off', both default OFF;
/// - both bubbles use the theme accent;
/// - the toggles work from anywhere (side menu, section settings): nothing here
///   depends on a section having been opened first.

/// Why a bubble could not be shown. [message] is the UI text.
enum BubbleProblem {
  noOverlay('يجب السماح لأسفار بالظهور فوق التطبيقات الأخرى لكي تعمل الفقاعة.'),
  addFailed('النظام رفض يعرض الفقاعة. اتأكد إن إذن الظهور فوق التطبيقات التانية متفعّل.'),
  startFailed('تعذّر تشغيل الفقاعة الآن. افتح أسفار وحاول تشغيلها مرة أخرى.'),
  miuiBackground(
    'تليفونك بيخبّي الفقاعة أول ما تخرج من أسفار. فعّل «عرض النوافذ المنبثقة أثناء التشغيل في الخلفية» '
    'من إعدادات أسفار، وفعّل كمان «التشغيل التلقائي» وخلّي توفير الطاقة «بدون قيود».',
  );

  final String message;
  const BubbleProblem(this.message);

  /// True when the fix is in an OEM/system settings page (the snackbar offers a button).
  bool get hasSettingsAction => this == miuiBackground || this == addFailed;
}

class Bubbles {
  Bubbles._();

  static const _ch = MethodChannel('asfar/bubbles');
  static const notebookKey = 'asfar_notebook_bubble41';
  static const abdKey = 'asfar_assistant_bubble39';
  static const _legacyNotebookKey = 'asfar_nb_bubble_v1';
  static const _legacyAbdKey = 'asfar_ab_bubble_v1';
  static const _pendingNotebookKey = 'asfar_bubble_pending_nb';
  static const _pendingAbdKey = 'asfar_bubble_pending_abd';

  /// Synced toggle state. The side menu and the Notebook settings both bind to
  /// these, so a change in one is visible in the other and reaches the native
  /// overlay at once.
  static final notebookOn = ValueNotifier<bool>(false);
  static final abdOn = ValueNotifier<bool>(false);

  /// The last problem that stops a bubble from showing (null when fine).
  static final problem = ValueNotifier<BubbleProblem?>(null);

  /// True when the native overlay accepted the bubbles: the system bubble floats
  /// over every app including ours, so the in-app Abd bubble must stay hidden.
  static final nativeActive = ValueNotifier<bool>(false);

  /// Optional: pass to MaterialApp.scaffoldMessengerKey so problems raised from
  /// the side menu (which has no BubbleSwitch) are shown as an in-app snackbar.
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();

  static bool _loaded = false;
  static bool _observing = false;
  static bool _themeHooked = false;
  static VoidCallback? _onOpenNotebook;
  static VoidCallback? _onOpenAbd;
  static bool _pendingNotebook = false, _pendingAbd = false;
  static final _lifecycle = _ResumeObserver();

  /// Call once at startup with the routing for bubble taps. Safe to call
  /// again. Also hooks the app lifecycle itself, so finishing "allow display
  /// over other apps" works even when the host page forgets onAppResumed.
  static Future<void> init({VoidCallback? onOpenNotebook, VoidCallback? onOpenAbd}) async {
    _onOpenNotebook = onOpenNotebook;
    _onOpenAbd = onOpenAbd;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'openNotebook':
          _onOpenNotebook?.call();
        case 'openAbd':
          _onOpenAbd?.call();
        case 'windowClosed':
          // The floating window ran in another isolate: re-read what it saved.
          await (await SharedPreferences.getInstance()).reload();
          await reloadFlags();
      }
    });
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(_lifecycle);
    }
    await _ensureLoaded();
    // Bubbles and their window follow every theme change of the app.
    // مرة واحدة فقط: init قد تُستدعى من أكثر من مدخل، والتكرار كان يراكم مستمعين دائمين.
    if (!_themeHooked) {
      _themeHooked = true;
      ThemeController.instance.addListener(() { Future<void>.delayed(const Duration(milliseconds: 300), sync); });
    }
    await _push();
    try {
      final open = await _ch.invokeMethod<String>('getInitialOpen');
      if (open == 'notebook') _onOpenNotebook?.call();
      if (open == 'ai') _onOpenAbd?.call();
    } catch (e) { quietCatch(e); }
  }

  /// Loads the saved toggles once, so every entry point (side menu, section
  /// settings, startup) behaves the same whether or not [init] ran yet.
  static Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    // One-time migration from the pre-sync bool keys.
    if (p.getString(notebookKey) == null && p.getBool(_legacyNotebookKey) != null) {
      await p.setString(notebookKey, p.getBool(_legacyNotebookKey)! ? 'on' : 'off');
      await p.remove(_legacyNotebookKey);
    }
    if (p.getString(abdKey) == null && p.getBool(_legacyAbdKey) != null) {
      await p.setString(abdKey, p.getBool(_legacyAbdKey)! ? 'on' : 'off');
      await p.remove(_legacyAbdKey);
    }
    notebookOn.value = p.getString(notebookKey) == 'on';
    abdOn.value = p.getString(abdKey) == 'on';
    _pendingNotebook = p.getBool(_pendingNotebookKey) ?? false;
    _pendingAbd = p.getBool(_pendingAbdKey) ?? false;
    _loaded = true;
  }

  static Future<void> setNotebook(bool v) => _set(notebook: true, value: v);
  static Future<void> setAbd(bool v) => _set(notebook: false, value: v);

  static Future<void> _set({required bool notebook, required bool value}) async {
    await _ensureLoaded();
    if (value && !await hasOverlayPermission()) {
      // The system only grants "display over other apps" from its own settings
      // screen. Remember the intent (persisted, so it survives the app being
      // killed while the settings screen is open); onAppResumed finishes it.
      await _setPending(notebook, true);
      _report(BubbleProblem.noOverlay, userInitiated: true);
      await requestOverlayPermission();
      return;
    }
    await _setPending(notebook, false);
    (notebook ? notebookOn : abdOn).value = value;
    final p = await SharedPreferences.getInstance();
    await p.setString(notebook ? notebookKey : abdKey, value ? 'on' : 'off');
    AccountSync.poke();
    await _push(userInitiated: value);
  }

  static Future<void> _setPending(bool notebook, bool v) async {
    if (notebook) {
      _pendingNotebook = v;
    } else {
      _pendingAbd = v;
    }
    final p = await SharedPreferences.getInstance();
    await p.setBool(notebook ? _pendingNotebookKey : _pendingAbdKey, v);
  }

  /// Re-reads the synced toggle keys (after account sync wrote new values) and
  /// applies them to the notifiers and the native overlay.
  static Future<void> reloadFlags() async {
    final p = await SharedPreferences.getInstance();
    notebookOn.value = p.getString(notebookKey) == 'on';
    abdOn.value = p.getString(abdKey) == 'on';
    _loaded = true;
    await _push();
  }

  /// Call from the app lifecycle observer on resume: finishes enabling a
  /// bubble whose trip to the system overlay-permission screen just returned,
  /// and re-checks that enabled bubbles can still be drawn (the permission can
  /// be revoked from system settings at any time). Idempotent.
  static Future<void> onAppResumed() async {
    await _ensureLoaded();
    if (_pendingNotebook || _pendingAbd) {
      if (!await hasOverlayPermission()) return;
      if (_pendingNotebook) await setNotebook(true);
      if (_pendingAbd) await setAbd(true);
      return;
    }
    if (notebookOn.value || abdOn.value) await _push();
  }

  static Future<bool> hasOverlayPermission() async {
    try {
      return await _ch.invokeMethod<bool>('hasOverlayPermission') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Hides the Abd bubble while the Abd section is open in the app, and brings it back on leaving.
  static Future<void> abdHidden(bool hidden) async {
    try {
      await _ch.invokeMethod('abdHidden', {'hidden': hidden});
    } catch (e) { quietCatch(e); }
  }

  /// Opens the system "display over other apps" settings screen for this app.
  static Future<void> requestOverlayPermission() async {
    try {
      await _ch.invokeMethod('requestOverlayPermission');
    } catch (e) { quietCatch(e); }
  }

  /// Opens the app's permission page: MIUI's own permission editor on Xiaomi /
  /// Redmi / POCO, the standard app-info page elsewhere.
  static Future<void> openOemSettings() async {
    try {
      await _ch.invokeMethod('openOemSettings');
    } catch (e) { quietCatch(e); }
  }

  /// Pushes the current toggle state and theme accent to the native bubbles.
  /// Call again whenever the theme accent changes.
  static Future<void> sync() => _push();

  static Future<void> _push({bool userInitiated = false}) async {
    if (!_loaded) return;
    final any = notebookOn.value || abdOn.value;
    String? status;
    try {
      status = await _ch.invokeMethod<String>('sync', {
        'notebook': notebookOn.value,
        'abd': abdOn.value,
        'accent': AsfarPalette.accent.toARGB32(),
        'onAccent': AsfarPalette.onAccent.toARGB32(),
        'bg': AsfarPalette.bg.toARGB32(),
      });
    } catch (_) {
      status = 'start_failed';
    }
    if (!any) {
      problem.value = null;
      return;
    }
    if (status == 'started') {
      // The service reports whether the system accepted the bubbles.
      await Future<void>.delayed(const Duration(milliseconds: 700));
      try {
        status = await _ch.invokeMethod<String>('status');
      } catch (e) { quietCatch(e); }
    }
    BubbleProblem? found = switch (status) {
      'no_overlay' => BubbleProblem.noOverlay,
      'add_failed' => BubbleProblem.addFailed,
      'start_failed' => BubbleProblem.startFailed,
      _ => null,
    };
    if (found == null) {
      // Drawing is allowed, but MIUI can still hide bubbles outside the app.
      try {
        if (await _ch.invokeMethod<String>('miuiBackgroundPopup') == 'denied') {
          found = BubbleProblem.miuiBackground;
        }
      } catch (e) { quietCatch(e); }
    }
    nativeActive.value = any && found == null;
    _report(found, userInitiated: userInitiated);
  }

  static void _report(BubbleProblem? p, {required bool userInitiated}) {
    final changed = problem.value != p;
    problem.value = p;
    if (p != null && (changed || userInitiated)) _showSnack(p);
  }

  static void _showSnack(BubbleProblem p) {
    final m = messengerKey.currentState;
    if (m == null) return;
    m.hideCurrentSnackBar();
    m.showSnackBar(SnackBar(
      duration: const Duration(seconds: 10),
      backgroundColor: AsfarPalette.card,
      content: Text(p.message, style: TextStyle(color: AsfarPalette.text, height: 1.6)),
      action: p.hasSettingsAction
          ? SnackBarAction(label: 'فتح الإعدادات', textColor: AsfarPalette.accent, onPressed: openOemSettings)
          : null,
    ));
  }
}

class _ResumeObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) Bubbles.onAppResumed();
  }
}

/// A switch bound to the synced bubble toggles. One for the notebook bubble
/// (side menu and Notebook settings), one for the Abd bubble. Shows the reason
/// when a bubble cannot be displayed.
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

// ---- Floating window entry points (secondary engine) -----------------------

const _windowCh = MethodChannel('asfar/bubble_window');

@pragma('vm:entry-point')
void bubbleMainAi() => _runWindow(ai: true);

@pragma('vm:entry-point')
void bubbleMainNotes() => _runWindow(ai: false);

Future<void> _runWindow({required bool ai}) async {
  WidgetsFlutterBinding.ensureInitialized();
  kInBubbleWindow = true;
  _windowCh.setMethodCallHandler((call) async {
    if (call.method == 'reloadTheme') await ThemeController.instance.reload();
  });
  // الثيم يُقرأ قبل أول إطار: بدونه تُرسم نافذة النوتة بلون السمة الافتراضي
  // (برتقالي) وحدود الحقول البرتقالية بدل لون ثيم التطبيق المختار.
  await ThemeController.instance.load();
  runApp(_BubbleWindowApp(ai: ai));
}

Future<void> _closeWindow() async {
  try {
    await _windowCh.invokeMethod('close');
  } catch (e) { quietCatch(e); }
}

/// The content of the floating window: the real Abd or Notebook screen with the
/// app theme, in its own engine (cached natively, so reopening is instant).
class _BubbleWindowApp extends StatelessWidget {
  final bool ai;
  const _BubbleWindowApp({required this.ai});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (_, __) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: asfarTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          backgroundColor: AsfarPalette.bg,
          body: ai ? AbdScreen(onBack: _closeWindow) : const BubbleNoteScreen(),
        ),
      ),
    );
  }
}


/// Floating notebook window: a title field and a body field. The draft is kept
/// in preferences on every keystroke, so it survives closing and reopening the
/// window until it is saved. Saved notes go to the notebook's «نوتاتي» tab.
class BubbleNoteScreen extends StatefulWidget {
  const BubbleNoteScreen({super.key});
  @override
  State<BubbleNoteScreen> createState() => _BubbleNoteScreenState();
}

class _BubbleNoteScreenState extends State<BubbleNoteScreen> {
  static const _kTitle = 'asfar_bubble_draft_title', _kBody = 'asfar_bubble_draft_body';
  final title = TextEditingController(), body = TextEditingController();
  bool ready = false, saved = false;

  @override
  void initState() {
    super.initState();
    () async {
      final p = await SharedPreferences.getInstance();
      await p.reload();
      title.text = p.getString(_kTitle) ?? '';
      body.text = p.getString(_kBody) ?? '';
      if (mounted) setState(() => ready = true);
    }();
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kTitle, title.text);
    await p.setString(_kBody, body.text);
  }

  Future<void> _save() async {
    if (title.text.trim().isEmpty && body.text.trim().isEmpty) return;
    final now = NotebookStore.nowIso();
    final id = 'nb_${DateTime.now().millisecondsSinceEpoch}';
    final all = await NotebookStore.load();
    all[id] = {
      'schema': 'asfar-note', 'version': 1, 'id': id, 'mode': 'note',
      'title': title.text.trim(), 'tags': <String>[], 'color': '#4b9c7b', 'author': '',
      'created': now, 'updated': now, 'paged': false, 'numbers': true, 'shared': false, 'authorPlace': 'below',
      'pages': [NotebookStore.textToHtml(body.text.trim())],
    };
    await NotebookStore.save(all);
    title.clear();
    body.clear();
    await _persist();
    if (!mounted) return;
    setState(() => saved = true);
    Future.delayed(const Duration(seconds: 2), () { if (mounted) setState(() => saved = false); });
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint, hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13),
        filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.all(12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.accent)),
      );

  @override
  Widget build(BuildContext context) {
    if (!ready) return const SizedBox.shrink();
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: TextField(controller: title, onChanged: (_) => _persist(), style: TextStyle(color: AsfarPalette.text), decoration: _dec('العنوان'))),
            const SizedBox(width: 8),
            // Save is an icon beside the title field, at the left.
            // الحفظ أيقونة وحدها بلون الثيم، بلا دائرة ملوّنة حولها.
            GestureDetector(
              onTap: _save,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Icon(saved ? Icons.check_rounded : Icons.save_outlined,
                    color: AsfarPalette.accentText, size: 26,
                    semanticLabel: saved ? 'تم الحفظ في النوتة' : 'حفظ'),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Expanded(
            child: TextField(
              controller: body, onChanged: (_) => _persist(), expands: true, minLines: null, maxLines: null,
              textAlignVertical: TextAlignVertical.top,
              style: TextStyle(color: AsfarPalette.text, height: 1.6), decoration: _dec('اكتب نوتتك هنا'),
            ),
          ),
        ]),
      ),
    );
  }
}
