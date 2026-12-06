import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/account_sync.dart';
import '../core/at_insert.dart';
import '../core/bubbles.dart';
import '../core/light_menu.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import '../data/sync_merge.dart' show kNotebookKey;
import 'notebook_projects.dart';

/// Notebook notes (web النوتة) in the page's account-sync mirror format:
/// asfar_notebook_sync_v1 = { noteId: { title, mode: note|research, tags: [], author, pages: [html...],
/// created, updated (ISO-8601 UTC), ...other fields kept untouched } }.
/// Big embedded images are "asfar-img:" placeholders there; they stay inside pages that are not edited here.
class NotebookStore {
  static String nowIso() {
    final t = DateTime.now().toUtc();
    String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
    return '${p(t.year, 4)}-${p(t.month)}-${p(t.day)}T${p(t.hour)}:${p(t.minute)}:${p(t.second)}.${p(t.millisecond, 3)}Z';
  }

  static Future<Map<String, Map<String, dynamic>>> load() async {
    final sp = await SharedPreferences.getInstance();
    await sp.reload();
    final raw = sp.getString(kNotebookKey);
    if (raw == null) return {};
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return {};
      return {
        for (final e in j.entries)
          if (e.value is Map) '${e.key}': Map<String, dynamic>.from(e.value as Map)
      };
    } catch (_) {
      return {};
    }
  }

  static Future<void> save(Map<String, Map<String, dynamic>> m) async {
    (await SharedPreferences.getInstance()).setString(kNotebookKey, jsonEncode(m));
    Personal.bump();
    AccountSync.poke();
  }

  static String htmlToText(String h) {
    var s = h
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|h[1-6]|li|blockquote)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<hr\s*/?>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]*>'), '');
    s = s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
    return s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  static String textToHtml(String t) {
    String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    String fmt(String s) => esc(s)
        .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => '<b>${m[1]}</b>')
        .replaceAllMapped(RegExp(r'__(.+?)__'), (m) => '<i>${m[1]}</i>');
    final lines = t.split('\n');
    return lines.map((l) => l.trim().isEmpty ? '<p><br></p>' : '<p>${fmt(l)}</p>').join();
  }

  /// Editor view: like [htmlToText] but keeps bold and italic as ** and __ markers.
  static String htmlToEditText(String h) => htmlToText(h
      .replaceAllMapped(RegExp(r'<(b|strong)>(.*?)</\1>', caseSensitive: false), (m) => '**${m[2]}**')
      .replaceAllMapped(RegExp(r'<(i|em)>(.*?)</\1>', caseSensitive: false), (m) => '__${m[2]}__'));

  /// Plain-text view of a note, used for search and previews.
  static String bodyText(Map<String, dynamic> n) {
    final pages = n['pages'];
    if (pages is! List) return '';
    return AtInsert.displayText(pages.map((p) => htmlToText('$p')).where((s) => s.isNotEmpty).join('\n\n'));
  }
}

/// قسم النوتة بأربعة تبويبات كما في الموقع: نوتاتي / أبحاثي/مقالاتي / مهماتي،
/// مع تبويب رابع للمشاريع البحثية. الترتيب والتصفية من قوائم خفيفة تخرج من الزر.
class NotebookSection extends StatefulWidget {
  const NotebookSection({super.key});
  @override
  State<NotebookSection> createState() => _NotebookSectionState();
}

class _NotebookSectionState extends State<NotebookSection> {
  Map<String, Map<String, dynamic>> notes = {};
  String tab = 'note', sort = 'date-desc', filter = 'all';
  late final VoidCallback _reload;

  static const _empty = {
    'note': 'لا توجد ملاحظات هنا بعد.',
    'research': 'لا توجد أبحاث أو مقالات هنا بعد.',
    'task': 'لا توجد مهمات هنا بعد.',
  };

  @override
  void initState() {
    super.initState();
    _reload = _load;
    Personal.changed.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    Personal.changed.removeListener(_reload);
    super.dispose();
  }

