import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme.dart';
import '../data/sync_client.dart';
import '../data/web_backup.dart';
import 'pc_widgets.dart' show PcField, pcSheet;

/// "قاعدة البيانات" page: full local backup, import (replace or merge), Dropbox link import.
/// Personal data lives in SharedPreferences. Cached source texts and secrets are not exported.
const _cachePrefixes = ['asfar_quran_surahs', 'asfar_bible_cache', 'asfar_qtafsir_cache'];
const _secretHints = ['api_key', 'apikey', 'token', 'secret', 'password', 'passwd'];
const _maxImportBytes = 100 * 1024 * 1024;

bool _isCache(String k) => _cachePrefixes.any(k.startsWith);
bool _isSecret(String k) => _secretHints.any(k.toLowerCase().contains);

class DatabaseScreen extends StatefulWidget {
  final AsfarSync? sync;
  const DatabaseScreen({super.key, this.sync});
  @override
  State<DatabaseScreen> createState() => _DatabaseScreenState();
}

class _DatabaseScreenState extends State<DatabaseScreen> {
  String mode = 'merge'; // 'replace' | 'merge'
  String status = '';
  bool busy = false;
  SyncState? syncState;
  StreamSubscription<SyncState>? _sub;
  final link = TextEditingController();
  final pasted = TextEditingController();

  @override
  void initState() {
    super.initState();
    final s = widget.sync;
    if (s != null) {
      syncState = s.state;
      _sub = s.states.listen((st) { if (mounted) setState(() => syncState = st); });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    link.dispose();
    pasted.dispose();
    super.dispose();
  }

  Future<void> _syncNow() async {
    final s = widget.sync;
    if (s == null) return;
    setState(() => busy = true);
    try { await s.syncNow(); } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> _resolveSync() async {
    final s = widget.sync;
    if (s == null) return;
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: const Text('حل تعارض المزامنة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        content: const Text('عُدّل نفس العنصر على جهازين. اختر النسخة التي تُعتمد عند التعارض. بقية البيانات تُدمج دون فقد.', style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('احتفظ بما على هذا الجهاز')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('اعتمد نسخة الحساب')),
        ],
      ),
    );
    if (r != null) {
      setState(() => busy = true);
      try { await s.resolveConflicts(preferRemote: r); } finally { if (mounted) setState(() => busy = false); }
    }
  }

  void _say(String s) { if (mounted) setState(() => status = s); }

  Future<Map<String, dynamic>> _snapshot(SharedPreferences p) async {
    final data = <String, dynamic>{};
    for (final k in p.getKeys()) {
      if (_isCache(k) || _isSecret(k)) continue;
      data[k] = p.get(k);
    }
    return {'app': 'asfar-android', 'version': 1, 'at': DateTime.now().toUtc().toIso8601String(), 'prefs': data};
  }

  Future<File> _writeBackup(Map<String, dynamic> snap, String prefix) async {
    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    final f = File('${dir.path}/$prefix$stamp.json');
    await f.writeAsString(jsonEncode(snap));
    return f;
  }

