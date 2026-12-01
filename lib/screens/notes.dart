import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/account_sync.dart';
import '../core/personal.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import 'notebook.dart';

Widget _btn(String t, VoidCallback f, {bool accent = false, double h = 40}) => GestureDetector(
      onTap: f,
      child: Container(
        height: h, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
        decoration: BoxDecoration(color: accent ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: accent ? Colors.white : AsfarPalette.text)),
      ),
    );

Future<String?> _ask(BuildContext context, String title, String hint, {bool multi = false}) async {
  final c = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: AsfarPalette.card,
      title: Text(title, style: const TextStyle(color: AsfarPalette.text, fontSize: 16)),
      content: TextField(controller: c, autofocus: true, maxLines: multi ? 5 : 1, style: const TextStyle(color: AsfarPalette.text), decoration: InputDecoration(hintText: hint)),
      actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')), TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ'))],
    ),
  );
  return (r == null || r.isEmpty) ? null : r;
}

/// Notes, stored in the web's 0.11.0 format so account sync carries them:
/// asfar_verse_notes_v1 {noteKey: text}, asfar_verse_note_dates_v1 {noteKey: epochMillis}.
/// Standalone notes made here use the page's own ad-hoc key shape (AI|0|millis|1),
/// the same one the page uses when saving an AI answer as a note.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});
  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  static const _legacyKey = 'asfar_notes_v1';
  List<Map<String, dynamic>> notes = []; // {key, text, at}
  String q = '';
  late final VoidCallback _reload;

  @override
  void initState() {
    super.initState();
    _reload = () => _load();
    Personal.changed.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    Personal.changed.removeListener(_reload);
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    // One-time migration from the pre-sync list store.
    final legacy = p.getString(_legacyKey);
    if (legacy != null) {
      try {
        final map = <String, String>{};
        final dates = <String, int>{};
        final rawNew = p.getString(Personal.notesKey);
        if (rawNew != null) map.addAll({for (final e in (jsonDecode(rawNew) as Map).entries) e.key as String: e.value as String});
        final rawDates = p.getString(Personal.noteDatesKey);
        if (rawDates != null) dates.addAll({for (final e in (jsonDecode(rawDates) as Map).entries) e.key as String: (e.value as num).toInt()});
        for (final x in jsonDecode(legacy) as List) {
          final m = Map<String, dynamic>.from(x);
          final at = DateTime.tryParse('${m['at']}')?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
          final key = 'AI|0|$at|1';
          map[key] = '${m['text']}';
          dates[key] = at;
        }
        await p.setString(Personal.notesKey, jsonEncode(map));
        await p.setString(Personal.noteDatesKey, jsonEncode(dates));
      } catch (_) {}
      await p.remove(_legacyKey);
    }
    final map = <String, String>{};
    final rawNew = p.getString(Personal.notesKey);
    if (rawNew != null) {
      try {
        map.addAll({for (final e in (jsonDecode(rawNew) as Map).entries) e.key as String: '${e.value}'});
      } catch (_) {}
    }
    final dates = <String, int>{};
    final rawDates = p.getString(Personal.noteDatesKey);
    if (rawDates != null) {
      try {
        dates.addAll({for (final e in (jsonDecode(rawDates) as Map).entries) e.key as String: (e.value as num).toInt()});
      } catch (_) {}
    }
    final list = [for (final e in map.entries) {'key': e.key, 'text': e.value, 'at': dates[e.key] ?? 0}];
    list.sort((a, b) => (b['at'] as int).compareTo(a['at'] as int));
    if (mounted) setState(() => notes = list);
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(Personal.notesKey, jsonEncode({for (final n in notes) n['key'] as String: n['text'] as String}));
    await p.setString(Personal.noteDatesKey, jsonEncode({for (final n in notes) n['key'] as String: n['at'] as int}));
    Reminders.setNotesCount(notes.length);
    Personal.bump();
    AccountSync.poke();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown = [for (final n in notes) if (q.isEmpty || n['text'].toString().contains(q)) n];
    return ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 20), children: [
      const Text('الملاحظات', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: TextField(
              onChanged: (v) => setState(() => q = v),
              style: const TextStyle(fontSize: 12, color: AsfarPalette.text),
              decoration: InputDecoration(
                hintText: 'بحث في الملاحظات', hintStyle: const TextStyle(color: AsfarPalette.muted, fontSize: 12),
                filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AsfarPalette.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AsfarPalette.border)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _btn('+ ملاحظة', () async {
          final t = await _ask(context, 'ملاحظة جديدة', 'اكتب ملاحظتك', multi: true);
          if (t != null) {
            final at = DateTime.now().millisecondsSinceEpoch;
            notes.insert(0, {'key': 'AI|0|$at|1', 'text': t, 'at': at});
            _save();
          }
        }, accent: true),
      ]),
      const SizedBox(height: 16),
      if (shown.isEmpty) const Text('لا توجد ملاحظات بعد.', style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
      for (final n in shown)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(n['text'], style: const TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.text))),
            GestureDetector(onTap: () { notes.remove(n); _save(); }, child: const Icon(Icons.close, size: 18, color: AsfarPalette.muted)),
          ]),
        ),
      const NotebookSection(),
    ]);
  }
}