  Future<void> _load() async {
    final m = await NotebookStore.load();
    if (mounted) setState(() => notes = m);
  }

  /// مهمة مكتملة = كل مهماتها الفرعية منجزة (تُرتَّب بعد غير المكتملة كما في الموقع).
  bool _complete(Map<String, dynamic> n) {
    final t = n['tasks'];
    return n['mode'] == 'task' && t is List && t.isNotEmpty && t.every((x) => x is Map && x['done'] == true);
  }

  List<String> get _tags => [
        ...{
          for (final n in notes.values)
            if ('${n['mode'] ?? 'note'}' == tab && n['tags'] is List) ...[for (final t in n['tags'] as List) '$t']
        }
      ];

  int _cmp(String a, String b) {
    final na = notes[a]!, nb = notes[b]!;
    final c = (_complete(na) ? 1 : 0) - (_complete(nb) ? 1 : 0);
    if (c != 0) return c;
    if (sort == 'title') return '${na['title'] ?? ''}'.compareTo('${nb['title'] ?? ''}');
    final ua = '${na['updated'] ?? ''}', ub = '${nb['updated'] ?? ''}';
    return sort == 'date-asc' ? ua.compareTo(ub) : ub.compareTo(ua);
  }

  Color _col(Map<String, dynamic> n) {
    final m = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch('${n['color'] ?? ''}');
    return m == null ? const Color(0xFF6876CD) : Color(int.parse('FF${m.group(1)}', radix: 16));
  }

  String _fmtDate(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    return dt == null ? '' : '${Personal.arNum(dt.day)}/${Personal.arNum(dt.month)}/${Personal.arNum(dt.year)}';
  }

