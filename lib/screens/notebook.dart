import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/account_sync.dart';
import '../core/at_insert.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import '../data/sync_merge.dart' show kNotebookKey;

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
    final raw = (await SharedPreferences.getInstance()).getString(kNotebookKey);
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
    final lines = t.split('\n');
    return lines.map((l) => l.trim().isEmpty ? '<p><br></p>' : '<p>${esc(l)}</p>').join();
  }

  /// Plain-text view of a note, used for search and previews.
  static String bodyText(Map<String, dynamic> n) {
    final pages = n['pages'];
    if (pages is! List) return '';
    return AtInsert.displayText(pages.map((p) => htmlToText('$p')).where((s) => s.isNotEmpty).join('\n\n'));
  }
}

class NotebookSection extends StatefulWidget {
  const NotebookSection({super.key});
  @override
  State<NotebookSection> createState() => _NotebookSectionState();
}

class _NotebookSectionState extends State<NotebookSection> {
  Map<String, Map<String, dynamic>> notes = {};
  late final VoidCallback _reload;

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

  Future<void> _edit(String? id) async {
    final all = await NotebookStore.load();
    if (!mounted) return;
    final res = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => Directionality(textDirection: TextDirection.rtl, child: NotebookEditor(id: id, note: id == null ? null : all[id])),
    ));
    if (res == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final ids = notes.keys.toList()
      ..sort((a, b) => '${notes[b]!['updated'] ?? ''}'.compareTo('${notes[a]!['updated'] ?? ''}'));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 22),
      Row(children: [
        Expanded(child: Text('النوتة', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
        GestureDetector(
          onTap: () => _edit(null),
          child: Container(
            height: 40, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
            child: const Text('+ صفحة جديدة', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ),
      ]),
      const SizedBox(height: 12),
      if (ids.isEmpty) Text('لا توجد صفحات في النوتة بعد.', style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
      for (final id in ids)
        GestureDetector(
          onTap: () => _edit(id),
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${notes[id]!['title'] ?? ''}'.isEmpty ? 'بدون عنوان' : '${notes[id]!['title']}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              const SizedBox(height: 4),
              Text(NotebookStore.bodyText(notes[id]!), maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.muted)),
              const SizedBox(height: 6),
              Text(notes[id]!['mode'] == 'research' ? 'بحث / مقال' : 'ملاحظة', style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
            ]),
          ),
        ),
    ]);
  }
}

class NotebookEditor extends StatefulWidget {
  final String? id;
  final Map<String, dynamic>? note;
  const NotebookEditor({super.key, this.id, this.note});
  @override
  State<NotebookEditor> createState() => _NotebookEditorState();
}

class _NotebookEditorState extends State<NotebookEditor> {
  late final TextEditingController title, tags;
  late final List<TextEditingController> pages;
  late final List<String> origHtml;
  late String mode;

  @override
  void initState() {
    super.initState();
    final n = widget.note ?? {};
    title = TextEditingController(text: '${n['title'] ?? ''}');
    mode = n['mode'] == 'research' ? 'research' : 'note';
    tags = TextEditingController(text: (n['tags'] is List ? (n['tags'] as List).join('، ') : ''));
    final ps = n['pages'] is List && (n['pages'] as List).isNotEmpty ? [for (final p in n['pages'] as List) '$p'] : ['<p><br></p>'];
    origHtml = ps;
    pages = [for (final p in ps) TextEditingController(text: NotebookStore.htmlToText(p))];
  }

  Future<void> _save() async {
    final all = await NotebookStore.load();
    final id = widget.id ?? 'nb_${DateTime.now().millisecondsSinceEpoch}';
    final now = NotebookStore.nowIso();
    // Start from the stored note so fields this screen does not edit survive unchanged.
    final n = Map<String, dynamic>.from(all[id] ?? {
      'id': id, 'authorPlace': 'below', 'color': '#6876cd', 'paged': mode == 'research', 'numbers': true, 'shared': false, 'author': '', 'created': now,
    });
    n['title'] = title.text;
    n['mode'] = mode;
    n['tags'] = tags.text.split(RegExp(r'[,،]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    n['pages'] = [
      for (var i = 0; i < pages.length; i++)
        (i < origHtml.length && pages[i].text.trim() == NotebookStore.htmlToText(origHtml[i])) ? origHtml[i] : NotebookStore.textToHtml(pages[i].text.trim()),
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
        title: const Text('النوتة', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 17)),
        actions: [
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
        const SizedBox(height: 10),
        TextField(controller: tags, style: TextStyle(color: AsfarPalette.text), decoration: _dec('الوسوم: بحث، تاريخ، لغة')),
        const SizedBox(height: 10),
        for (final c in pages) ...[
          AtInsertField(controller: c, maxLines: null, minLines: 6, style: TextStyle(color: AsfarPalette.text, height: 1.7), decoration: _dec('اكتب هنا — اكتب @ لإدراج شاهد أو مصدر')),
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
