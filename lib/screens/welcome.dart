import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme.dart';
import '../data/sync_client.dart';
import 'account.dart';

/// نافذة أول تشغيل: إنشاء حساب أو تسجيل الدخول أو المتابعة بدون حساب.
/// لا تحجب التطبيق: زر «متابعة بدون حساب» دائمًا متاح، وزر الرجوع يُعدّ
/// اختيارًا للمتابعة كضيف، فلا يعلق المستخدم إن كان الخادم غير متاح.
const String kFirstRunKey = 'asfar_first_run_done_v1';

/// يفتح النافذة مرة واحدة فقط، ولا يفتحها إن كانت هناك جلسة محفوظة.
Future<void> showWelcomeIfFirstRun(BuildContext context, AsfarSync sync) async {
  try {
    final p = await SharedPreferences.getInstance();
    if (p.getBool(kFirstRunKey) == true) return;
    if (sync.signedIn) {
      await p.setBool(kFirstRunKey, true);
      return;
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => WelcomeScreen(sync: sync),
    ));
  } catch (_) {}
}

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.sync});
  final AsfarSync sync;
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _busy = false;

  Future<void> _finish() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(kFirstRunKey, true);
    } catch (_) {}
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _open({required bool register}) async {
    if (_busy) return;
    setState(() => _busy = true);
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          title: Text(register ? 'إنشاء حساب' : 'تسجيل الدخول',
              style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, color: AsfarPalette.text)),
          iconTheme: IconThemeData(color: AsfarPalette.text),
        ),
        body: AccountScreen(
          sync: widget.sync,
          initialRegister: register,
          onGuest: () => Navigator.of(ctx).maybePop(),
        ),
      ),
    ));
    if (!mounted) return;
    setState(() => _busy = false);
    // إن أنشأ حسابًا أو دخل، انتهت مهمة النافذة.
    if (widget.sync.signedIn) {
      await _finish();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return PopScope(
      // الرجوع = متابعة بدون حساب، ولا يُعاد العرض في التشغيل التالي.
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          SharedPreferences.getInstance().then((p) => p.setBool(kFirstRunKey, true)).catchError((_) => null);
        }
      },
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(
                    width: 74, height: 74,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(22)),
                    child: Text('أسفار', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 20, fontWeight: FontWeight.w800, color: AsfarPalette.onAccent)),
                  ),
                  const SizedBox(height: 18),
                  Text('مرحبًا بك في أسفار',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 21, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                  const SizedBox(height: 8),
                  Text('بياناتك تُحفظ على جهازك أولًا. وإن أنشأت حسابًا تُزامَن ملاحظاتك ونوتتك وتظليلك ومحفوظاتك مشفّرة بين أجهزتك.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.muted)),
                  const SizedBox(height: 24),
                  _btn('إنشاء حساب', accent, AsfarPalette.onAccent, _busy ? null : () => _open(register: true)),
                  const SizedBox(height: 10),
                  _btn('تسجيل الدخول', AsfarPalette.card, AsfarPalette.text, _busy ? null : () => _open(register: false), border: true),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: _busy ? null : _finish,
                    child: Text('متابعة بدون حساب', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.muted)),
                  ),
                  const SizedBox(height: 10),
                  Text('يمكنك إنشاء الحساب أو الدخول في أي وقت من «الملف الشخصي».',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _btn(String label, Color bg, Color fg, VoidCallback? tap, {bool border = false}) => GestureDetector(
        onTap: tap,
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: border ? Border.all(color: AsfarPalette.border) : null,
          ),
          child: Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg)),
        ),
      );
}