  Future<void> _edit(String? id, [String mode = 'note']) async {
    final all = await NotebookStore.load();
    if (!mounted) return;
    final res = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: NotebookEditor(id: id, note: id == null ? null : all[id], initialMode: mode),
      ),
    ));
    if (res == true) _load();
  }

  Future<void> _addMenu(BuildContext anchor) async {
    final v = await showLightMenu<String>(anchor, [('ملاحظة', 'note'), ('بحث/مقال', 'research'), ('مهمة', 'task')]);
    if (v == null) return;
    if (v == 'task') {
      await _taskForm();
    } else {
      await _edit(null, v);
    }
  }

  /// إعدادات النوتة كما في الموقع: استرداد بحث JSON + مفتاح الفقاعة العائمة الموحّد.
  Future<void> _settings() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: AsfarPalette.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: AsfarPalette.border)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('إعدادات النوتة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 12),
              _pillBtn('استرداد بحث JSON', () {
                Navigator.pop(ctx);
                _restoreJson();
              }, accent: true),
              const SizedBox(height: 6),
              Text('يُضاف البحث المسترد إلى أبحاثي/مقالاتي بوسم مُشارك، للقراءة فقط.', style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted)),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: Text('فقاعة النوتة العائمة', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                const BubbleSwitch(),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  /// يطابق تحقق الموقع: مخطط asfar-note نسخة ١ بوضع note/research/task وصفحات
  /// نصية غير فارغة ووسوم نصية، ثم يُفرض وضع «بحث» و«مُشارك» ومعرّف جديد.
  Map<String, dynamic> _validateNote(Map<String, dynamic> note) {
    final pages = note['pages'];
    final tags = note['tags'];
    final ok = note['schema'] == 'asfar-note' &&
        note['version'] == 1 &&
        ['note', 'research', 'task'].contains(note['mode']) &&
        pages is List &&
        pages.isNotEmpty &&
        pages.every((p) => p is String) &&
        note['title'] is String &&
        tags is List &&
        tags.every((t) => t is String);
    if (!ok) throw const FormatException('ملف المفكرة غير صالح أو نسخته غير مدعومة.');
    final now = NotebookStore.nowIso();
    return {
      ...note,
      'title': note['title'],
      'color': RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch('${note['color'] ?? ''}') ? note['color'] : '#6876cd',
      'shared': note['shared'] == true,
      'paged': note['paged'] == null ? note['mode'] == 'research' : note['paged'] == true,
      'numbers': note['numbers'] != false,
      'tasks': [
        for (final t in (note['tasks'] is List ? note['tasks'] as List : const []))
          if (t is Map && t['title'] is String)
            {'id': t['id'] is String ? t['id'] : 't${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}', 'title': t['title'], 'done': t['done'] == true}
      ],
      'author': '${note['author'] ?? ''}',
      'authorPlace': ['above', 'below', 'end'].contains(note['authorPlace']) ? note['authorPlace'] : 'below',
      'created': DateTime.tryParse('${note['created'] ?? ''}') == null ? now : note['created'],
      'updated': now,
    };
  }

  Future<void> _restoreJson() async {
    try {
      final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
      final f = res == null || res.files.isEmpty ? null : res.files.first;
      final bytes = f?.bytes;
      if (bytes == null) return;
      final j = jsonDecode(utf8.decode(bytes));
      if (j is! Map) throw const FormatException('bad');
      final note = _validateNote(Map<String, dynamic>.from(j));
      final id = 'nb_${DateTime.now().millisecondsSinceEpoch}';
      note['id'] = id;
      note['mode'] = 'research';
      note['shared'] = true;
      final all = await NotebookStore.load();
      all[id] = note;
      await NotebookStore.save(all);
      if (!mounted) return;
      setState(() {
        tab = 'research';
        filter = 'all';
      });
      _load();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم استرداد البحث للقراءة فقط بوسم مُشارك.')));
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message.isEmpty || e.message == 'bad' ? 'ملف المفكرة غير صالح أو نسخته غير مدعومة.' : e.message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ملف المفكرة غير صالح أو نسخته غير مدعومة.')));
    }
  }

  /// نموذج المهمة كما في الموقع: عنوان رئيسي + مهمات فرعية متعددة + ملاحظات بسيطة.
  Future<void> _taskForm() async {
    final title = TextEditingController(), notesC = TextEditingController();
    final subs = <TextEditingController>[];
    InputDecoration dec(String hint) => InputDecoration(
          hintText: hint, hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13),
          filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.all(12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => Directionality(
          textDirection: TextDirection.rtl,
          child: Dialog(
            backgroundColor: AsfarPalette.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: AsfarPalette.border)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('إضافة مهمة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                  const SizedBox(height: 10),
                  TextField(controller: title, autofocus: true, style: TextStyle(color: AsfarPalette.text), decoration: dec('العنوان الرئيسي')),
                  const SizedBox(height: 8),
                  for (var i = 0; i < subs.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: TextField(controller: subs[i], style: TextStyle(color: AsfarPalette.text), decoration: dec('عنوان فرعي ${Personal.arNum(i + 1)}')),
                    ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(onPressed: () => setD(() => subs.add(TextEditingController())), child: const Text('مهمات متعددة ＋')),
                  ),
                  TextField(controller: notesC, minLines: 3, maxLines: 6, style: TextStyle(color: AsfarPalette.text, height: 1.6), decoration: dec('ملاحظات بسيطة')),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: _pillBtn('حفظ المهمة', () => Navigator.pop(ctx, true), accent: true)),
                    const SizedBox(width: 8),
                    Expanded(child: _pillBtn('إلغاء', () => Navigator.pop(ctx, false))),
                  ]),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    final sub = [for (final c in subs) c.text.trim()].where((s) => s.isNotEmpty).toList();
    final taskTitles = sub.isNotEmpty ? sub : [title.text.trim()];
    final now = NotebookStore.nowIso();
    final id = 'nb_${DateTime.now().millisecondsSinceEpoch}';
    final all = await NotebookStore.load();
    all[id] = {
      'schema': 'asfar-note', 'version': 1, 'id': id, 'mode': 'task',
      'title': title.text.trim(), 'tags': <String>[], 'color': '#4b9c7b', 'author': '',
      'created': now, 'updated': now, 'paged': false, 'numbers': true, 'shared': false, 'authorPlace': 'below',
      'pages': [NotebookStore.textToHtml(notesC.text.trim())],
      'tasks': [
        for (var i = 0; i < taskTitles.length; i++)
          {'id': 't${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$i', 'title': taskTitles[i], 'done': false}
      ],
    };
    await NotebookStore.save(all);
    setState(() => tab = 'task');
    _load();
  }

  Future<void> _toggle(String id, int ti, bool v) async {
    final all = await NotebookStore.load();
    final n = all[id];
    if (n == null) return;
    final tasks = n['tasks'];
    if (tasks is! List || ti >= tasks.length || tasks[ti] is! Map) return;
    (tasks[ti] as Map)['done'] = v;
    n['updated'] = NotebookStore.nowIso();
    await NotebookStore.save(all);
    _load();
  }

  Future<void> _deleteNote(String id) async {
    final yes = await _confirmDlg(context, 'حذف البطاقة؟', 'سيتم حذفها من هذه المساحة. لا يمكن التراجع عن الحذف.');
    if (!yes) return;
    final all = await NotebookStore.load();
    all.remove(id);
    await NotebookStore.save(all);
    _load();
  }

  Widget _pillBtn(String t, VoidCallback? f, {bool accent = false}) => GestureDetector(
        onTap: f,
        child: Container(
          height: 36, alignment: Alignment.center,
          decoration: BoxDecoration(color: accent ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: accent ? null : Border.all(color: AsfarPalette.border)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: accent ? AsfarPalette.onAccent : AsfarPalette.text)),
        ),
      );

  Widget _hdBtn(String t) => IntrinsicWidth(child: Container(
        height: 40, padding: const EdgeInsets.symmetric(horizontal: 10), alignment: Alignment.center,
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      ));

  Widget _badge(String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(8)),
        child: Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
      );

  Widget _foot(Map<String, dynamic> n) {
    final tags = n['tags'] is List ? [for (final t in n['tags'] as List) '$t'] : <String>[];
    final date = _fmtDate('${n['updated'] ?? ''}');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(child: Text(tags.join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted))),
        Text(date, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
      ]),
    );
  }

  Widget _taskCard(String id, Map<String, dynamic> n) {
    final tasks = [for (final t in (n['tasks'] is List ? n['tasks'] as List : const [])) if (t is Map) Map<String, dynamic>.from(t)];
    final preview = NotebookStore.bodyText(n);
    final done = _complete(n);
    return Opacity(
      opacity: done ? .6 : 1,
      child: Container(
        width: double.infinity, margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: _col(n), width: 1.6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Row(children: [
                Flexible(child: Text('${n['title'] ?? ''}'.isEmpty ? 'بدون عنوان' : '${n['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                if (n['shared'] == true) ...[const SizedBox(width: 6), _badge('مُشارك')],
              ]),
            ),
            GestureDetector(
              onTap: () => _deleteNote(id),
              child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.delete_outline, size: 19, color: AsfarPalette.muted)),
            ),
          ]),
          const SizedBox(height: 4),
          for (var i = 0; i < tasks.length; i++)
            GestureDetector(
              onTap: () => _toggle(id, i, tasks[i]['done'] != true),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Container(
                    width: 20, height: 20,
                    decoration: BoxDecoration(
                      color: tasks[i]['done'] == true ? const Color(0xFF4B9C7B) : AsfarPalette.inset,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: tasks[i]['done'] == true ? const Color(0xFF4B9C7B) : AsfarPalette.border),
                    ),
                    child: tasks[i]['done'] == true ? const Icon(Icons.check, size: 14, color: Colors.white) : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('${tasks[i]['title'] ?? ''}',
                        style: TextStyle(fontSize: 13.5, color: AsfarPalette.text, decoration: tasks[i]['done'] == true ? TextDecoration.lineThrough : null, decorationColor: AsfarPalette.muted)),
                  ),
                ]),
              ),
            ),
          if (preview.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(preview.length > 150 ? '${preview.substring(0, 150)}…' : preview, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.muted)),
            ),
          _foot(n),
        ]),
      ),
    );
  }

  Widget _noteCard(String id, Map<String, dynamic> n) {
    final preview = NotebookStore.bodyText(n).trim();
    return GestureDetector(
      onTap: () => _edit(id),
      child: Container(
        width: double.infinity, margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: _col(n), width: 1.6)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text('${n['title'] ?? ''}'.isEmpty ? 'بدون عنوان' : '${n['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
            if (n['shared'] == true) ...[const SizedBox(width: 6), _badge('مُشارك')],
          ]),
          const SizedBox(height: 4),
          Text(preview.isEmpty ? 'لا يوجد نص' : (preview.length > 145 ? '${preview.substring(0, 145)}…' : preview),
              maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.muted)),
          _foot(n),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ids = notes.keys.where((id) {
      final n = notes[id]!;
      if ('${n['mode'] ?? 'note'}' != tab) return false;
      if (filter != 'all' && !(n['tags'] is List && (n['tags'] as List).contains(filter))) return false;
      return true;
    }).toList()
      ..sort(_cmp);
    final onProjects = tab == 'projects';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 22),
      Row(children: [
        Expanded(child: Text('النوتة', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
        GestureDetector(
          onTap: _settings,
          child: Container(
            height: 40, width: 40, alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
            child: Icon(Icons.settings_outlined, size: 19, color: AsfarPalette.text),
          ),
        ),
        if (!onProjects) ...[
          Builder(
            builder: (btnCtx) => GestureDetector(
              onTap: () async {
                final v = await showLightMenu<String>(btnCtx, [('الأحدث أولًا', 'date-desc'), ('الأقدم أولًا', 'date-asc'), ('العنوان', 'title')], selected: sort);
                if (v != null) setState(() => sort = v);
              },
              child: _hdBtn('الترتيب'),
            ),
          ),
          const SizedBox(width: 6),
          Builder(
            builder: (btnCtx) => GestureDetector(
              onTap: () async {
                final v = await showLightMenu<String>(btnCtx, [('كل التصنيفات', 'all'), for (final t in _tags) (t, t)], selected: filter);
                if (v != null) setState(() => filter = v);
              },
              child: _hdBtn('التصفية'),
            ),
          ),
          const SizedBox(width: 6),
          Builder(
            builder: (btnCtx) => GestureDetector(
              onTap: () => _addMenu(btnCtx),
              child: Container(
                height: 40, width: 40, alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                child: Text('+', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AsfarPalette.onAccent, height: 1)),
              ),
            ),
          ),
        ],
      ]),
      const SizedBox(height: 12),
      SizedBox(
        height: 38,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final (k, t) in [('note', 'نوتاتي'), ('research', 'أبحاثي/مقالاتي'), ('task', 'مهماتي'), ('projects', 'المشاريع البحثية')]) ...[
            GestureDetector(
              onTap: () => setState(() {
                tab = k;
                filter = 'all';
              }),
              child: IntrinsicWidth(child: Container(
                height: 38, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                decoration: BoxDecoration(color: tab == k ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: tab == k ? AsfarPalette.accent : AsfarPalette.border)),
                child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tab == k ? AsfarPalette.accentText : AsfarPalette.muted)),
              )),
            ),
            if (k != 'projects') const SizedBox(width: 8),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      if (onProjects) const ProjectsTab(),
      if (!onProjects) ...[
        if (ids.isEmpty) Text(_empty[tab] ?? '', style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
        for (final id in ids) notes[id]!['mode'] == 'task' ? _taskCard(id, notes[id]!) : _noteCard(id, notes[id]!),
      ],
    ]);
  }
}

