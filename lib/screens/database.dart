import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../core/theme.dart';
import '../data/library_store.dart' show LibraryStore, ArchiveResult;
import '../data/sync_client.dart';
import '../data/library_texts.dart';
import '../data/web_backup.dart';
import 'pc_widgets.dart' show PcField, pcSheet;
import '../core/log.dart';

/// "قاعدة البيانات" page: full local backup, import (replace or merge), Dropbox link import.
/// Personal data lives in SharedPreferences. Cached source texts and secrets are not exported.
/// بادئات كاش المصادر (لم تعد تُحفظ في SharedPreferences بعد نقلها إلى ملفات
/// DiskCache؛ تبقى هنا احتياطًا حتى تُنقل المفاتيح القديمة).
const _cachePrefixes = ['asfar_quran_surahs', 'asfar_quran_hafs_', 'asfar_bible_', 'asfar_bolls_', 'asfar_qtafsir_', 'asfar_helloao_catalog'];
const _secretHints = ['api_key', 'apikey', 'token', 'secret', 'password', 'passwd'];
const _maxImportBytes = 100 * 1024 * 1024;

bool _isCache(String k) => _cachePrefixes.any(k.startsWith);
/// مفتاح الذكاء الاصطناعي الخام: يُستثنى من النسخ صراحةً (اسمه لا يطابق أي بادئة سرّية).
const _secretExact = {'asfar_ai_key_v1'};
bool _isSecret(String k) => _secretExact.contains(k) || _secretHints.any(k.toLowerCase().contains);


/// Sections the user can include in a backup / restore (the page's p101 dialog, without the
/// IndexedDB-only extras that do not exist on Android). Keys are the page's localStorage names.
class _Grp {
  final String id, label, detail;
  final List<String> keys;

  /// مفاتيح متغيّرة (مثل `asfar_rmarks_<section>_v1`) تُنسب للمجموعة ببادئتها.
  final List<String> prefixes;
  const _Grp(this.id, this.label, this.detail, this.keys, {this.prefixes = const []});
}