  Future<void> _export() async {
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      final snap = await _snapshot(p);
      final f = await _writeBackup(snap, 'asfar_backup_');
      await Clipboard.setData(ClipboardData(text: jsonEncode(snap)));
      _say('تم حفظ النسخة في ${f.path} ونُسخ محتواها إلى الحافظة. مفاتيح API غير مضمّنة.');
    } catch (_) {
      _say('تعذر إنشاء النسخة.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _importWeb(WebBackupResult wb) async {
    if (wb.zip) {
      _say('هذا الملف مضغوط (zip). استخرج ملف JSON من داخله وأعد المحاولة.');
      return;
    }
    if (wb.keys.isEmpty) {
      _say('لا توجد بيانات شخصية قابلة للاستيراد في نسخة الويب هذه.');
      return;
    }
    if (!await _confirmImport(wb.keys.length)) return;
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      if (mode == 'replace') await _writeBackup(await _snapshot(p), 'asfar_auto_backup_');
      final n = await WebBackup.apply(wb.keys, replace: mode == 'replace');
      _say('استُوردت $n عنصرًا من نسخة الويب (الملاحظات والتظليل والمحفوظات والإعدادات). الترجمات المنزّلة والتقليد الكنسي والنوتة لا تُستورد من هذا الملف؛ نزّلها من التنزيلات. مفاتيح API لا تُستورد. أعد فتح التطبيق لتظهر البيانات.');
    } catch (_) {
      _say('تعذر الاستيراد.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _import(String raw) async {
    final wb = WebBackup.parse(raw);
    if (wb != null) {
      await _importWeb(wb);
      return;
    }
    Map<String, dynamic> prefs;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['app'] != 'asfar-android' || j['prefs'] is! Map) throw const FormatException();
      prefs = Map<String, dynamic>.from(j['prefs'] as Map);
    } catch (_) {
      _say('الملف ليس نسخة أسفار صالحة. لم يتغير شيء.');
      return;
    }
    prefs.removeWhere((k, _) => _isCache(k) || _isSecret(k));
    final ok = await _confirmImport(prefs.length);
    if (!ok) return;
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      if (mode == 'replace') {
        await _writeBackup(await _snapshot(p), 'asfar_auto_backup_');
        for (final k in p.getKeys().toList()) {
          if (!_isCache(k) && !_isSecret(k)) await p.remove(k);
        }
      }
      for (final e in prefs.entries) {
        final v = e.value;
        if (v is bool) { await p.setBool(e.key, v); }
        else if (v is int) { await p.setInt(e.key, v); }
        else if (v is double) { await p.setDouble(e.key, v); }
        else if (v is String) { await p.setString(e.key, v); }
        else if (v is List) { await p.setStringList(e.key, v.map((x) => x.toString()).toList()); }
      }
      _say(mode == 'replace'
          ? 'تم الاستبدال (${prefs.length} عنصرًا) بعد حفظ نسخة تلقائية على جهازك. أعد فتح التطبيق لتظهر كل البيانات.'
          : 'تمت إضافة ${prefs.length} عنصرًا إلى بياناتك الحالية. أعد فتح التطبيق لتظهر كل البيانات.');
    } catch (_) {
      _say('تعذر الاستيراد.');
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _importLink() async {
    var u = link.text.trim();
    final uri = Uri.tryParse(u);
    if (uri == null || !uri.hasScheme || !(uri.host.endsWith('dropbox.com') || uri.host.endsWith('dropboxusercontent.com'))) {
      _say('الصق رابط مشاركة Dropbox صالحًا.');
      return;
    }
    u = uri.replace(queryParameters: {...uri.queryParameters, 'dl': '1'}).toString();
    setState(() => busy = true);
    try {
      final res = await http.get(Uri.parse(u)).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      if (res.bodyBytes.length > _maxImportBytes) throw Exception('big');
      if (mounted) setState(() => busy = false);
      await _import(utf8.decode(res.bodyBytes));
    } catch (_) {
      _say('تعذر تنزيل الملف من الرابط. إذا منع Dropbox الاتصال، انسخ محتوى الملف والصقه هنا.');
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _importPasted() async {
    final t = pasted.text.trim();
    if (t.isEmpty) {
      final c = await Clipboard.getData('text/plain');
      pasted.text = c?.text ?? '';
    }
    if (pasted.text.trim().isEmpty) { _say('لا يوجد نص لاستيراده.'); return; }
    await _import(pasted.text.trim());
  }

  Future<bool> _confirmImport(int n) async {
    final acc = Theme.of(context).colorScheme.primary;
    final msg = mode == 'replace'
        ? 'سيُستبدل بيانات أسفار المحلية بـ $n عنصرًا، بعد حفظ نسخة تلقائية على جهازك. المتابعة؟'
        : 'سيُضاف $n عنصرًا إلى بياناتك الحالية، وتُحدَّث العناصر التي تحمل المفتاح نفسه. المتابعة؟';
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: AsfarPalette.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: AsfarPalette.border)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(msg, style: const TextStyle(fontSize: 15, height: 1.7, color: AsfarPalette.text)),
            const SizedBox(height: 16),
            Row(children: [
              _Btn('استيراد', acc, Colors.white, () => Navigator.pop(c, true)),
              const SizedBox(width: 8),
              _Btn('إلغاء', AsfarPalette.inset, AsfarPalette.text, () => Navigator.pop(c, false)),
            ]),
          ]),
        ),
      ),
    );
    return r == true;
  }

  @override
  Widget build(BuildContext context) {
    final acc = Theme.of(context).colorScheme.primary;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 24), children: [
      const Padding(
        padding: EdgeInsets.only(bottom: 14),
        child: Center(child: Text('قاعدة البيانات', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 22, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
      ),
      _Section(children: [
        const Text('طريقة الاستيراد', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 10),
        PcField(mode == 'replace' ? 'استبدال قاعدة البيانات الحالية' : 'إضافة البيانات المستوردة إلى البيانات الحالية', () async {
          final v = await pcSheet<String>(context, [('استبدال قاعدة البيانات الحالية', 'replace'), ('إضافة البيانات المستوردة إلى البيانات الحالية', 'merge')]);
          if (v != null) setState(() => mode = v);
        }),
        const SizedBox(height: 10),
        const Text(
          'الاستبدال يمسح بيانات أسفار المحلية قبل تطبيق النسخة، لكنه يحفظ أولًا نسخة احتياطية تلقائية على جهازك. الإضافة تدمج البيانات وتحتفظ بالموجود، وتُحدّث السجلات التي تحمل المفتاح نفسه.',
          style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted),
        ),
        const SizedBox(height: 14),
        const Divider(color: AsfarPalette.border, height: 1),
        const SizedBox(height: 16),
        const Text('استيراد من Dropbox', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        const Text('رابط مشاركة ملف نسخة أسفار (.json)، بلا كلمة مرور أو طلب تسجيل دخول', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
        const SizedBox(height: 10),
        _Field(link, 'https://www.dropbox.com/scl/fi/…/backup.json?rlkey=…&dl=0', ltr: true),
        const SizedBox(height: 10),
        _Btn('استيراد النسخة من الرابط', AsfarPalette.inset, AsfarPalette.text, busy ? null : _importLink),
        const SizedBox(height: 8),
        const Text('حتى ١٠٠ ميجابايت. تنزيل مباشر إلى جهازك؛ لا نخزن الملف في خادم أسفار. لا تشارك نسخة تحتوي على بيانات شخصية أو مفاتيح API برابط متاح للآخرين.',
            style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
      ]),
      _Section(children: [
        const Text('قاعدة البيانات والنسخ الاحتياطي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        const Text('تصدير واستعادة الملاحظات والتظليل والمحفوظات والإعدادات المحلية.', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        const SizedBox(height: 12),
        _Btn('تنزيل نسخة احتياطية شاملة', acc, Colors.white, busy ? null : _export, full: true),
        const SizedBox(height: 10),
        _Field(pasted, 'الصق محتوى ملف النسخة هنا، أو اتركه فارغًا لاستخدام الحافظة', ltr: true, lines: 3),
        const SizedBox(height: 10),
        _Btn('استيراد ملف نسخة', AsfarPalette.inset, AsfarPalette.text, busy ? null : _importPasted, full: true),
        const SizedBox(height: 12),
        const Divider(color: AsfarPalette.border, height: 1),
        const SizedBox(height: 12),
        const Text('مزامنة البيانات الشخصية', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        const Text('تلقائية بعد تسجيل الدخول، وتشمل الملاحظات والتظليل والإعدادات والصورة، دون التنزيلات ومفاتيح API. تشفير على جهازك؛ حد المزامنة ١ ميجابايت للبيانات المشفرة. لا توجد رسوم، وقد تتوقف عند استهلاك الحصة المجانية.', style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
        const SizedBox(height: 6),
        Text(
          syncState?.message ?? 'سجّل الدخول لمزامنة بياناتك الشخصية.',
          style: TextStyle(fontSize: 12.5, height: 1.7, color: syncState?.phase == SyncPhase.error ? Colors.red.shade400 : AsfarPalette.muted),
        ),
        if (widget.sync != null) ...[
          const SizedBox(height: 10),
          _Btn('مزامنة الآن / إعادة المحاولة', AsfarPalette.inset, AsfarPalette.text, busy || !(widget.sync!.signedIn) ? null : _syncNow, full: true),
          if (syncState?.phase == SyncPhase.conflicts) ...[
            const SizedBox(height: 10),
            _Btn('حل تعارض المزامنة', AsfarPalette.inset, AsfarPalette.text, busy ? null : _resolveSync, full: true),
          ],
        ],
        if (status.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(status, style: TextStyle(fontSize: 12.5, height: 1.7, color: acc)),
        ],
        if (busy) ...[
          const SizedBox(height: 12),
          ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(minHeight: 6, color: acc, backgroundColor: AsfarPalette.inset)),
        ],
      ]),
    ]);
  }
}

class _Section extends StatelessWidget {
  final List<Widget> children;
  const _Section({required this.children});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );
}

class _Btn extends StatelessWidget {
  final String t;
  final Color bg, fg;
  final VoidCallback? onTap;
  final bool full;
  const _Btn(this.t, this.bg, this.fg, this.onTap, {this.full = false});
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? .5 : 1,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 40,
            width: full ? double.infinity : null,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
          ),
        ),
      );
}

class _Field extends StatelessWidget {
  final TextEditingController c;
  final String hint;
  final bool ltr;
  final int lines;
  const _Field(this.c, this.hint, {this.ltr = false, this.lines = 1});
  @override
  Widget build(BuildContext context) => TextField(
        controller: c,
        minLines: lines,
        maxLines: lines,
        textDirection: ltr ? TextDirection.ltr : null,
        style: const TextStyle(fontSize: 13, color: AsfarPalette.text),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(fontSize: 12.5, color: AsfarPalette.muted),
          filled: true,
          fillColor: AsfarPalette.inset,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      );
}