/// نافذة تأكيد موحدة (حذف).
Future<bool> _confirmDlg(BuildContext context, String title, String body) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: AsfarPalette.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: AsfarPalette.border)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            Text(body, style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => Navigator.pop(ctx, true),
                  child: Container(
                    height: 36, alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFD64545), borderRadius: BorderRadius.circular(12)),
                    child: const Text('حذف', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: () => Navigator.pop(ctx, false),
                  child: Container(
                    height: 36, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
                    child: Text('إلغاء', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      ),
    ),
  );
  return r == true;
}

class NotebookEditor extends StatefulWidget {
  final String? id;
  final Map<String, dynamic>? note;
  final String initialMode;
  const NotebookEditor({super.key, this.id, this.note, this.initialMode = 'note'});
  @override
  State<NotebookEditor> createState() => _NotebookEditorState();
}

class _NotebookEditorState extends State<NotebookEditor> {
  late final TextEditingController title, tags, author;
  late final List<TextEditingController> pages;
  TextEditingController? _active;

  void _wrap(String m) {
    final c = _active ?? pages.first;
    final sel = c.selection;
    if (!sel.isValid || sel.isCollapsed) return;
    final t = c.text;
    final inner = t.substring(sel.start, sel.end);
    final wrapped = inner.startsWith(m) && inner.endsWith(m) && inner.length >= m.length * 2 ? inner.substring(m.length, inner.length - m.length) : '$m$inner$m';
    c.value = TextEditingValue(text: t.replaceRange(sel.start, sel.end, wrapped), selection: TextSelection(baseOffset: sel.start, extentOffset: sel.start + wrapped.length));
  }
  late final List<String> origHtml;
  late String mode, color;