const _groups = [
  _Grp('notes', 'الملاحظات على الآيات', 'نصوص الملاحظات وتواريخها وتصنيفاتها وأنواعها', ['asfar_verse_notes_v1', 'asfar_verse_note_dates_v1', 'asfar_verse_note_topics_v1', 'asfar_verse_note_kinds_v1', 'asfar_notes_meta_v45', 'asfar_custom_note_topics_v1']),
  _Grp('hl', 'التظليل', 'تظليل الآيات وكلمات المقارنة', ['asfar_verse_highlights_v1', 'asfar_compare_word_highlights_v1']),
  _Grp('saved', 'المحفوظات', 'المقارنات والقوائم المحفوظة', ['asfar_saved_v1']),
  _Grp('compare', 'إعدادات المقارنة', 'حجم الخط وترتيب الترجمات وثيم التصدير', ['asfar_compare_font_size_v1', 'asfar_compare_export_theme_v1', 'asfar_compare_selected_order_v1', 'asfar_compare_version_order_v1']),
  _Grp('read', 'القراءة', 'مواضع القراءة وأحجام الخطوط وآخر قسم', ['asfar_read_font_size_v1', 'asfar_quran_font_size_v1', 'asfar_reading_positions_v1', 'asfar_last_reading_section_v1']),
  _Grp('ui', 'المظهر والخطوط', 'الثيم وحجم الخط وخطوط التقاليد والتفضيلات العامة', ['asfar_theme_mode', 'asfar_palette', 'asfar_ui_font_size_v1', 'asfar_tradition_fonts_v1', 'asfar_prefs_v1']),
  _Grp('profile', 'الملف الشخصي والصورة', 'الاسم والصورة الشخصية', ['asfar_cloud_profile_v1', 'asfar_profile_photo_v1']),
  _Grp('ai', 'العبد العبراني: المحادثات والتفضيلات', 'سجل البحث وتفضيلات النموذج والأدوات', ['asfar_ai_history_v1', 'asfar_ai_preferences', 'asfar_ai_model_profiles_v1', 'asfar_ai_tools_v1', 'asfar_ai_yt_channels_v1']),
  _Grp('par', 'المواضع المتوازية والمفاهيم والمراجعة', 'ما أضفته للتوازيات والمشاريع وبطاقات المراجعة', ['asfar_parallels_user_v1', 'asfar_concepts_user_v1', 'asfar_projects_v1', 'asfar_srs_v1']),
  _Grp('lex', 'ملاحظات المعاجم', 'ملاحظاتك على الألفاظ', ['asfar_lexical_notes_v1']),
  _Grp('packs', 'الإضافات (حزم التعليمات)', 'الحزم المثبتة وتعليماتها وحالة التفعيل', ['asfar_packs_v1']),
  _Grp('lib', 'المكتبة (القوائم)', 'الفيديوهات والاقتباسات وقوائم الكتب', ['asfar_videos_v1', 'asfar_quotes_v1', 'asfar_library_v1']),
  _Grp('nb', 'الدفتر والعلامات', 'صفحات النوتة ونسخها، علامات الكتب وقارئ PDF، آخر عنصر في المكتبة',
      ['asfar_notebook_sync_v1', 'asfar_notebook_backup_v1', 'asfar_library_last_v1'], prefixes: ['asfar_rmarks_']),
  _Grp('church', 'ملاحظات التقليد الكنسي القديمة', 'تعليقات قديمة تم ترحيلها', ['asfar_church_legacy_annotations_v1', 'asfar_church_migrated_annotations_v1']),
  _Grp('voice', 'الصوت وفقاعة النوتة', 'إعدادات القراءة الصوتية وفقاعتا النوتة والعبد', ['asfar_tts_v1', 'asfar_nb_bubble_v1', 'asfar_notebook_bubble41', 'asfar_assistant_bubble39']),
];
const _otherGrp = _Grp('other', 'إعدادات أخرى', 'أي بيانات أخرى للتطبيق غير مذكورة أعلاه', []);

