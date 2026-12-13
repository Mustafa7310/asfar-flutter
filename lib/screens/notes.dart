import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/account_sync.dart';
import '../core/at_insert.dart';
import '../core/personal.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../core/nav_target.dart';
import '../core/verse_marks.dart';
import '../core/witness.dart';
import '../data/refs.dart';
import 'lexical_card.dart';
import 'notebook.dart';
import '../core/log.dart';

Widget _btn(String t, VoidCallback f, {bool accent = false, double h = 40}) => GestureDetector(
      onTap: f,
      child: IntrinsicWidth(child: Container(
        height: h, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
        decoration: BoxDecoration(color: accent ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: accent ? AsfarPalette.onAccent : AsfarPalette.text)),
      )),
    );

Future<String?> _ask(BuildContext context, String title, String hint, {bool multi = false, String? initial}) async {
  final c = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      backgroundColor: AsfarPalette.card,
      title: Text(title, style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
      content: TextField(controller: c, autofocus: true, maxLines: multi ? 5 : 1, style: TextStyle(color: AsfarPalette.text), decoration: InputDecoration(hintText: hint)),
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
    final nt = NavTarget.notesTab; if (nt != null) { tab = nt; NavTarget.notesTab = null; }
    _reload = () => _load();
    Personal.changed.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    Personal.changed.removeListener(_reload);
    super.dispose();
  }

  /// A corrupt store must never take the page down: a bad record is skipped and the
  /// reason is shown on screen instead of a gray page.
  String? loadError;

  Future<void> _load() async {
    try {
      await _loadInner();
      loadError = null;
    } catch (e) {
      loadError = '$e';
      if (mounted) setState(() {});
    }
  }

  Future<void> _loadInner() async {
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
          try {
            final m = Map<String, dynamic>.from(x as Map);
            final at = DateTime.tryParse('${m['at']}')?.millisecondsSinceEpoch ?? DateTime.now().millisecondsSinceEpoch;
            final key = 'AI|0|$at|1';
            map[key] = '${m['text']}';
            dates[key] = at;
          } catch (e) { quietCatch(e); }
        }
        await p.setString(Personal.notesKey, jsonEncode(map));
        await p.setString(Personal.noteDatesKey, jsonEncode(dates));
      } catch (e) { quietCatch(e); }
      await p.remove(_legacyKey);
    }
    final map = <String, String>{};
    final rawNew = p.getString(Personal.notesKey);
    if (rawNew != null) {
      try {
        map.addAll({for (final e in (jsonDecode(rawNew) as Map).entries) e.key as String: '${e.value}'});
      } catch (e) { quietCatch(e); }
    }
    final dates = <String, int>{};
    final rawDates = p.getString(Personal.noteDatesKey);
    if (rawDates != null) {
      try {
        dates.addAll({for (final e in (jsonDecode(rawDates) as Map).entries) e.key as String: (e.value as num).toInt()});
      } catch (e) { quietCatch(e); }
    }
    // النوع الصريح dynamic ضروري: لو استُنتج Map<String, Object> تنكسر orElse في firstWhere وقت التشغيل.
    final list = [for (final e in map.entries) <String, dynamic>{'key': e.key, 'text': e.value, 'at': dates[e.key] ?? 0}];
    list.sort((a, b) => (b['at'] as int).compareTo(a['at'] as int));
    await _loadExtra();
    Reminders.setNotesCount(list.length);
    if (mounted) setState(() => notes = list);
  }


  // ---- parity state (web 0.11.0 notes page) ----
  int tab = NavTarget.notesTab ?? 1; // 0 = النوتة, 1 = ملاحظات القراءة
  int sortMode = 0; // 0 الأحدث إضافة, 1 الأقدم إضافة, 2 ترتيب الكتاب المقدس
  String fSource = '', fTestament = '', fBook = '', fTopic = '';
  bool sortOpen = false, filterOpen = false;
  Map<String, String> highlights = {}, topics = {};
  List<String> customTopics = [];
  Map<String, List<Map<String, dynamic>>> history = {}; // asfar_notes_meta_v45.history

  static const fixedTopics = [
    'الله وصفاته', 'الخلق والطبيعة', 'الملائكة والأرواح', 'الوحي والنبوة', 'العهود والمواثيق',
    'الشريعة والوصايا', 'العبادة والطقوس', 'الهيكل والمقدسات', 'الكهنوت والخدمة', 'الخطيئة والشر',
    'التوبة والخلاص', 'الإيمان والأعمال', 'المسيح والرسالة', 'الحكمة والأمثال', 'الأسرة والزواج',
    'المرأة ومكانتها', 'المجتمع والعدالة', 'الملوك والسلطة', 'الحرب والسلام', 'الموت والآخرة',
  ];

  Future<void> _loadExtra() async {
    final p = await SharedPreferences.getInstance();
    Map<String, String> sm(String? raw) {
      if (raw == null) return {};
      try {
        return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: '${e.value}'};
      } catch (_) {
        return {};
      }
    }

    highlights = sm(p.getString(Personal.highlightsKey));
    topics = sm(p.getString(Personal.noteTopicsKey));
    try {
      customTopics = [for (final x in jsonDecode(p.getString('asfar_custom_note_topics_v1') ?? '[]') as List) '$x'];
    } catch (_) {
      customTopics = [];
    }
    try {
      final meta = jsonDecode(p.getString('asfar_notes_meta_v45') ?? '{}') as Map;
      final h = <String, List<Map<String, dynamic>>>{};
      for (final e in ((meta['history'] ?? {}) as Map).entries) {
        try {
          h['${e.key}'] = [for (final x in (e.value as List)) Map<String, dynamic>.from(x as Map)];
        } catch (e) { quietCatch(e); }
      }
      history = h;
    } catch (_) {
      history = {};
    }
  }

  Future<void> _saveTopics() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(Personal.noteTopicsKey, jsonEncode(topics));
    await p.setString('asfar_custom_note_topics_v1', jsonEncode(customTopics));
    Personal.bump();
    AccountSync.poke();
  }

  Future<void> _rememberDeleted(String key, String text) async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> meta;
    try {
      meta = Map<String, dynamic>.from(jsonDecode(p.getString('asfar_notes_meta_v45') ?? '{}') as Map);
    } catch (_) {
      meta = {};
    }
    final h = <String, dynamic>{for (final e in ((meta['history'] ?? {}) as Map).entries) e.key as String: e.value};
    final list = [for (final x in (h[key] as List? ?? [])) Map<String, dynamic>.from(x as Map)];
    if (list.isEmpty || list.last['text'] != text) list.add({'text': text, 'at': DateTime.now().millisecondsSinceEpoch});
    h[key] = list.length > 8 ? list.sublist(list.length - 8) : list;
    meta['history'] = h;
    meta['drafts'] = meta['drafts'] ?? {};
    meta['topics'] = meta['topics'] ?? {};
    meta['groups'] = meta['groups'] ?? {};
    await p.setString('asfar_notes_meta_v45', jsonEncode(meta));
  }

  String _refOf(String key) {
    final pd = ParallelsData.instance;
    // ملاحظات التمييز: «<مفتاح الموضع>|highlight|<لون-أول كلمة>» — تُعرض بإحالة الموضع نفسه.
    var base = key;
    var hlSuffix = '';
    final hi = key.lastIndexOf('|highlight|');
    if (hi > 0) {
      base = key.substring(0, hi);
      hlSuffix = ' · تمييز';
    }
    final p = base.split('|');
    if (p.length == 4) {
      final v = p[0];
      if (v == 'quran') {
        final sn = int.tryParse(p[1]) ?? 0;
        final name = (sn >= 1 && sn <= 114) ? pd.surahs[sn - 1] : p[1];
        return 'القرآن الكريم · $name : ${Personal.arNum(int.tryParse(p[3]) ?? 0)}$hlSuffix';
      }
      if (v == 'jewish') return 'التقليد اليهودي · ${p[1]} · ${p[2]}$hlSuffix';
      if (v == 'church') return 'التقليد الكنسي · ${p[2]}$hlSuffix';
      if (v == 'qtafsir') {
        final sn = int.tryParse(p[1]) ?? 0;
        final name = (sn >= 1 && sn <= 114) ? pd.surahs[sn - 1] : p[1];
        return 'تفسير القرآن · $name : ${Personal.arNum(int.tryParse(p[2]) ?? 0)}$hlSuffix';
      }
      if (v == 'sunna') return 'السنة النبوية · ${p[1]} · ${Personal.arNum(int.tryParse(p[2]) ?? 0)}$hlSuffix';
      if (v == 'btafsir') {
        final b = int.tryParse(p[1]) ?? 0;
        final bn = (b >= 1 && b <= 66) ? pd.bookNames[b - 1] : p[1];
        return 'تفسير الكتاب · $bn ${Personal.arNum(int.tryParse(p[2]) ?? 0)} : ${Personal.arNum(int.tryParse(p[3]) ?? 0)}$hlSuffix';
      }
      final b = int.tryParse(p[1]) ?? 0;
      final bn = (b >= 1 && b <= 66) ? pd.bookNames[b - 1] : p[1];
      return '$bn ${Personal.arNum(int.tryParse(p[2]) ?? 0)} : ${Personal.arNum(int.tryParse(p[3]) ?? 0)}$hlSuffix';
    }
    if (p.length == 3 && p[0] == 'pdf') return '${p[1]} · صفحة ${Personal.arNum(int.tryParse(p[2]) ?? 0)}$hlSuffix';
    if (p.length == 3 && p[0] == 'AI') return 'العبد العبراني';
    return key;
  }

  String _sourceOf(String key) {
    final v = key.split('|').first;
    if (v == 'quran' || v == 'jewish' || v == 'church' || v == 'qtafsir' || v == 'btafsir' || v == 'sunna') return v;
    if (key.split('|').length == 4) return 'bible';
    return 'other';
  }

  List<Map<String, dynamic>> get _items {
    final keys = <String>{...notes.map((n) => n['key'] as String), ...highlights.keys};
    var list = [for (final k in keys) <String, dynamic>{
      'key': k,
      'text': notes.firstWhere((n) => n['key'] == k, orElse: () => <String, dynamic>{'text': ''})['text'],
      'at': notes.firstWhere((n) => n['key'] == k, orElse: () => <String, dynamic>{'at': 0})['at'],
    }];
    if (q.isNotEmpty) list = [for (final n in list) if ('${n['text']}'.contains(q) || _refOf(n['key'] as String).contains(q)) n];
    if (fSource.isNotEmpty) list = [for (final n in list) if (_sourceOf(n['key'] as String) == fSource) n];
    if (fTestament.isNotEmpty || fBook.isNotEmpty) {
      list = [for (final n in list) if (() {
            final p = (n['key'] as String).split('|');
            if (p.length != 4 || _sourceOf(n['key'] as String) != 'bible') return false;
            final b = int.tryParse(p[1]) ?? 0;
            if (fBook.isNotEmpty && '$b' != fBook) return false;
            if (fTestament == 'ot' && b > 39) return false;
            if (fTestament == 'nt' && b < 40) return false;
            return true;
          }()) n];
    }
    if (fTopic.isNotEmpty) list = [for (final n in list) if (topics[n['key']] == fTopic) n];
    int rank(Map<String, dynamic> n) {
      final p = (n['key'] as String).split('|');
      final src = _sourceOf(n['key'] as String);
      if (src == 'bible') return 1000000 * (int.tryParse(p[1]) ?? 0) + 1000 * (int.tryParse(p[2]) ?? 0) + (int.tryParse(p[3]) ?? 0);
      if (src == 'quran') return 100000000 + 1000 * (int.tryParse(p[1]) ?? 0) + (int.tryParse(p[3]) ?? 0);
      return 200000000;
    }

    if (sortMode == 0) {
      list.sort((a, b) => (b['at'] as int).compareTo(a['at'] as int));
    } else if (sortMode == 1) {
      list.sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));
    } else {
      list.sort((a, b) => rank(a).compareTo(rank(b)));
    }
    return list;
  }

  Future<void> _editEntry(Map<String, dynamic> n) async {
    final key = n['key'] as String;
    final ctl = TextEditingController(text: '${n['text']}');
    String? topic = topics[key];
    String? color = highlights[key];
    final saved = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text(_refOf(key), style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              AtInsertField(controller: ctl, maxLines: 4, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'الملاحظة — اكتب @ لإدراج شاهد أو مصدر')),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final token = await WitnessPicker.show(context);
                    if (token != null) {
                      final sel = ctl.selection;
                      final pos = sel.isValid ? sel.baseOffset : ctl.text.length;
                      AtInsert.commit(ctl, pos < 0 ? ctl.text.length : pos, token);
                    }
                  },
                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                  label: const Text('إضافة شاهد', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String?>(
                initialValue: topic,
                dropdownColor: AsfarPalette.card,
                decoration: const InputDecoration(hintText: 'التصنيف (اختياري)'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('بدون تصنيف')),
                  // A stored topic that is no longer in the lists must still be a valid item,
                  // otherwise the dropdown throws and the page goes gray.
                  for (final t in {...fixedTopics, ...customTopics, if (topic != null) topic!}) DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => ss(() => topic = v),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Text('تمييز:', style: TextStyle(fontSize: 13, color: AsfarPalette.text)),
                const SizedBox(width: 8),
                for (final c in VerseMarks.swatchOrder)
                  GestureDetector(
                    onTap: () => ss(() => color = color == c ? null : c),
                    child: Container(
                      width: 26, height: 26, margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: VerseMarks.swatchColors[c],
                        shape: BoxShape.circle,
                        border: color == c ? Border.all(color: AsfarPalette.text, width: 2) : null,
                      ),
                    ),
                  ),
              ]),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await _rememberDeleted(key, ctl.text.trim().isEmpty ? '${n['text']}' : ctl.text.trim());
                await VerseMarks.setNote(key, null);
                Navigator.pop(d, true);
              },
              child: const Text('حذف الملاحظة'),
            ),
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ الملاحظة')),
          ],
        );
      }),
    );
    if (saved == true) {
      final t = ctl.text.trim();
      if (t.isNotEmpty) await VerseMarks.setNote(key, t);
      if (color != highlights[key]) await VerseMarks.setHighlight(key, color);
      if (topic == null) {
        topics.remove(key);
      } else {
        topics[key] = topic!;
      }
      await _saveTopics();
      await _load();
    }
  }

  Future<void> _deletedDialog() async {
    final deleted = history.keys.where((k) => notes.every((n) => n['key'] != k)).toList();
    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('استعادة نوتة محذوفة', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
        content: SizedBox(
          width: double.maxFinite,
          child: deleted.isEmpty
              ? Text('لا توجد نوتات محذوفة في السجل.', style: TextStyle(color: AsfarPalette.muted))
              : ListView(shrinkWrap: true, children: [
                  for (final k in deleted)
                    if ((history[k] ?? const []).isNotEmpty)
                      ListTile(
                        title: Text(_refOf(k), style: TextStyle(color: AsfarPalette.text, fontSize: 14)),
                        subtitle: Text('${history[k]!.last['text']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: AsfarPalette.muted, fontSize: 12)),
                        onTap: () async {
                          await VerseMarks.setNote(k, '${history[k]!.last['text']}');
                          if (context.mounted) Navigator.pop(d);
                          await _load();
                        },
                      ),
                ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
      ),
    );
  }

  Future<void> _topicsDialog() async {
    await showDialog(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        final ctl = TextEditingController();
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('التصنيفات', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              for (final t in fixedTopics) ListTile(dense: true, title: Text(t, style: TextStyle(color: AsfarPalette.text, fontSize: 14))),
              for (final t in customTopics)
                ListTile(
                  dense: true,
                  title: Text(t, style: TextStyle(color: AsfarPalette.accentText, fontSize: 14)),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () async {
                      customTopics.remove(t);
                      await _saveTopics();
                      ss(() {});
                    },
                  ),
                ),
              Row(children: [
                Expanded(child: TextField(controller: ctl, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'تصنيف جديد'))),
                TextButton(
                  onPressed: () async {
                    final t = ctl.text.trim();
                    if (t.isNotEmpty && !fixedTopics.contains(t) && !customTopics.contains(t)) {
                      customTopics.add(t);
                      await _saveTopics();
                      ss(() {});
                    }
                  },
                  child: const Text('إضافة'),
                ),
              ]),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  Widget _popBtn(String t, bool open, VoidCallback f) => GestureDetector(
        onTap: f,
        child: IntrinsicWidth(child: Container(
          height: 34, padding: const EdgeInsets.symmetric(horizontal: 12), alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999), border: open ? Border.all(color: AsfarPalette.accent) : null),
          child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: open ? AsfarPalette.accentText : AsfarPalette.text)),
        )),
      );

  Widget _dropRow(String label, String value, List<(String, String)> options, void Function(String) set) => Row(children: [
        SizedBox(width: 64, child: Text(label, style: TextStyle(fontSize: 13, color: AsfarPalette.muted))),
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: value,
            dropdownColor: AsfarPalette.card,
            items: [for (final o in options) DropdownMenuItem(value: o.$1, child: Text(o.$2, style: TextStyle(fontSize: 14, color: AsfarPalette.text)))],
            onChanged: (v) => setState(() => set(v ?? '')),
          ),
        ),
      ]);

  // ---- تصدير واستعادة (the site's notes46 export menu) ----

  Future<void> _shareText(String name, String content) async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name');
      await f.writeAsString(content);
      await Share.shareXFiles([XFile(f.path)]);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذر التصدير: $e')));
      }
    }
  }

  Future<void> _exportJson() async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> dec(String? raw) {
      try {
        final j = jsonDecode(raw ?? '{}');
        return j is Map ? Map<String, dynamic>.from(j) : <String, dynamic>{};
      } catch (_) {
        return <String, dynamic>{};
      }
    }

    final data = <String, dynamic>{
      'format': 'asfar-notes-45',
      'notes': dec(p.getString(Personal.notesKey)),
      'dates': dec(p.getString(Personal.noteDatesKey)),
      'topics': dec(p.getString(Personal.noteTopicsKey)),
      'highlights': dec(p.getString(Personal.highlightsKey)),
      'customTopics': customTopics,
      'meta': dec(p.getString('asfar_notes_meta_v45')),
    };
    await _shareText('asfar-notes.json', const JsonEncoder.withIndent('  ').convert(data));
  }

  /// Same validation as the page's importData (format asfar-notes-45).
  String? _validateImport(dynamic data) {
    if (data is! Map) return 'ملف نوتات غير صالح';
    final notes = data['notes'];
    if (data['format'] != 'asfar-notes-45' || notes is! Map ||
        notes.entries.any((e) => '${e.key}'.split('|').length < 4 || e.value is! String)) return 'ملف نوتات غير صالح';
    for (final f in ['dates', 'topics', 'highlights']) {
      if (data[f] is! Map) return 'بيانات ناقصة';
    }
    final ct = data['customTopics'];
    if (ct is! List || ct.any((x) => x is! String)) return 'تصنيفات غير صالحة';
    final meta = data['meta'];
    if (meta != null) {
      if (meta is! Map) return 'بيانات إضافية غير صالحة';
      for (final f in ['drafts', 'history', 'topics', 'groups']) {
        final v = meta[f];
        if (v != null && v is! Map) return 'بيانات إضافية غير صالحة';
      }
      final mt = meta['topics'];
      if (mt is Map && mt.values.any((tags) => tags is! List || (tags as List).any((t) => t is! String))) return 'تصنيفات متعددة غير صالحة';
      final mg = meta['groups'];
      if (mg is Map && mg.values.any((refs) => refs is! List || (refs as List).any((k) => k is! String || '$k'.split('|').length < 4)))
        return 'مواضع مرتبطة غير صالحة';
      final mh = meta['history'];
      if (mh is Map && mh.values.any((l) => l is! List || (l as List).any((x) => x is! Map || x['text'] is! String))) return 'سجل غير صالح';
    }
    return null;
  }

  Future<void> _applyImport(Map<dynamic, dynamic> data, bool replace) async {
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> dec(String? raw) {
      try {
        final j = jsonDecode(raw ?? '{}');
        return j is Map ? Map<String, dynamic>.from(j) : <String, dynamic>{};
      } catch (_) {
        return <String, dynamic>{};
      }
    }

    Map<String, dynamic> merged(String field, String key) => replace
        ? Map<String, dynamic>.from(data[field] as Map)
        : <String, dynamic>{...dec(p.getString(key)), ...(data[field] as Map)};
    final custom = <String>{
      if (!replace) ...customTopics,
      for (final t in (data['customTopics'] as List)) '$t',
    }.toList();
    final metaCur = dec(p.getString('asfar_notes_meta_v45'));
    final incoming = (data['meta'] as Map?) ?? const {};
    final meta = <String, dynamic>{
      for (final f in ['drafts', 'history', 'topics', 'groups'])
        f: <String, dynamic>{
          if (!replace && metaCur[f] is Map) ...Map<String, dynamic>.from(metaCur[f] as Map),
          if (incoming[f] is Map) ...Map<String, dynamic>.from(incoming[f] as Map),
        },
    };
    await p.setString(Personal.notesKey, jsonEncode(merged('notes', Personal.notesKey)));
    await p.setString(Personal.noteDatesKey, jsonEncode(merged('dates', Personal.noteDatesKey)));
    await p.setString(Personal.noteTopicsKey, jsonEncode(merged('topics', Personal.noteTopicsKey)));
    await p.setString(Personal.highlightsKey, jsonEncode(merged('highlights', Personal.highlightsKey)));
    await p.setString('asfar_custom_note_topics_v1', jsonEncode(custom));
    await p.setString('asfar_notes_meta_v45', jsonEncode(meta));
    Personal.bump();
    AccountSync.poke();
    await _load();
  }

  Future<void> _importDialog() async {
    final ctl = TextEditingController();
    String? err;
    final text = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('استعادة/دمج JSON', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: ctl, maxLines: 6,
              style: TextStyle(color: AsfarPalette.text, fontSize: 12),
              decoration: const InputDecoration(hintText: 'الصق محتوى ملف asfar-notes.json هنا'),
            ),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(err!, style: const TextStyle(fontSize: 12, color: Colors.redAccent))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
            TextButton(
              onPressed: () {
                dynamic data;
                try {
                  data = jsonDecode(ctl.text);
                } catch (_) {
                  ss(() => err = 'ملف نوتات غير صالح');
                  return;
                }
                final bad = _validateImport(data);
                if (bad != null) {
                  ss(() => err = bad);
                  return;
                }
                Navigator.pop(d, ctl.text);
              },
              child: const Text('متابعة'),
            ),
          ],
        );
      }),
    );
    if (text == null || !mounted) return;
    final data = jsonDecode(text) as Map;
    final mode = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('استعادة النوتات', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
        content: Text('الدمج يحتفظ بالمواضع غير الموجودة في الملف. الاستبدال يحذف المحتوى الحالي. صدّر نسخة أولًا.', style: TextStyle(color: AsfarPalette.text, fontSize: 13, height: 1.7)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, 'merge'), child: const Text('دمج')),
          TextButton(onPressed: () => Navigator.pop(d, 'replace'), child: const Text('استبدال')),
        ],
      ),
    );
    if (mode == null || !mounted) return;
    try {
      await _applyImport(data, mode == 'replace');
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تمت الاستعادة'), duration: Duration(milliseconds: 1500)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذرت الاستعادة: $e')));
    }
  }

  Future<void> _exportMenu() async {
    final items = _items;
    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('تصدير واستعادة', style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
        children: [
          for (final o in [('md', 'تصدير Markdown'), ('txt', 'تصدير نص'), ('json', 'نسخة JSON'), ('import', 'استعادة/دمج JSON')])
            SimpleDialogOption(onPressed: () => Navigator.pop(d, o.$1), child: Text(o.$2, style: TextStyle(fontSize: 14, color: AsfarPalette.text))),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    String plain(String t) => AtInsert.displayText(t);
    if (choice == 'md') {
      await _shareText('notes.md', [for (final n in items) '## ${_refOf(n['key'] as String)}\n\n${'${n['text']}'.isEmpty ? 'تظليل فقط' : plain('${n['text']}')}'].join('\n\n'));
    } else if (choice == 'txt') {
      await _shareText('notes.txt', [for (final n in items) '${_refOf(n['key'] as String)}\n${plain('${n['text']}')}'].join('\n\n'));
    } else if (choice == 'json') {
      await _exportJson();
    } else if (choice == 'import') {
      await _importDialog();
    }
  }

  /// The page used to die to a gray screen on any build-time exception; show the reason instead.
  Widget _errorView(Object e) => ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 20), children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('تعذر عرض صفحة الملاحظات', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            Text('السبب: $e', style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted)),
            const SizedBox(height: 12),
            _btn('إعادة المحاولة', () => _load(), accent: true),
          ]),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    try {
      return _buildBody(context);
    } catch (e) {
      return _errorView(e);
    }
  }

  Widget _buildBody(BuildContext context) {
    final items = _items;
    return ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 20), children: [
      Text('الملاحظات', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      const SizedBox(height: 4),
      Text('كل الملاحظات التي أضفتها أثناء القراءة، مع الإحالة إلى موضع النص.', style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
      if (loadError != null)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
          child: Text('تعذر تحميل بعض الملاحظات: $loadError', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: SizedBox(
            height: 40,
            child: TextField(
              onChanged: (v) => setState(() => q = v),
              style: TextStyle(fontSize: 12, color: AsfarPalette.text),
              decoration: InputDecoration(
                hintText: 'بحث في النوتات والمراجع والشواهد', hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 12),
                filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: _deletedDialog,
          child: IntrinsicWidth(child: Container(
            height: 40, padding: const EdgeInsets.symmetric(horizontal: 10), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
            child: Text('نوتات محذوفة', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          )),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: _exportMenu,
          child: IntrinsicWidth(child: Container(
            height: 40, padding: const EdgeInsets.symmetric(horizontal: 10), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
            child: Text('↥ تصدير', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          )),
        ),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        for (final (i, t) in [(0, 'النوتة'), (1, 'ملاحظات القراءة')]) ...[
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => tab = i),
              child: Container(
                height: 38, alignment: Alignment.center,
                decoration: BoxDecoration(color: tab == i ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: tab == i ? AsfarPalette.accent : AsfarPalette.border)),
                child: Text(t, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: tab == i ? AsfarPalette.accentText : AsfarPalette.muted)),
              ),
            ),
          ),
          if (i == 0) const SizedBox(width: 8),
        ],
      ]),
      const SizedBox(height: 14),
      if (tab == 0) const NotebookSection(),
      if (tab == 1) ...[
        Row(children: [
          _popBtn('ترتيب الملاحظات', sortOpen, () => setState(() { sortOpen = !sortOpen; filterOpen = false; })),
          const SizedBox(width: 8),
          _popBtn('تصفية الملاحظات', filterOpen, () => setState(() { filterOpen = !filterOpen; sortOpen = false; })),
          const SizedBox(width: 8),
          _popBtn('التصنيفات', false, _topicsDialog),
        ]),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerRight, child: Text('${Personal.arNum(items.length)} ملاحظة/تظليل', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        if (sortOpen)
          Container(
            margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
            child: _dropRow('ترتيب حسب', '$sortMode', [('0', 'الأحدث إضافة'), ('1', 'الأقدم إضافة'), ('2', 'ترتيب الكتاب المقدس')], (v) => sortMode = (int.tryParse(v) ?? 0)),
          ),
        if (filterOpen)
          Container(
            margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
            child: Column(children: [
              _dropRow('المصدر', fSource, [('', 'كل المصادر'), ('bible', 'الكتاب المقدس'), ('quran', 'القرآن الكريم'), ('jewish', 'التقليد اليهودي'), ('church', 'التقليد الكنسي')], (v) => fSource = v),
              _dropRow('العهد', fTestament, [('', 'كل العهدين'), ('ot', 'العهد القديم'), ('nt', 'العهد الجديد')], (v) => fTestament = v),
              _dropRow('السفر', fBook, [('', 'كل الأسفار'), for (var b = 1; b <= 66; b++) ('$b', ParallelsData.instance.bookNames[b - 1])], (v) => fBook = v),
              _dropRow('الموضوع', fTopic, [('', 'كل الموضوعات'), for (final t in [...fixedTopics, ...customTopics]) (t, t)], (v) => fTopic = v),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() { fSource = ''; fTestament = ''; fBook = ''; fTopic = ''; }),
                  child: const Text('مسح التصفية'),
                ),
              ),
            ]),
          ),
        const SizedBox(height: 10),
        if (items.isEmpty) Text('لا توجد ملاحظات بعد.', style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
        for (final n in items)
          GestureDetector(
            onTap: () => _editEntry(n),
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (highlights[n['key']] != null)
                    Container(width: 12, height: 12, margin: const EdgeInsets.only(left: 6), decoration: BoxDecoration(color: VerseMarks.colors[highlights[n['key']]], shape: BoxShape.circle)),
                  Expanded(child: Text(_refOf(n['key'] as String), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText))),
                  if (topics[n['key']] != null) Text(topics[n['key']]!, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
                ]),
                if ('${n['text']}'.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text.rich(
                    AtInsert.noteSpans('${n['text']}', onTokenTap: (t) => AtInsert.preview(context, t)),
                    style: TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.text),
                  ),
                ],
              ]),
            ),
          ),
        // «بطاقات لغوية محفوظة» (renderResearchNotes في الموقع) تظهر في آخر صفحة الملاحظات.
        const LexicalNotesSection(),
      ],
    ]);
  }
}

