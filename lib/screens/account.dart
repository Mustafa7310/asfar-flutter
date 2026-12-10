import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';

import '../core/theme.dart';
import '../data/sync_client.dart';
import '../data/sync_crypto.dart' show SyncDecryptError;
import '../core/log.dart';

/// Account + sync screen. Pass the app's single [AsfarSync] instance.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key, required this.sync, this.onGuest, this.initialRegister = false, this.onOpenDrive});
  final AsfarSync sync;

  /// تفتح النموذج على «إنشاء حساب» بدل «تسجيل الدخول» (نافذة أول تشغيل).
  final bool initialRegister;
  /// "استخدام التطبيق كضيف": called after the guest choice (main returns to the home page).
  final VoidCallback? onGuest;

  /// فتح شاشة المزامنة عبر Google Drive (اختيارية).
  final VoidCallback? onOpenDrive;
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _name = TextEditingController(), _user = TextEditingController();
  final _pass = TextEditingController(), _pass2 = TextEditingController();
  bool _register = false, _busy = false, _showPass = false;
  String _status = '';
  bool _statusError = false;
  String _conn = '';
  bool _connError = false, _testing = false;
  Uint8List? _photo;
  StreamSubscription<SyncState>? _sub;

  AsfarSync get s => widget.sync;

  @override
  void initState() {
    super.initState();
    _register = widget.initialRegister;
    _loadPhoto();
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
        if (_user.text.trim().isEmpty) throw SyncException('أدخل اسم المستخدم.');
        if (_pass.text.length < 10) throw SyncException('كلمة المرور أقصر من ١٠ أحرف.');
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

  /// اختيار/تغيير الصورة الشخصية (تُحفظ كـ data URL في asfar_profile_photo_v1 مثل الموقع).
  Future<void> _pickPhoto() async {
    try {
      final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 256, maxHeight: 256);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) {
        setState(() { _status = 'الصورة أكبر من 2 ميغابايت.'; _statusError = true; });
        return;
      }
      final mime = f.name.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
      final p = await SharedPreferences.getInstance();
      await p.setString('asfar_profile_photo_v1', 'data:$mime;base64,${base64Encode(bytes)}');
      if (mounted) setState(() { _photo = bytes; _status = 'حُدّثت الصورة الشخصية.'; _statusError = false; });
    } catch (_) {
      if (mounted) setState(() { _status = 'تعذر اختيار الصورة.'; _statusError = true; });
    }
  }

  Future<void> _loadPhoto() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString('asfar_profile_photo_v1');
      if (v != null && v.startsWith('data:image/') && v.contains(',')) {
        final b = base64Decode(v.substring(v.indexOf(',') + 1));
        if (mounted) setState(() => _photo = b);
      }
    } catch (e) { quietCatch(e); }
  }

  /// اختبار الاتصال بالخادم: same texts as the page (cloud-conn-test).
  Future<void> _testConn() async {
    if (_testing) return;
    setState(() { _testing = true; _connError = false; _conn = 'جارٍ اختبار الاتصال بالخادم...'; });
    final t0 = DateTime.now();
    String msg;
    bool bad = true;
    try {
      final r = await http.get(Uri.parse('$kAsfarApiBase/v1/health'), headers: {'Cache-Control': 'no-store'}).timeout(const Duration(seconds: 12));
      final ms = DateTime.now().difference(t0).inMilliseconds;
      if (r.statusCode >= 200 && r.statusCode < 300) {
        msg = 'الاتصال يعمل ($ms ملّي ثانية). يمكنك تسجيل الدخول.';
        bad = false;
      } else if (r.statusCode == 403) {
        msg = 'وصلنا للخادم لكنه رفض عنوان هذا الجهاز. هذا إعداد في الخادم وليس خطأ في كلمة المرور.';
      } else {
        msg = 'الخادم ردّ برمز ${r.statusCode}. حاول لاحقًا.';
      }
    } on TimeoutException {
      msg = 'انتهت مهلة الاختبار. الشبكة بطيئة أو الخادم لا يردّ.';
    } on SocketException {
      msg = 'الجهاز غير متصل بالإنترنت.';
    } catch (_) {
      msg = 'تعذر الوصول للخادم.';
    }
    if (mounted) setState(() { _testing = false; _conn = msg; _connError = bad; });
  }

  Future<void> _guest() async {
    if (s.signedIn) await _run(s.logout);
    widget.onGuest?.call();
  }

  Widget _profileHead(String name, String? username) => Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Row(children: [
          GestureDetector(
            onTap: _pickPhoto,
            child: Container(
              width: 64, height: 64,
              decoration: BoxDecoration(color: AsfarPalette.accent, shape: BoxShape.circle),
              child: ClipOval(
                child: _photo != null
                    ? Image.memory(_photo!, width: 64, height: 64, fit: BoxFit.cover, gaplessPlayback: true)
                    : Icon(Icons.person_outline, size: 34, color: AsfarPalette.onAccent),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              if (username != null)
                Directionality(textDirection: TextDirection.ltr, child: Text('@$username', style: TextStyle(fontSize: 13, color: AsfarPalette.muted))),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 28), children: [
      _profileHead(s.signedIn ? s.account!.name : 'ضيف', s.signedIn ? s.account!.username : null),
      Text(s.signedIn ? 'حساب أسفار' : (_register ? 'إنشاء حساب جديد' : 'تسجيل الدخول'),
          style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      const SizedBox(height: 14),
      if (s.signedIn) ..._signedIn(accent) else ..._form(accent),
      if (_status.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(_status, style: TextStyle(fontSize: 12.5, height: 1.6, color: _statusError ? const Color(0xFFEF6B6B) : AsfarPalette.muted)),
        ),
      if (widget.onOpenDrive != null) ...[
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('المزامنة عبر Google Drive', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 6),
            Text('نسخة مشفّرة داخل حسابك على Google، بديل عن حساب أسفر. تعمل مع حساب أسفر أو بدونه.',
                style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 10),
            _outlined('فتح إعداد Google Drive', accent, _busy ? null : widget.onOpenDrive!),
          ]),
        ),
      ],
    ]);
  }

  List<Widget> _form(Color accent) => [
        if (_register) _field(_name, 'الاسم', label: 'الاسم'),
        _field(_user, '', label: 'اسم المستخدم (User name)', ltr: true),
        if (_register)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text('اختر اسمًا فريدًا من ٣ إلى ٣٠ حرفًا إنجليزيًا صغيرًا أو رقمًا أو _.', style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
          ),
        _field(_pass, '', label: 'كلمة المرور (١٠ أحرف على الأقل)', obscure: !_showPass, ltr: true, suffix: IconButton(
          tooltip: _showPass ? 'إخفاء كلمة المرور' : 'إظهار كلمة المرور',
          icon: Icon(_showPass ? Icons.visibility_off : Icons.visibility, size: 20, color: AsfarPalette.muted),
          onPressed: () => setState(() => _showPass = !_showPass),
        )),
        if (_register) _field(_pass2, '', label: 'تأكيد كلمة المرور', obscure: !_showPass, ltr: true),
        SizedBox(
          height: 46,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: AsfarPalette.onAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: _busy ? null : _submit,
            child: _busy
                ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AsfarPalette.onAccent))
                : Text(_register ? 'إنشاء الحساب' : 'دخول', style: TextStyle(fontWeight: FontWeight.w700, color: AsfarPalette.onAccent)),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 42,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(side: BorderSide(color: AsfarPalette.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: _testing ? null : _testConn,
            child: Text('اختبار الاتصال بالخادم', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
          ),
        ),
        if (_conn.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_conn, style: TextStyle(fontSize: 12, height: 1.6, color: _connError ? const Color(0xFFB91C1C) : AsfarPalette.muted)),
          ),
        const SizedBox(height: 12),
        if (!_register)
          Row(children: [
            Text('ليس لديك حساب؟ ', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
            GestureDetector(
              onTap: _busy ? null : () => setState(() { _register = true; _status = ''; _pass.clear(); _pass2.clear(); }),
              child: Text('إنشاء حساب جديد', style: TextStyle(fontSize: 12.5, color: accent, decoration: TextDecoration.underline, decorationColor: accent)),
            ),
          ])
        else ...[
          Row(children: [
            Text('لديك حساب بالفعل؟ ', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
            GestureDetector(
              onTap: _busy ? null : () => setState(() { _register = false; _status = ''; _pass.clear(); _pass2.clear(); }),
              child: Text('تسجيل الدخول', style: TextStyle(fontSize: 12.5, color: accent, decoration: TextDecoration.underline, decorationColor: accent)),
            ),
          ]),
          const SizedBox(height: 8),
          Text('احفظ اسم المستخدم وكلمة المرور، فلا يمكن استرجاع كلمة المرور عند فقدها.', style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
        ],
        const SizedBox(height: 14),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: GestureDetector(
            onTap: _busy ? null : _guest,
            child: IntrinsicWidth(child: Container(
              height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
              child: Text('استخدام التطبيق كضيف', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
            )),
          ),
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
          Text(a.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 4),
          Directionality(textDirection: TextDirection.ltr, child: Text('@${a.username}', style: TextStyle(fontSize: 13, color: AsfarPalette.muted))),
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
       Text('تُزامَن الملاحظات والنوتة والتظليل والمحفوظات وإعداد الفقاعة، مشفّرة بكلمة مرورك قبل أن تغادر الجهاز. الحد ١ ميجابايت، نصوص صغيرة فقط.',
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

  Widget _field(TextEditingController c, String hint, {String? label, bool obscure = false, bool ltr = false, Widget? suffix}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (label != null)
            Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(label, style: TextStyle(fontSize: 13.5, color: AsfarPalette.text))),
          SizedBox(
            height: 48,
            child: TextField(
              controller: c,
              obscureText: obscure,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: !ltr,
              textDirection: ltr ? TextDirection.ltr : null,
              style: TextStyle(fontSize: 14, color: AsfarPalette.text),
              decoration: InputDecoration(
                hintText: hint, hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13),
                filled: true, fillColor: AsfarPalette.inset, suffixIcon: suffix,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Theme.of(context).colorScheme.primary)),
              ),
            ),
          ),
        ]),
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
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Text(body, style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
          const SizedBox(height: 16),
          for (final a in actions)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SizedBox(
                height: 44,
                child: a.primary
                    ? FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: AsfarPalette.onAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: () => Navigator.pop(context, a.value),
                        child: Text(a.label, style: TextStyle(color: AsfarPalette.onAccent, fontWeight: FontWeight.w700)))
                    : OutlinedButton(
                        style: OutlinedButton.styleFrom(side: BorderSide(color: AsfarPalette.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: () => Navigator.pop(context, a.value),
                        child: Text(a.label, style: TextStyle(color: AsfarPalette.text))),
              ),
            ),
        ]),
      ),
    );
  }
}