/// Saved comparisons in folders and lists, in the web's asfar_saved_v1 shape
/// ({folders: [{id, name}], lists: [{id, folderId, name}], items: [...]}) so account
/// sync carries them. Items are saved from Compare (not built yet); the screen
/// manages the structure and lists what is there.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});
  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  Map<String, dynamic> d = {
    'folders': [
      {'id': 'f_default', 'name': 'مجلد رئيسي'}
    ],
    'lists': [
      {'id': 'l_default', 'folderId': 'f_default', 'name': 'مقارنات مهمة'}
    ],
    'items': <dynamic>[],
  };
  late final VoidCallback _reload;

  @override
  void initState() {
    super.initState();
    _reload = () => _load();
    Personal.changed.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    Personal.changed.removeListener(_reload);
    super.dispose();
  }

  Future<void> _load() async {
    final raw = (await SharedPreferences.getInstance()).getString(Personal.savedKey);
    if (raw == null || !mounted) return;
    try {
      var j = jsonDecode(raw);
      if (j is! Map) return;
      // Migration from the pre-sync shape (folders/lists were plain name strings).
      if (j['folders'] is List && (j['folders'] as List).every((f) => f is String)) {
        j = {
          'folders': [for (var i = 0; i < (j['folders'] as List).length; i++) {'id': i == 0 ? 'f_default' : 'f_$i', 'name': '${j['folders'][i]}'}],
          'lists': [for (var i = 0; i < ((j['lists'] as List?) ?? []).length; i++) {'id': i == 0 ? 'l_default' : 'l_$i', 'folderId': 'f_default', 'name': '${j['lists'][i]}'}],
          'items': j['items'] is List ? j['items'] : <dynamic>[],
        };
      }
      if (j['folders'] is! List || j['lists'] is! List) return;
      j['items'] = j['items'] is List ? j['items'] : <dynamic>[];
      setState(() => d = Map<String, dynamic>.from(j as Map));
    } catch (_) {}
  }

  Future<void> _save() async {
    (await SharedPreferences.getInstance()).setString(Personal.savedKey, jsonEncode(d));
    Personal.bump();
    AccountSync.poke();
    setState(() {});
  }

  String? _fid, _lid;

  Widget _card(List<Widget> c) => Container(
        margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(16), width: double.infinity,
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(24), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      );

  Widget _pick(String label, List<Map<String, dynamic>> opts, String? cur, ValueChanged<String> on, VoidCallback rename) => _card([
        Text(label, style: const TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: () async {
                final v = await showDialog<String>(
                  context: context,
                  builder: (d) => SimpleDialog(
                    backgroundColor: AsfarPalette.card,
                    children: [for (final o in opts) SimpleDialogOption(onPressed: () => Navigator.pop(d, '${o['id']}'), child: Text('${o['name']}', style: const TextStyle(fontSize: 14, color: AsfarPalette.text)))],
                  ),
                );
                if (v != null) on(v);
              },
              child: Container(
                height: 44, padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(child: Text('${opts.firstWhere((o) => o['id'] == cur, orElse: () => opts.first)['name']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                  const Icon(Icons.keyboard_arrow_down, size: 20, color: AsfarPalette.muted),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: rename,
            child: Container(
              width: 40, height: 40, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.edit_outlined, size: 18, color: AsfarPalette.text),
            ),
          ),
        ]),
      ]);

  @override
  Widget build(BuildContext context) {
    final folders = [for (final f in d['folders'] as List) Map<String, dynamic>.from(f as Map)];
    final allLists = [for (final l in d['lists'] as List) Map<String, dynamic>.from(l as Map)];
    if (folders.isEmpty) return const SizedBox();
    if (_fid == null || !folders.any((f) => f['id'] == _fid)) _fid = '${folders.first['id']}';
    final lists = allLists.where((l) => l['folderId'] == _fid).toList();
    if (lists.isNotEmpty && (_lid == null || !lists.any((l) => l['id'] == _lid))) _lid = '${lists.first['id']}';
    final items = [for (final x in d['items'] as List) if (x is! Map || x['listId'] == null || x['listId'] == _lid) x];
    final fi = folders.indexWhere((f) => f['id'] == _fid);
    final li = lists.indexWhere((l) => l['id'] == _lid);
    return ListView(padding: const EdgeInsets.fromLTRB(12, 14, 12, 20), children: [
      _card([
        const Text('المحفوظات — المقارنات المحفوظة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const SizedBox(height: 10),
        const Text('نظم مقارناتك في مجلدات وقوائم للوصول السريع', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
        const SizedBox(height: 14),
        Row(children: [
          _btn('مجلد جديد', () async {
            final n = await _ask(context, 'مجلد جديد', 'اسم المجلد');
            if (n != null) {
              (d['folders'] as List).add({'id': 'f_${DateTime.now().millisecondsSinceEpoch}', 'name': n});
              _save();
            }
          }, h: 44),
          const SizedBox(width: 8),
          _btn('قائمة جديدة', () async {
            final n = await _ask(context, 'قائمة جديدة', 'اسم القائمة');
            if (n != null) {
              (d['lists'] as List).add({'id': 'l_${DateTime.now().millisecondsSinceEpoch}', 'folderId': _fid, 'name': n});
              _save();
            }
          }, accent: true, h: 44),
        ]),
      ]),
      _pick('المجلد · ${Personal.arNum(fi + 1)}', folders, _fid, (v) => setState(() { _fid = v; _lid = null; }), () async {
        final n = await _ask(context, 'تغيير اسم المجلد', 'اسم المجلد');
        if (n != null) { (d['folders'] as List)[fi]['name'] = n; _save(); }
      }),
      if (lists.isNotEmpty)
        _pick('القائمة · ${Personal.arNum(li + 1)}', lists, _lid, (v) => setState(() => _lid = v), () async {
          final n = await _ask(context, 'تغيير اسم القائمة', 'اسم القائمة');
          if (n != null) {
            final idx = (d['lists'] as List).indexWhere((x) => (x as Map)['id'] == _lid);
            if (idx >= 0) { (d['lists'] as List)[idx]['name'] = n; _save(); }
          }
        }),
      _card([
        Text('المقارنات المحفوظة (${Personal.arNum(items.length)})', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const SizedBox(height: 14),
        if (items.isEmpty) const Text('لا توجد مقارنات محفوظة في هذه القائمة بعد.', style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
      ]),
    ]);
  }
}