/// Saved comparisons in folders and lists, in the web's asfar_saved_v1 shape
/// ({folders: [{id, name}], lists: [{id, folderId, name}], items: [...]}) so account
/// sync carries them. Items are saved from Compare (not built yet); the screen
/// manages the structure and lists what is there.
class SavedScreen extends StatefulWidget {
  final VoidCallback? onOpenCompare;
  const SavedScreen({super.key, this.onOpenCompare});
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
    } catch (e) { quietCatch(e); }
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
        Text(label, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: () async {
                final v = await showDialog<String>(
                  context: context,
                  builder: (d) => SimpleDialog(
                    backgroundColor: AsfarPalette.card,
                    children: [for (final o in opts) SimpleDialogOption(onPressed: () => Navigator.pop(d, '${o['id']}'), child: Text('${o['name']}', style: TextStyle(fontSize: 14, color: AsfarPalette.text)))],
                  ),
                );
                if (v != null) on(v);
              },
              child: Container(
                height: 44, padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      opts.isEmpty ? '—' : '${opts.firstWhere((o) => o['id'] == cur, orElse: () => opts.first)['name']}',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text),
                    ),
                  ),
                  Icon(Icons.keyboard_arrow_down, size: 20, color: AsfarPalette.muted),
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
              child: Icon(Icons.edit_outlined, size: 18, color: AsfarPalette.text),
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
        Text('المحفوظات — المقارنات المحفوظة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const SizedBox(height: 10),
        Text('نظم مقارناتك في مجلدات وقوائم للوصول السريع', style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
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
        Text('المقارنات المحفوظة (${Personal.arNum(items.length)})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const SizedBox(height: 14),
        if (items.isEmpty) Text('لا توجد مقارنات محفوظة في هذه القائمة بعد.', style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
        // بطاقة كل مقارنة محفوظة: فتح في المقارنة، تعديل الملاحظة، حذف (زي الموقع).
        for (final x in items)
          if (x is Map) _savedItem(Map<String, dynamic>.from(x)),
      ]),
    ]);
  }

  String _savedRef(Map<String, dynamic> it) {
    final b = (it['bookId'] as num?)?.toInt() ?? 0;
    final pd = ParallelsData.instance;
    final bn = (b >= 1 && b <= 66) ? pd.bookNames[b - 1] : '';
    final range = it['range'];
    final vv = range is List && range.isNotEmpty ? range.map((x) => Personal.arNum((x as num).toInt())).join('–') : Personal.arNum((it['verse'] as num?)?.toInt() ?? 0);
    return '$bn ${Personal.arNum((it['chapter'] as num?)?.toInt() ?? 0)}:$vv';
  }

  Widget _savedItem(Map<String, dynamic> it) {
    final id = '${it['id']}';
    final ref = _savedRef(it);
    final title = '${it['title'] ?? ''}';
    final note = '${it['note'] ?? ''}';
    final versions = it['versions'] is List ? it['versions'] as List : const [];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(title.isNotEmpty ? title : ref, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
          _itemIcon(Icons.open_in_new, 'فتح في المقارنة', () {
            NavTarget.compareBook = ((it['bookId'] as num?)?.toInt() ?? 1) - 1;
            NavTarget.compareChapter = (it['chapter'] as num?)?.toInt() ?? 1;
            NavTarget.compareVerse = (it['verse'] as num?)?.toInt() ?? 1;
            NavTarget.compareVersions = [for (final v in versions) '$v'];
            widget.onOpenCompare?.call();
          }),
          _itemIcon(Icons.edit_outlined, 'تعديل الملاحظة', () async {
            final n = await _ask(context, 'ملاحظة المحفوظة', 'ملاحظة', initial: note);
            if (n != null) {
              final idx = (d['items'] as List).indexWhere((x) => (x as Map)['id'] == id);
              if (idx >= 0) { (d['items'] as List)[idx]['note'] = n; _save(); }
            }
          }),
          _itemIcon(Icons.delete_outline, 'حذف المحفوظة', () async {
            (d['items'] as List).removeWhere((x) => (x as Map)['id'] == id);
            _save();
          }),
        ]),
        if (title.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(ref, style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(note, style: TextStyle(fontSize: 12.5, height: 1.6, color: AsfarPalette.text))),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('${Personal.arNum(versions.length)} ترجمات', style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted))),
      ]),
    );
  }

  Widget _itemIcon(IconData ic, String tip, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Padding(padding: const EdgeInsets.all(6), child: Icon(ic, size: 18, color: AsfarPalette.muted)),
      );
}