  static const _colors = ['#6876cd', '#4b9c7b', '#f97316', '#ef4444', '#eab308', '#22c55e', '#3b82f6', '#8b5cf6', '#ec4899'];

  @override
  void initState() {
    super.initState();
    final n = widget.note ?? {};
    title = TextEditingController(text: '${n['title'] ?? ''}');
    mode = widget.note == null ? (widget.initialMode == 'research' ? 'research' : 'note') : (n['mode'] == 'research' ? 'research' : 'note');
    color = RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch('${n['color'] ?? ''}') ? '${n['color']}' : '#6876cd';
    tags = TextEditingController(text: (n['tags'] is List ? (n['tags'] as List).join('، ') : ''));
    author = TextEditingController(text: '${n['author'] ?? ''}');
    final ps = n['pages'] is List && (n['pages'] as List).isNotEmpty ? [for (final p in n['pages'] as List) '$p'] : ['<p><br></p>'];
    origHtml = ps;
    pages = [for (final p in ps) TextEditingController(text: NotebookStore.htmlToEditText(p))];
  }

  Future<void> _save() async {
    final all = await NotebookStore.load();
    final id = widget.id ?? 'nb_${DateTime.now().millisecondsSinceEpoch}';
    final now = NotebookStore.nowIso();
    // Start from the stored note so fields this screen does not edit survive unchanged.
    final n = Map<String, dynamic>.from(all[id] ?? {
      'id': id, 'authorPlace': 'below', 'paged': mode == 'research', 'numbers': true, 'shared': false, 'created': now,
    });
    n['title'] = title.text;
    n['mode'] = mode;
    n['color'] = color;
    n['author'] = author.text.trim();
    n['tags'] = tags.text.split(RegExp(r'[,،]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    n['pages'] = [
      for (var i = 0; i < pages.length; i++)
        (i < origHtml.length && pages[i].text.trim() == NotebookStore.htmlToEditText(origHtml[i])) ? origHtml[i] : NotebookStore.textToHtml(pages[i].text.trim()),
    ];
    n['updated'] = now;
    all[id] = n;
    await NotebookStore.save(all);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final id = widget.id;
    if (id != null) {
      final all = await NotebookStore.load();
      all.remove(id);
      await NotebookStore.save(all);
    }
    if (mounted) Navigator.pop(context, true);
  }

  /// تنزيل البحث/المقال كملف ماركداون (العنوان ثم المؤلف ثم المتن).
  Future<void> _download() async {
    try {
      final md = StringBuffer('# ${title.text.trim()}\n\n');
      if (author.text.trim().isNotEmpty) md.writeln('المؤلف: ${author.text.trim()}\n');
      for (final c in pages) {
        md.writeln(c.text.trim());
        md.writeln();
      }
      final dir = await getTemporaryDirectory();
      final name = (title.text.trim().isEmpty ? 'بحث' : title.text.trim()).replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-');
      final f = File('${dir.path}/$name.md');
      await f.writeAsString(md.toString());
      await Share.shareXFiles([XFile(f.path, name: '$name.md')]);
    } catch (_) {}
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint, hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13),
        filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.all(12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AsfarPalette.bg,
        title: const Text('الكتابة', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 17)),
        actions: [
          if (mode == 'research') IconButton(onPressed: _download, icon: const Icon(Icons.download_outlined), tooltip: 'تنزيل'),
          if (widget.id != null) IconButton(onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          TextButton(onPressed: _save, child: const Text('حفظ')),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: title, style: TextStyle(color: AsfarPalette.text), decoration: _dec('عنوان الملاحظة أو البحث')),
        const SizedBox(height: 10),
        Row(children: [
          ChoiceChip(label: const Text('ملاحظة'), selected: mode == 'note', onSelected: (_) => setState(() => mode = 'note')),
          const SizedBox(width: 8),
          ChoiceChip(label: const Text('بحث / مقال'), selected: mode == 'research', onSelected: (_) => setState(() => mode = 'research')),
        ]),
        const SizedBox(height: 12),
        Text('لون الحواف', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in _colors)
            GestureDetector(
              onTap: () => setState(() => color = c),
              child: Container(
                width: 32, height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(int.parse('FF${c.substring(1)}', radix: 16)),
                  border: Border.all(color: color == c ? AsfarPalette.text : Colors.transparent, width: 3),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        if (mode == 'research') ...[
          TextField(controller: author, style: TextStyle(color: AsfarPalette.text), decoration: _dec('المؤلف — يظهر في صفحة البحث')),
          const SizedBox(height: 10),
        ],
        TextField(controller: tags, style: TextStyle(color: AsfarPalette.text), decoration: _dec('التصنيف — مثال: أفكار، دراسة')),
        const SizedBox(height: 10),
        Row(children: [
          for (final e in [('B', '**', 'عريض'), ('I', '__', 'مائل')])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Tooltip(
                message: e.$3,
                child: GestureDetector(
                  onTap: () => _wrap(e.$2),
                  child: Container(
                    width: 36, height: 36, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                    child: Text(e.$1, style: TextStyle(fontSize: 15, fontWeight: e.$1 == 'B' ? FontWeight.w900 : FontWeight.w500, fontStyle: e.$1 == 'I' ? FontStyle.italic : FontStyle.normal, color: AsfarPalette.text)),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        for (final c in pages) ...[
          Focus(onFocusChange: (f) { if (f) _active = c; }, child: AtInsertField(controller: c, maxLines: null, minLines: 6, style: TextStyle(color: AsfarPalette.text, height: 1.7), decoration: _dec('اكتب هنا — اكتب @ لإدراج شاهد أو مصدر'))),
          const SizedBox(height: 10),
        ],
        TextButton(
          onPressed: () => setState(() {
            pages.add(TextEditingController());
            origHtml.add('');
          }),
          child: const Text('+ صفحة'),
        ),
      ]),
    );
  }
}
