import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/sync_client.dart';
import '../data/sync_crypto.dart' show SyncDecryptError;

/// Account + sync screen. Pass the app's single [AsfarSync] instance.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.sync});
  final AsfarSync sync;
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _name = TextEditingController(), _user = TextEditingController();
  final _pass = TextEditingController(), _pass2 = TextEditingController();
  bool _register = false, _busy = false, _showPass = false;
  String _status = '';
  bool _statusError = false;
  StreamSubscription<SyncState>? _sub;

  AsfarSync get s => widget.sync;

  @override
  void initState() {
    super.initState();
    _sub = s.states.listen((st) {
      if (!mounted) return;
      setState(() {
        _status = st.message;
        _statusError = st.phase == SyncPhase.error;
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    for (final c in [_name, _user, _pass, _pass2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() { _busy = true; _status = ''; });
    try {
      await job();
    } on SyncException catch (e) {
      if (mounted) setState(() { _status = e.message; _statusError = true; });
    } on SyncDecryptError catch (e) {
      if (mounted) setState(() { _status = e.message; _statusError = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<GuestChoice> _askGuest() async {
    final r = await showDialog<GuestChoice>(
      context: context,
      builder: (c) => _AsfarDialog(
        title: 'بيانات هذا الجهاز',
        body: 'يوجد على الجهاز تظليل وملاحظات ومحفوظات غير مرتبطة بحساب. هل تضيفها إلى هذا الحساب؟',
        actions: [
          _DialogAction('أضفها للحساب', GuestChoice.copy, primary: true),
          _DialogAction('احذفها من الجهاز', GuestChoice.discard),
          _DialogAction('إلغاء', GuestChoice.cancel),
        ],
      ),
    );
    return r ?? GuestChoice.cancel;
  }

  Future<void> _submit() => _run(() async {
        if (_register && _pass.text != _pass2.text) throw SyncException('كلمتا المرور غير متطابقتين.');
        final a = _register
            ? await s.register(name: _name.text, username: _user.text, password: _pass.text, onGuestData: _askGuest)
            : await s.login(username: _user.text, password: _pass.text, onGuestData: _askGuest);
        if (a == null) {
          _status = 'تم إلغاء الدخول.';
          return;
        }
        _pass.clear();
        _pass2.clear();
      });

  Future<void> _resolve() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => _AsfarDialog(
        title: 'حل تعارض المزامنة',
        body: 'عُدّل نفس العنصر على جهازين. اختر النسخة التي تُعتمد عند التعارض. بقية البيانات تُدمج دون فقد.',
        actions: [
          _DialogAction('احتفظ بما على هذا الجهاز', false, primary: true),
          _DialogAction('اعتمد نسخة الحساب', true),
        ],
      ),
    );
    if (r != null) await _run(() => s.resolveConflicts(preferRemote: r));
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 28), children: [
      Text(s.signedIn ? 'حساب أسفار' : (_register ? 'إنشاء حساب جديد' : 'تسجيل الدخول'),
          style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      const SizedBox(height: 14),
      if (s.signedIn) ..._signedIn(accent) else ..._form(accent),
      if (_status.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(_status, style: TextStyle(fontSize: 12.5, height: 1.6, color: _statusError ? const Color(0xFFEF6B6B) : AsfarPalette.muted)),
        ),
    ]);
  }

  List<Widget> _form(Color accent) => [
        if (_register) _field(_name, 'الاسم'),
        _field(_user, 'اسم المستخدم', ltr: true),
        _field(_pass, 'كلمة المرور', obscure: !_showPass, ltr: true, suffix: IconButton(
          tooltip: _showPass ? 'إخفاء كلمة المرور' : 'إظهار كلمة المرور',
          icon: Icon(_showPass ? Icons.visibility_off : Icons.visibility, size: 20, color: AsfarPalette.muted),
          onPressed: () => setState(() => _showPass = !_showPass),
        )),
        if (_register) _field(_pass2, 'تأكيد كلمة المرور', obscure: !_showPass, ltr: true),
        if (_register)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text('اليوزرنيم من ٣ إلى ٣٠ حرفًا إنجليزيًا صغيرًا أو رقمًا أو _. كلمة المرور لا تقل عن ١٠ أحرف. لا توجد استعادة لكلمة المرور، فاحفظها.',
                style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
          ),
        SizedBox(
          height: 46,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(_register ? 'إنشاء الحساب' : 'دخول', style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: _busy ? null : () => setState(() { _register = !_register; _status = ''; _pass.clear(); _pass2.clear(); }),
          child: Text(_register ? 'لديك حساب؟ تسجيل الدخول' : 'ليس لديك حساب؟ إنشاء حساب جديد', style: TextStyle(color: accent, fontSize: 13)),
        ),
      ];

  List<Widget> _signedIn(Color accent) {
    final a = s.account!;
    final conflicts = s.state.phase == SyncPhase.conflicts;
    return [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(a.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 4),
          Directionality(textDirection: TextDirection.ltr, child: Text('@${a.username}', style: const TextStyle(fontSize: 13, color: AsfarPalette.muted))),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _outlined('مزامنة الآن', accent, _busy ? null : () => _run(s.syncNow))),
        const SizedBox(width: 8),
        Expanded(child: _outlined('تسجيل الخروج', AsfarPalette.muted, _busy ? null : () => _run(s.logout))),
      ]),
      if (conflicts) ...[
        const SizedBox(height: 8),
        _outlined('حل تعارض المزامنة', accent, _busy ? null : _resolve),
      ],
      const SizedBox(height: 10),
      const Text('تُزامَن الملاحظات والنوتة والتظليل والمحفوظات وإعداد الفقاعة، مشفّرة بكلمة مرورك قبل أن تغادر الجهاز. الحد ١ ميجابايت، نصوص صغيرة فقط.',
          style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
    ];
  }

  Widget _outlined(String t, Color c, VoidCallback? onTap) => SizedBox(
        height: 44,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(side: BorderSide(color: c.withOpacity(0.6)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          onPressed: onTap,
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c)),
        ),
      );

  Widget _field(TextEditingController c, String hint, {bool obscure = false, bool ltr = false, Widget? suffix}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          height: 48,
          child: TextField(
            controller: c,
            obscureText: obscure,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: !ltr,
            textDirection: ltr ? TextDirection.ltr : null,
            style: const TextStyle(fontSize: 14, color: AsfarPalette.text),
            decoration: InputDecoration(
              hintText: hint, hintStyle: const TextStyle(color: AsfarPalette.muted, fontSize: 13),
              filled: true, fillColor: AsfarPalette.inset, suffixIcon: suffix,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AsfarPalette.border)),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AsfarPalette.border)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Theme.of(context).colorScheme.primary)),
            ),
          ),
        ),
      );
}

class _DialogAction<T> {
  final String label;
  final T value;
  final bool primary;
  const _DialogAction(this.label, this.value, {this.primary = false});
}

/// App-styled dialog (no platform default look).
class _AsfarDialog<T> extends StatelessWidget {
  const _AsfarDialog({required this.title, required this.body, required this.actions});
  final String title, body;
  final List<_DialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Dialog(
      backgroundColor: AsfarPalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: AsfarPalette.border)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Text(body, style: const TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
          const SizedBox(height: 16),
          for (final a in actions)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                height: 44,
                child: a.primary
                    ? FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: () => Navigator.pop(context, a.value),
                        child: Text(a.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)))
                    : OutlinedButton(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AsfarPalette.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: () => Navigator.pop(context, a.value),
                        child: Text(a.label, style: const TextStyle(color: AsfarPalette.text))),
              ),
            ),
        ]),
      ),
    );
  }
}