final _sessionKeyRe = RegExp(r'^(asfar_cloud_account|asfar_account_workspaces|asfar_personal_owner|asfar_sync_meta|asfar_cloud_session)');
bool _allowedKey(String k) => k.startsWith('asfar_') && !_sessionKeyRe.hasMatch(k);
String _groupOf(String k) {
  for (final g in _groups) {
    if (g.keys.contains(k)) return g.id;
    if (g.prefixes.any(k.startsWith)) return g.id;
  }
  return _otherGrp.id;
}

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
        title: Text('حل تعارض المزامنة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        content: Text('عُدّل نفس العنصر على جهازين. اختر النسخة التي تُعتمد عند التعارض. بقية البيانات تُدمج دون فقد.', style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.text)),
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


  /// "اختر ما تريد تصديره / استعادته": returns the chosen section ids, or null when cancelled.
  Future<Set<String>?> _pick(bool export, Iterable<String> keys) async {
    final ks = keys.where(_allowedKey).toList();
    final counts = <String, int>{};
    for (final k in ks) { counts[_groupOf(k)] = (counts[_groupOf(k)] ?? 0) + 1; }
    final rows = [..._groups, _otherGrp].where((g) => (counts[g.id] ?? 0) > 0).toList();
    if (rows.isEmpty) { _say('لا توجد بيانات قابلة للاختيار.'); return null; }
    final sel = <String>{for (final g in rows) g.id};
    final acc = Theme.of(context).colorScheme.primary;
    String err = '';
    return showDialog<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => Dialog(
          backgroundColor: AsfarPalette.card,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(export ? 'اختر ما تريد تصديره' : 'اختر ما تريد استعادته من الملف', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 6),
              Text(
                export
                    ? 'ما لا تحدده لن يدخل ملف النسخة. مفاتيح API لا تُضمَّن أبدًا.'
                    : 'طريقة الاستيراد المختارة: ${mode == 'merge' ? 'إضافة إلى البيانات الحالية' : 'استبدال'}. ما لا تحدده يبقى كما هو في تطبيقك دون تغيير.',
                style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted),
              ),
              const SizedBox(height: 10),
              Row(children: [
                _Btn('تحديد الكل', AsfarPalette.inset, AsfarPalette.text, () => set(() => sel..clear()..addAll(rows.map((g) => g.id)))),
                const SizedBox(width: 8),
                _Btn('إلغاء التحديد', AsfarPalette.inset, AsfarPalette.text, () => set(() => sel.clear())),
              ]),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final g in rows)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => set(() { if (!sel.add(g.id)) sel.remove(g.id); err = ''; }),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: sel.contains(g.id) ? acc : AsfarPalette.border)),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                            width: 22, height: 22, margin: const EdgeInsets.only(top: 1),
                            decoration: BoxDecoration(color: sel.contains(g.id) ? acc : Colors.transparent, borderRadius: BorderRadius.circular(6), border: Border.all(color: sel.contains(g.id) ? acc : AsfarPalette.muted)),
                            child: sel.contains(g.id) ? Icon(Icons.check, size: 16, color: AsfarPalette.onAccent) : null,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Flexible(child: Text(g.label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                                  child: Text('${counts[g.id]} عنصر', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                                ),
                              ]),
                              const SizedBox(height: 2),
                              Text(g.detail, style: TextStyle(fontSize: 11.5, height: 1.5, color: AsfarPalette.muted)),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ),
              if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(err, style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)))),
              Row(children: [
                _Btn('متابعة', acc, AsfarPalette.onAccent, () {
                  if (sel.isEmpty) { set(() => err = 'اختر عنصرًا واحدًا على الأقل'); return; }
                  Navigator.pop(c, Set<String>.of(sel));
                }),
                const SizedBox(width: 8),
                _Btn('إلغاء', AsfarPalette.inset, AsfarPalette.text, () => Navigator.pop(c)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  void _say(String s) { if (mounted) setState(() => status = s); }

  Future<Map<String, dynamic>> _snapshot(SharedPreferences p) async {
    final data = <String, dynamic>{};
    for (final k in p.getKeys()) {
      if (_isCache(k) || _isSecret(k) || !_allowedKey(k)) continue;
      data[k] = p.get(k);
    }
    // مفاتيح النماذج تُصدَّر بلا حقل المفتاح: المفتاح يبقى على الجهاز، والنسخة
    // قد تُشارك، فلا يجوز أن تحمل مفتاح المستخدم.
    final aiCfg = data['asfar_ai_config_v2'];
    if (aiCfg is String) {
      final clean = _stripAiKeys(aiCfg);
      if (clean != null) data['asfar_ai_config_v2'] = clean;
    }
    return {
      'app': 'asfar-android',
      'version': 1,
      'at': DateTime.now().toUtc().toIso8601String(),
      'prefs': data,
      'files': await _filesSnapshot(),
    };
  }

  /// يزيل حقل key من نماذج العبد العبراني في نسخة JSON (وعند التصدير فقط).
  static String? _stripAiKeys(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return null;
      final out = Map<String, dynamic>.from(j);
      out.remove('key');
      final pr = out['profiles'];
      if (pr is List) {
        out['profiles'] = [
          for (final e in pr) if (e is Map) (Map<String, dynamic>.from(e)..remove('key')) else e
        ];
      }
      return jsonEncode(out);
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  /// ملفات بيانات المستخدم على الجهاز (تعليقات PDF لكل كتاب) داخل النسخة،
  /// لأنها ليست مفاتيح SharedPreferences فلا تدخلها تلقائيًا.
  static Future<Map<String, String>> _filesSnapshot() async {
    final out = <String, String>{};
    try {
      final dir = await getApplicationDocumentsDirectory();
      await for (final e in dir.list()) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        final pdf = name.startsWith('asfar_pdfmarks_') && name.endsWith('.json');
        // نصوص الاقتباسات ملف لا مفتاح، فتُحفظ مع الملفات وإلا ضاعت في الاسترجاع.
        if (!pdf && name != LibraryTexts.quoteTextsFileName) continue;
        try {
          out[name] = await e.readAsString();
        } catch (e) { quietCatch(e); }
      }
    } catch (e) { quietCatch(e); }
    return out;
  }

  /// كتابة الملفات المستعادة؛ تقبل فقط أسماء `asfar_pdfmarks_*.json` وملف
  /// نصوص الاقتباسات، حتى لا يُكتب أي مسار آخر من محتوى ملف خارجي.
  /// [groups] أقسام الاستيراد المختارة: ملف نصوص الاقتباسات يتبع قسم المكتبة.
  static Future<int> _writeFiles(Object? files, {Set<String>? groups}) async {
    if (files is! Map) return 0;
    var n = 0;
    var texts = false;
    try {
      final dir = await getApplicationDocumentsDirectory();
      for (final e in files.entries) {
        final name = '${e.key}';
        final v = e.value;
        if (v is! String) continue;
        if (name.contains('/')) continue;
        final pdf = name.startsWith('asfar_pdfmarks_') && name.endsWith('.json');
        final qt = name == LibraryTexts.quoteTextsFileName;
        if (!pdf && !qt) continue;
        if (qt && groups != null && !groups.contains('lib')) continue;
        try {
          await File('${dir.path}/$name').writeAsString(v);
          n++;
          if (qt) texts = true;
        } catch (e) { quietCatch(e); }
      }
    } catch (e) { quietCatch(e); }
    if (texts) LibraryTexts.forgetQuoteTextsCache();
    return n;
  }

  Future<File> _writeBackup(Map<String, dynamic> snap, String prefix) async {
    final dir = await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    final f = File('${dir.path}/$prefix$stamp.json');
    await f.writeAsString(jsonEncode(snap));
    await _pruneBackups(dir, prefix);
    return f;
  }

  /// يحتفظ بآخر [_keepBackups] نسخة داخلية فقط: النسخ القديمة كانت تتراكم بلا حد
  /// في مجلد المستندات (كل واحدة قد تبلغ ميجابايتات).
  static const int _keepBackups = 3;

  static Future<void> _pruneBackups(Directory dir, String prefix) async {
    try {
      final files = <File>[];
      await for (final e in dir.list()) {
        if (e is File && e.uri.pathSegments.last.startsWith(prefix) && e.path.endsWith('.json')) files.add(e);
      }
      if (files.length <= _keepBackups) return;
      files.sort((a, b) => a.path.compareTo(b.path)); // الاسم يحمل التوقيت
      final drop = files.length - _keepBackups;
      for (var i = 0; i < drop; i++) {
        try {
          await files[i].delete();
        } catch (e) { quietCatch(e); }
      }
    } catch (e) { quietCatch(e); }
  }

  Future<void> _export() async {
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      final snap = await _snapshot(p);
      final all = Map<String, dynamic>.from(snap['prefs'] as Map);
      final sel = await _pick(true, all.keys);
      if (sel == null) { if (mounted) setState(() => busy = false); return; }
      all.removeWhere((k, _) => !sel.contains(_groupOf(k)));
      snap['prefs'] = all;
      if (!sel.contains('nb')) snap.remove('files');
      snap['partial'] = true;
      final f = await _writeBackup(snap, 'asfar_backup_');
      // أولًا نافذة «حفظ باسم» النظامية (SAF) لتنزيل النسخة مباشرة حيث يشاء؛ إن لم تُدعم
      // على الجهاز نرجع إلى ورقة المشاركة. لا نسخ إلى الحافظة: نسخة بحجم ميجابايتات تسقط
      // ClipboardManager بنظام أندرويد (TransactionTooLargeException).
      String? target;
      var saveSupported = true;
      try {
        target = await FilePicker.platform.saveFile(
          dialogTitle: 'حفظ نسخة أسفار الاحتياطية',
          fileName: f.uri.pathSegments.last,
          bytes: await f.readAsBytes(),
        );
      } on PlatformException {
        saveSupported = false;
      } on UnimplementedError {
        saveSupported = false;
      }
      if (target != null) {
        _say('تم حفظ النسخة حيث اخترت. مفاتيح API غير مضمّنة.');
      } else if (saveSupported) {
        _say('أُلغي الحفظ؛ لم تُنشأ نسخة خارج التطبيق.');
      } else {
        await Share.shareXFiles([XFile(f.path)], subject: 'نسخة أسفار الاحتياطية');
        _say('تم إنشاء النسخة وفتح مشاركتها لحفظها حيث تشاء. مفاتيح API غير مضمّنة.');
      }
    } catch (e) {
      _say('تعذر إنشاء النسخة: $e');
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
    final sel = await _pick(false, wb.keys.keys);
    if (sel == null) return;
    final keys = Map<String, String>.of(wb.keys)..removeWhere((k, _) => !sel.contains(_groupOf(k)));
    if (!await _confirmImport(keys.length)) return;
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      if (mode == 'replace') {
        // نسخة أمان قبل أي كتابة. لا نحذف مفاتيح ليست في الملف: نسخة ويب قديمة
        // لا تعرف المفاتيح الجديدة (الدفتر وعلامات الكتب)، وحذفها كان يُفقدها.
        await _writeBackup(await _snapshot(p), 'asfar_auto_backup_');
      }
      final n = await WebBackup.apply(keys, replace: false);
      _say('استُوردت $n عنصرًا من نسخة الويب (الملاحظات والتظليل والمحفوظات والإعدادات). الاستبدال يستبدل القيم الموجودة في الملف فقط ولا يمس ما ليس فيه. الترجمات المنزّلة والتقليد الكنسي لا تُستورد من هذا الملف؛ نزّلها من التنزيلات. مفاتيح API لا تُستورد. أعد فتح التطبيق لتظهر البيانات.');
    } catch (e) {
      _say('تعذر الاستيراد: $e');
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
    Object? files;
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['app'] != 'asfar-android' || j['prefs'] is! Map) throw const FormatException();
      prefs = Map<String, dynamic>.from(j['prefs'] as Map);
      files = j['files'];
    } catch (_) {
      _say('الملف ليس نسخة أسفار صالحة. لم يتغير شيء.');
      return;
    }
    prefs.removeWhere((k, _) => _isCache(k) || _isSecret(k) || !_allowedKey(k));
    final sel = await _pick(false, prefs.keys);
    if (sel == null) return;
    prefs.removeWhere((k, _) => !sel.contains(_groupOf(k)));
    final ok = await _confirmImport(prefs.length);
    if (!ok) return;
    setState(() => busy = true);
    try {
      final p = await SharedPreferences.getInstance();
      if (mode == 'replace') {
        await _writeBackup(await _snapshot(p), 'asfar_auto_backup_');
        // Replace only the chosen sections; everything else stays as it is.
        for (final k in p.getKeys().toList()) {
          if (!_isCache(k) && !_isSecret(k) && _allowedKey(k) && sel.contains(_groupOf(k))) await p.remove(k);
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
      final nFiles = await _writeFiles(files, groups: sel);
      final extra = nFiles > 0 ? ' ومعها $nFiles ملف بيانات.' : '';
      _say((mode == 'replace'
              ? 'تم الاستبدال (${prefs.length} عنصرًا) بعد حفظ نسخة تلقائية على جهازك.'
              : 'تمت إضافة ${prefs.length} عنصرًا إلى بياناتك الحالية.') +
          extra +
          ' أعد فتح التطبيق لتظهر كل البيانات.');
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
      await _importBytes(res.bodyBytes, 'asfar_backup.json');
    } catch (e) {
      _say('تعذر تنزيل الملف من الرابط ($e). إذا منع Dropbox الاتصال، انسخ محتوى الملف والصقه هنا.');
      if (mounted) setState(() => busy = false);
    }
  }

  /// «استيراد ملف نسخة»: يفتح منتقي ملفات الجهاز (مثل input[type=file] في الموقع)؛
  /// إن ألغى المستخدم الاختيار وكان حقل اللصق ممتلئًا، يُستورد منه.
  Future<void> _importPasted() async {
    try {
      // أي امتداد: الاستيراد يعتمد كل صيغ الضغط وليس JSON فقط.
      // withData: false — تحميل الملف كاملًا في ذاكرة الإضافة كان يسقط التطبيق على بعض
      // الأجهزة؛ file_picker يخزن الملف مؤقتًا ونقرأه نحن من المسار بشكل غير متزامن.
      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: false);
      final f = (r != null && r.files.isNotEmpty) ? r.files.first : null;
      if (f != null && f.path != null) {
        final file = File(f.path!);
        final len = await file.length();
        if (len > _maxImportBytes) { _say('الملف أكبر من ١٠٠ ميجابايت.'); return; }
        await _importBytes(await file.readAsBytes(), f.name);
        return;
      }
      final bytes = f?.bytes;
      if (bytes != null && bytes.isNotEmpty) {
        if (bytes.length > _maxImportBytes) { _say('الملف أكبر من ١٠٠ ميجابايت.'); return; }
        await _importBytes(bytes, f!.name);
        return;
      }
    } on PlatformException catch (e) {
      _say('تعذر فتح منتقي الملفات (${e.code}). الصق محتوى الملف في الحقل بدلًا منه.');
      return;
    } catch (e) {
      _say('تعذر فتح الملف: $e');
      return;
    }
    // أُلغي الاختيار: استخدم الحقل أو الحافظة.
    final t = pasted.text.trim();
    if (t.isEmpty) {
      try {
        final c = await Clipboard.getData('text/plain');
        pasted.text = c?.text ?? '';
      } catch (e) { quietCatch(e); }
    }
    if (pasted.text.trim().isEmpty) { _say('اختر ملف نسخة أو الصق محتواه.'); return; }
    await _import(pasted.text.trim());
  }

  /// هل يبدو المحتوى نسخة أسفار (تطبيق أو ويب)؟
  static bool _looksLikeBackup(String raw) {
    if (WebBackup.parse(raw) != null) return true;
    try {
      final j = jsonDecode(raw);
      return j is Map && j['app'] == 'asfar-android' && j['prefs'] is Map;
    } catch (_) {
      return false;
    }
  }

  /// استيراد من بايتات ملف بأي صيغة: JSON صرف أو مضغوط (zip/tar/tgz/gz/7z/rar/cbz).
  /// يفك الضغط ويأخذ أول ملف داخله يبدو نسخة أسفار صالحة.
  Future<void> _importBytes(Uint8List bytes, String name) async {
    // JSON صرف؟
    try {
      final t = utf8.decode(bytes);
      if (_looksLikeBackup(t)) {
        await _import(t);
        return;
      }
    } catch (e) { quietCatch(e); }
    // أرشيف مضغوط؟ (كل الصيغ التي يدعمها قارئ المكتبة)
    try {
      final ArchiveResult a = await LibraryStore.readArchive(bytes, name, RegExp(r'.*'));
      final files = a.files.isNotEmpty
          ? a.files
          : [/* gz صرف لملف بلا امتداد */];
      final cands = [...files]..sort((x, y) {
          final xj = x.path.toLowerCase().endsWith('.json') ? 0 : 1;
          final yj = y.path.toLowerCase().endsWith('.json') ? 0 : 1;
          return xj - yj;
        });
      for (final f in cands) {
        final t = utf8.decode(f.bytes, allowMalformed: true);
        if (_looksLikeBackup(t)) {
          await _import(t);
          return;
        }
      }
      // gz صرف: جرّب الاسم بلا امتداد (readArchive يعيد الملف نفسه عندما لا يطابق accept)
      _say('الأرشيف لا يحتوي نسخة أسفار صالحة (ملف JSON بالصيغة المعروفة).');
    } catch (e) {
      _say('الملف ليس نسخة أسفار صالحة ولا أرشيفًا مدعومًا. المدعوم: JSON صرف أو zip أو tar أو tar.gz أو gz أو 7z أو rar.');
    }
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(msg, style: TextStyle(fontSize: 15, height: 1.7, color: AsfarPalette.text)),
            const SizedBox(height: 16),
            Row(children: [
              _Btn('استيراد', acc, AsfarPalette.onAccent, () => Navigator.pop(c, true)),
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
       Padding(
        padding: EdgeInsets.only(bottom: 14),
        child: Center(child: Text('قاعدة البيانات', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 22, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
      ),
      _Section(children: [
        Text('طريقة الاستيراد', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 10),
        PcField(mode == 'replace' ? 'استبدال قاعدة البيانات الحالية' : 'إضافة البيانات المستوردة إلى البيانات الحالية', () async {
          final v = await pcSheet<String>(context, [('استبدال قاعدة البيانات الحالية', 'replace'), ('إضافة البيانات المستوردة إلى البيانات الحالية', 'merge')]);
          if (v != null) setState(() => mode = v);
        }),
        const SizedBox(height: 10),
         Text(
          'الاستبدال يمسح بيانات أسفار المحلية قبل تطبيق النسخة، لكنه يحفظ أولًا نسخة احتياطية تلقائية على جهازك. الإضافة تدمج البيانات وتحتفظ بالموجود، وتُحدّث السجلات التي تحمل المفتاح نفسه.',
          style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted),
        ),
        const SizedBox(height: 14),
        Divider(color: AsfarPalette.border, height: 1),
        const SizedBox(height: 16),
        Text('استيراد من Dropbox', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        Text('رابط مشاركة ملف نسخة أسفار (.json)، بلا كلمة مرور أو طلب تسجيل دخول', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
        const SizedBox(height: 10),
        _Field(link, 'https://www.dropbox.com/scl/fi/…/backup.json?rlkey=…&dl=0', ltr: true),
        const SizedBox(height: 10),
        _Btn('استيراد النسخة من الرابط', AsfarPalette.inset, AsfarPalette.text, busy ? null : _importLink),
        const SizedBox(height: 8),
         Text('حتى ١٠٠ ميجابايت. تنزيل مباشر إلى جهازك؛ لا نخزن الملف في خادم أسفار. لا تشارك نسخة تحتوي على بيانات شخصية أو مفاتيح API برابط متاح للآخرين.',
            style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
      ]),
      _Section(children: [
        Text('قاعدة البيانات والنسخ الاحتياطي', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        Text('تصدير واستعادة الملاحظات والتظليل والمحفوظات والإعدادات المحلية.', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        const SizedBox(height: 12),
        _Btn('تنزيل نسخة احتياطية شاملة', acc, AsfarPalette.onAccent, busy ? null : _export, full: true),
        const SizedBox(height: 10),
        _Field(pasted, 'أو الصق محتوى ملف النسخة هنا، أو اتركه فارغًا لاستخدام الحافظة', ltr: true, lines: 3),
        const SizedBox(height: 10),
        _Btn('استيراد ملف نسخة', AsfarPalette.inset, AsfarPalette.text, busy ? null : _importPasted, full: true),
        const SizedBox(height: 12),
        Divider(color: AsfarPalette.border, height: 1),
        const SizedBox(height: 12),
        Text('مزامنة البيانات الشخصية', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        const SizedBox(height: 6),
        Text('تلقائية بعد تسجيل الدخول، وتشمل الملاحظات والتظليل والإعدادات والصورة، دون التنزيلات ومفاتيح API. تشفير على جهازك؛ حد المزامنة ١ ميجابايت للبيانات المشفرة. لا توجد رسوم، وقد تتوقف عند استهلاك الحصة المجانية.', style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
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
        style: TextStyle(fontSize: 13, color: AsfarPalette.text),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 12.5, color: AsfarPalette.muted),
          filled: true,
          fillColor: AsfarPalette.inset,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        ),
      );
}
