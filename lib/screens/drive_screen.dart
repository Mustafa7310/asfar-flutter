import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/drive_sync.dart';
import '../data/sync_client.dart' show SyncPhase, SyncState;

/// شاشة المزامنة الاختيارية عبر Google Drive.
/// تعرض الاتصال، حالة المزامنة، وطلب كلمة مرور التشفير عند أول مرة أو على جهاز جديد.
class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key, required this.drive, this.workerSignedIn = false});

  final DriveSync drive;

  /// حساب أسفر العادي مسجّل الدخول: تنبيه أن المزامنتين تعملان معًا.
  final bool workerSignedIn;

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> implements PassphrasePrompt {
  String _status = '';
  bool _err = false, _busy = false;
  StreamSubscription<SyncState>? _sub;

  DriveSync get d => widget.drive;

  @override
  void initState() {
    super.initState();
    _status = d.state.message;
    _err = d.state.phase == SyncPhase.error;
    _sub = d.states.listen((st) {
      if (!mounted) return;
      setState(() {
        _status = st.message;
        _err = st.phase == SyncPhase.error;
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() { _busy = true; _err = false; });
    try {
      await job();
    } catch (e) {
      if (mounted) setState(() { _status = '$e'; _err = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Future<String?> ask({required bool confirm, String? error}) async {
    if (!mounted) return null;
    return showDialog<String>(context: context, barrierDismissible: false, builder: (c) => _PassDialog(confirm: confirm, error: error));
  }

  Future<void> _resolve() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: AsfarPalette.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('حل تعارض المزامنة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 10),
            Text('عُدّل نفس العنصر على جهازين. اختر النسخة التي تُعتمد عند التعارض. بقية البيانات تُدمج دون فقد.',
                style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 16),
            _btn('احتفظ بما على هذا الجهاز', true, () => Navigator.pop(c, false)),
            const SizedBox(height: 8),
            _btn('اعتمد نسخة Drive', false, () => Navigator.pop(c, true)),
          ]),
        ),
      ),
    );
    if (r != null) await _run(() => d.resolveConflicts(preferRemote: r));
  }

  Widget _btn(String t, bool primary, VoidCallback? onTap) {
    final accent = Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: 44,
      child: primary
          ? FilledButton(
              style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: AsfarPalette.onAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: onTap,
              child: Text(t, style: TextStyle(color: AsfarPalette.onAccent, fontWeight: FontWeight.w700)))
          : OutlinedButton(
              style: OutlinedButton.styleFrom(side: BorderSide(color: AsfarPalette.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: onTap,
              child: Text(t, style: TextStyle(color: AsfarPalette.text))),
    );
  }

  Widget _card(List<Widget> children) => Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final conflicts = d.state.phase == SyncPhase.conflicts;
    return Scaffold(
      backgroundColor: AsfarPalette.bg,
      appBar: AppBar(title: const Text('المزامنة عبر Google Drive'), backgroundColor: AsfarPalette.bg, foregroundColor: AsfarPalette.text),
      body: ListView(padding: const EdgeInsets.fromLTRB(18, 16, 18, 28), children: [
        _card([
          Text('نسخة احتياطية في حسابك على Google', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 8),
          Text('تُحفظ نسخة مشفّرة داخل مساحة خاصة بالتطبيق في Drive (مجلد مخفي لا يظهر في ملفاتك ولا يستهلك مساحة ظاهرة). '
              'التشفير بكلمة مرور تختارها أنت، ولا تُحفظ على أي خادم. بدون كلمة المرور لا يمكن فتح النسخة، ولا يمكن استرجاعها إن نسيتها.',
              style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
        ]),
        if (widget.workerSignedIn)
          _card([
            Row(children: [
              Icon(Icons.info_outline, size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(child: Text('حساب أسفر مسجّل الدخول أيضًا', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
            ]),
            const SizedBox(height: 6),
            Text('ستعمل المزامنتان: حساب أسفر على خادمه، وDrive على حسابك. البيانات نفسها تُدمج في الجهاز، فلا تُفقد، '
                'لكن الأفضل اختيار واحدة. الفصل من شاشة الحساب لا يحذف بياناتك.',
                style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
          ]),
        if (!d.hasAccount)
          _btn(_busy ? 'جارٍ الاتصال…' : 'الاتصال بحساب Google', true, _busy ? null : () => _run(() => d.connect(this)))
        else ...[
          _card([
            Text('متصل', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
            const SizedBox(height: 4),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(d.account!.email, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            ),
          ]),
          _btn(_busy ? 'جارٍ المزامنة…' : 'مزامنة الآن', true, _busy ? null : () => _run(d.syncNow)),
          const SizedBox(height: 8),
          if (conflicts) ...[
            _btn('حل تعارض المزامنة', false, _busy ? null : _resolve),
            const SizedBox(height: 8),
          ],
          _btn('فصل Google Drive', false, _busy ? null : () => _run(d.disconnect)),
          const SizedBox(height: 10),
          Text('الفصل يوقف المزامنة فقط؛ بياناتك تبقى على الجهاز وعلى Drive كما هي.',
              style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted)),
        ],
        if (_status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(_status, style: TextStyle(fontSize: 12.5, height: 1.6, color: _err ? const Color(0xFFEF6B6B) : AsfarPalette.muted)),
          ),
      ]),
    );
  }
}

/// نافذة كلمة مرور التشفير: إنشاء (مرتين) أو إدخال.
class _PassDialog extends StatefulWidget {
  const _PassDialog({required this.confirm, this.error});
  final bool confirm;
  final String? error;
  @override
  State<_PassDialog> createState() => _PassDialogState();
}

class _PassDialogState extends State<_PassDialog> {
  final _a = TextEditingController(), _b = TextEditingController();
  bool _show = false;
  String? _err;

  @override
  void initState() {
    super.initState();
    _err = widget.error;
  }

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  void _ok() {
    final p = _a.text;
    if (p.length < 10) {
      setState(() => _err = 'كلمة المرور ١٠ أحرف على الأقل.');
      return;
    }
    if (widget.confirm && p != _b.text) {
      setState(() => _err = 'كلمتا المرور غير متطابقتين.');
      return;
    }
    Navigator.pop(context, p);
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(label, style: TextStyle(fontSize: 13.5, color: AsfarPalette.text))),
          SizedBox(
            height: 48,
            child: TextField(
              controller: c,
              obscureText: !_show,
              autocorrect: false,
              enableSuggestions: false,
              textDirection: TextDirection.ltr,
              style: TextStyle(fontSize: 14, color: AsfarPalette.text),
              decoration: InputDecoration(
                filled: true,
                fillColor: AsfarPalette.inset,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                suffixIcon: IconButton(
                  tooltip: _show ? 'إخفاء' : 'إظهار',
                  icon: Icon(_show ? Icons.visibility_off : Icons.visibility, size: 20, color: AsfarPalette.muted),
                  onPressed: () => setState(() => _show = !_show),
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: Theme.of(context).colorScheme.primary)),
              ),
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Dialog(
      backgroundColor: AsfarPalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.confirm ? 'كلمة مرور التشفير' : 'أدخل كلمة مرور النسخة',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Text(
            widget.confirm
                ? 'اختر كلمة مرور من ١٠ أحرف على الأقل. تُشفَّر بها نسخة Drive وحدها، ولا يمكن استرجاعها إن نسيتها.'
                : 'النسخة على Drive مشفّرة بكلمة مرور اخترتها سابقًا. أدخلها لفتحها على هذا الجهاز.',
            style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted),
          ),
          const SizedBox(height: 14),
          _field(_a, widget.confirm ? 'كلمة المرور' : 'كلمة المرور'),
          if (widget.confirm) _field(_b, 'تأكيد كلمة المرور'),
          if (_err != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_err!, style: TextStyle(fontSize: 12.5, height: 1.6, color: const Color(0xFFEF6B6B))),
            ),
          SizedBox(
            height: 44,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: AsfarPalette.onAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: _ok,
              child: Text(widget.confirm ? 'حفظ ومتابعة' : 'فتح النسخة', style: TextStyle(color: AsfarPalette.onAccent, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 44,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(side: BorderSide(color: AsfarPalette.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () => Navigator.pop(context, null),
              child: Text('إلغاء', style: TextStyle(color: AsfarPalette.text)),
            ),
          ),
        ]),
      ),
    );
  }
}
