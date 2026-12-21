import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';

import '../core/file_names.dart';
import '../core/theme.dart';
import '../core/verse_marks.dart';
import '../core/log.dart';
import '../core/num_safe.dart';

/// المشاريع البحثية وبطاقات المراجعة بنفس مفاتيح الموقع (asfar_projects_v1 / asfar_srs_v1)
/// حتى تدخل في النسخة الاحتياطية المشتركة: مشروع = {id,title,question,evidence:[{ref,text}],
/// objections:[{text,reply}],conclusion,at}، وبطاقة = {id,pid,front,back,due,ease,reps,int}.
class ProjectsStore {
  static const pk = 'asfar_projects_v1', sk = 'asfar_srs_v1';

  static String uid() => 'p${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(46656).toRadixString(36)}';

  static Future<List<Map<String, dynamic>>> _list(String k) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(k);
      if (raw == null) return [];
      final j = jsonDecode(raw);
      if (j is! List) return [];
      return [for (final e in j) if (e is Map) Map<String, dynamic>.from(e)];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _save(String k, List<Map<String, dynamic>> v) async => (await SharedPreferences.getInstance()).setString(k, jsonEncode(v));

  static Future<List<Map<String, dynamic>>> projects() => _list(pk);
  static Future<void> saveProjects(List<Map<String, dynamic>> v) => _save(pk, v);
  static Future<List<Map<String, dynamic>>> cards() => _list(sk);
  static Future<void> saveCards(List<Map<String, dynamic>> v) => _save(sk, v);

  static List<Map<String, dynamic>> _items(Map<String, dynamic> p, String k) => [
        for (final e in (p[k] is List ? p[k] as List : const [])) if (e is Map) Map<String, dynamic>.from(e)
      ];
  static List<Map<String, dynamic>> evidence(Map<String, dynamic> p) => _items(p, 'evidence');
  static List<Map<String, dynamic>> objections(Map<String, dynamic> p) => _items(p, 'objections');

  /// «سم-٢ خفيف» كما في الموقع: نسيت/صعب يعيد البطاقة بعد ١٠ دقائق، وغيرهما يطيل الفاصل.
  static void grade(Map<String, dynamic> c, int q) {
    if (q < 3) {
      c['reps'] = 0;
      c['int'] = 0;
      c['due'] = DateTime.now().millisecondsSinceEpoch + 10 * 60 * 1000;
    } else {
      final reps = (asInt(c['reps'])) + 1;
      final ease0 = asNumOrNull(c['ease'])?.toDouble() ?? 2.5;
      final ease = math.max(1.3, ease0 + 0.1 - (5 - q) * (0.08 + (5 - q) * 0.02));
      final prev = asNumOrNull(c['int'])?.toInt() ?? 6;
      final int_ = reps == 1 ? 1 : reps == 2 ? 6 : (prev * ease).round();
      c['reps'] = reps;
      c['ease'] = ease;
      c['int'] = int_;
      c['due'] = DateTime.now().millisecondsSinceEpoch + int_ * 86400000;
    }
  }

  static String bibtex(Map<String, dynamic> p) => [
        for (var i = 0; i < evidence(p).length; i++)
          '@misc{asfar${p['id']}_${i + 1},\n  title = {${'${evidence(p)[i]['ref'] ?? ''}'.replaceAll(RegExp(r'[{}]'), '')}},\n  note = {${'${evidence(p)[i]['text'] ?? ''}'.replaceAll(RegExp(r'[{}]'), '')}},\n  howpublished = {Asfar research project: ${'${p['title'] ?? ''}'.replaceAll(RegExp(r'[{}]'), '')}}\n}'
      ].join('\n\n');

  static String ris(Map<String, dynamic> p) => [
        for (final e in evidence(p)) 'TY  - GEN\nTI  - ${e['ref'] ?? ''}\nN1  - ${'${e['text'] ?? ''}'.replaceAll('\n', ' ')}\nT2  - ${p['title'] ?? ''}\nER  - '
      ].join('\n\n');
}

// ---------------------------------------------------------------- link map

class MapNode {
  final double x, y;
  final String t, full;
  final Color c;
  MapNode(this.x, this.y, this.t, this.full, this.c);
}

class MapModel {
  final double w, h;
  final List<MapNode> nodes;
  final List<(int, int)> edges;
  MapModel(this.w, this.h, this.nodes, this.edges);

  /// خريطة الربط بدوائر وخطوط مستقيمة (نفس حساب الموقع): الأسماء تُختصر لتسع مكانها وتتوزع على أسطر.
  static MapModel of(Map<String, dynamic> p) {
    final ev = ProjectsStore.evidence(p), ob = ProjectsStore.objections(p);
    const w = 340.0, margin = 24.0, gapX = 14.0, sub = 48.0, gapY = 62.0;
    final nodes = <MapNode>[];
    final edges = <(int, int)>[];
    double measure(String t) {
      var s = 0.0;
      for (final r in t.runes) {
        final ch = String.fromCharCode(r);
        s += RegExp(r'[0-9A-Za-z ]').hasMatch(ch) ? 6.2 : 7;
      }
      return s;
    }

    nodes.add(MapNode(w / 2, 24, 'المسألة', 'المسألة', const Color(0xFFE8A33D)));
    (List<int>, double) level(List<String> labels, Color col, double y0) {
      final n = labels.length;
      final idxs = <int>[];
      if (n == 0) return (idxs, y0);
      final share = (w - margin * 2) / n;
      final labs = <(String, String)>[];
      for (final full in labels) {
        var out = full;
        while (out.length > 3 && measure('$out…') > share - 6) {
          out = out.substring(0, out.length - 1);
        }
        labs.add((out.length < full.length ? '$out…' : full, full));
      }
      final widest = labs.fold<double>(0, (m, s) => math.max(m, measure(s.$1)));
      final perRow = math.max(1, math.min(n, ((w - margin * 2 + gapX) / (widest + gapX)).floor()));
      for (var i = 0; i < n; i++) {
        final row = i ~/ perRow, col0 = i % perRow;
        final inRow = math.min(perRow, n - row * perRow);
        final x = w / 2 + (col0 - (inRow - 1) / 2) * (widest + gapX);
        idxs.add(nodes.length);
        nodes.add(MapNode(x, y0 + row * sub, labs[i].$1, labs[i].$2, col));
      }
      return (idxs, y0 + ((n / perRow).ceil() - 1) * sub);
    }

    final l1 = level([for (final e in ev) '${e['ref'] ?? ''}'.isEmpty ? 'دليل' : '${e['ref']}'], const Color(0xFF2F7D4F), 96);
    for (final k in l1.$1) { edges.add((0, k)); }
    final l2 = level([for (var i = 0; i < ob.length; i++) 'اعتراض ${i + 1}'], const Color(0xFFC0392B), (l1.$1.isNotEmpty ? l1.$2 : 96) + gapY);
    for (var i = 0; i < l2.$1.length; i++) {
      edges.add((l1.$1.isNotEmpty ? l1.$1[i % l1.$1.length] : 0, l2.$1[i]));
    }
    final ry = (l2.$1.isNotEmpty ? l2.$2 : (l1.$1.isNotEmpty ? l1.$2 : 96)) + gapY - 4;
    nodes.add(MapNode(w / 2, ry, 'النتيجة', 'النتيجة', const Color(0xFF3B5BB5)));
    final last = nodes.length - 1;
    for (var i = 1; i < last; i++) { edges.add((i, last)); }
    return MapModel(w, ry + 36, nodes, edges);
  }

  String svg() {
    String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
    String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final b = StringBuffer('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $w $h" width="$w" height="$h" font-family="Noto Naskh Arabic,Amiri,Arial,sans-serif" role="img" aria-label="خريطة ربط">');
    b.write('<rect width="$w" height="$h" fill="#fff"/>');
    for (final e in edges) {
      b.write('<line x1="${nodes[e.$1].x}" y1="${nodes[e.$1].y}" x2="${nodes[e.$2].x}" y2="${nodes[e.$2].y}" stroke="#888" stroke-width="1" opacity=".6"/>');
    }
    for (final n in nodes) {
      b.write('<circle cx="${n.x}" cy="${n.y}" r="9" fill="${hex(n.c)}"/><text x="${n.x}" y="${n.y + 22}" text-anchor="middle" font-size="11" fill="#1c1c1c">${esc(n.t)}<title>${esc(n.full)}</title></text>');
    }
    b.write('</svg>');
    return b.toString();
  }

  /// صورة PNG بنفس الرسم (خلفية بيضاء، تكبير ×٢).
  Future<List<int>?> png() async {
    const k = 2.0;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.scale(k);
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = Colors.white);
    MapPainter(this, ink: const Color(0xFF1C1C1C)).paint(canvas, Size(w, h));
    final img = await rec.endRecording().toImage((w * k).round(), (h * k).round());
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes?.buffer.asUint8List();
  }
}

class MapPainter extends CustomPainter {
  final MapModel m;
  final Color ink;
  final int sel;
  MapPainter(this.m, {required this.ink, this.sel = -1});
  @override
  void paint(Canvas canvas, Size s) {
    final line = Paint()..color = const Color(0x99888888)..strokeWidth = 1;
    for (final e in m.edges) {
      canvas.drawLine(Offset(m.nodes[e.$1].x, m.nodes[e.$1].y), Offset(m.nodes[e.$2].x, m.nodes[e.$2].y), line);
    }
    for (var i = 0; i < m.nodes.length; i++) {
      final n = m.nodes[i];
      canvas.drawCircle(Offset(n.x, n.y), i == sel ? 11 : 9, Paint()..color = n.c);
      final tp = TextPainter(text: TextSpan(text: n.t, style: TextStyle(fontSize: 11, color: ink)), textDirection: TextDirection.rtl)..layout();
      tp.paint(canvas, Offset(n.x - tp.width / 2, n.y + 12));
    }
  }

  @override
  bool shouldRepaint(MapPainter old) => old.m != m || old.sel != sel;
}

// ---------------------------------------------------------------- UI helpers

InputDecoration _dec(String hint) => InputDecoration(
      hintText: hint, hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13),
      filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.all(12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
    );

Widget _pill(String t, VoidCallback? f, {bool accent = false, Color? color}) => GestureDetector(
      onTap: f,
      child: Opacity(
        opacity: f == null ? .5 : 1,
        child: IntrinsicWidth(child: Container(
          height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
          decoration: BoxDecoration(color: color ?? (accent ? AsfarPalette.accent : AsfarPalette.inset), borderRadius: BorderRadius.circular(12), border: accent || color != null ? null : Border.all(color: AsfarPalette.border)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color != null ? Colors.white : accent ? AsfarPalette.onAccent : AsfarPalette.text)),
        )),
      ),
    );

Widget _sec(String title, List<Widget> kids) => Container(
      width: double.infinity, margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const SizedBox(height: 8),
        ...kids,
      ]),
    );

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
              Expanded(child: _pill('حذف', () => Navigator.pop(ctx, true), color: const Color(0xFFD64545))),
              const SizedBox(width: 8),
              Expanded(child: _pill('إلغاء', () => Navigator.pop(ctx, false))),
            ]),
          ]),
        ),
      ),
    ),
  );
  return r == true;
}

Future<void> _shareText(BuildContext context, String name, String data) async {
  try {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsString(data);
    await Share.shareXFiles([XFile(f.path, name: safeFileName(name, path: f.path))]);
  } catch (e) { quietCatch(e); }
}

String _safeName(String s) => s.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-');

// ---------------------------------------------------------------- projects list

/// تبويب «المشاريع البحثية»: قائمة المشاريع + مشروع جديد + بطاقات المراجعة.
class ProjectsTab extends StatefulWidget {
  const ProjectsTab({super.key});
  @override
  State<ProjectsTab> createState() => ProjectsTabState();
}

class ProjectsTabState extends State<ProjectsTab> {
  List<Map<String, dynamic>> ps = [];
  int due = 0, cardCount = 0;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    final p = await ProjectsStore.projects();
    final c = await ProjectsStore.cards();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (mounted) setState(() { ps = p; cardCount = c.length; due = c.where((x) => (asNumOrNull(x['due']) ?? 0) <= now).length; });
  }

  /// مشروع جديد: يسأل عن العنوان بنافذة موحدة ثم يفتحه.
  Future<void> newProject() async {
    final c = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: AsfarPalette.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: AsfarPalette.border)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('عنوان المشروع', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 10),
              TextField(controller: c, autofocus: true, style: TextStyle(color: AsfarPalette.text), decoration: _dec('مثال: عقيدة التجسد في النصوص المبكرة')),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: _pill('إنشاء', () => Navigator.pop(ctx, c.text.trim()), accent: true)),
                const SizedBox(width: 8),
                Expanded(child: _pill('إلغاء', () => Navigator.pop(ctx))),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (t == null || t.isEmpty) return;
    final all = await ProjectsStore.projects();
    final p = <String, dynamic>{'id': ProjectsStore.uid(), 'title': t, 'question': '', 'evidence': [], 'objections': [], 'conclusion': '', 'at': DateTime.now().millisecondsSinceEpoch};
    all.add(p);
    await ProjectsStore.saveProjects(all);
    await open('${p['id']}');
  }

  Future<void> open(String id) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Directionality(textDirection: TextDirection.rtl, child: ProjectScreen(id: id))));
    reload();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          _pill('+ مشروع جديد', newProject, accent: true),
          const SizedBox(width: 8),
          _pill('بطاقات المراجعة', () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const Directionality(textDirection: TextDirection.rtl, child: ReviewCardsScreen())));
            reload();
          }),
        ]),
        const SizedBox(height: 6),
        Text('$cardCount بطاقة · مستحق $due', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 10),
        if (ps.isEmpty) Text('لا توجد مشاريع بحثية بعد. المشروع: مسألة وأدلة (مواضع مرتبطة) واعتراضات وردود ونتيجة، مع خريطة ربط وتصدير.', style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
        for (final p in ps)
          GestureDetector(
            onTap: () => open('${p['id']}'),
            child: Container(
              width: double.infinity, margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                    const SizedBox(height: 4),
                    Text('${ProjectsStore.evidence(p).length} دليل · ${ProjectsStore.objections(p).length} اعتراض', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  ]),
                ),
                GestureDetector(
                  onTap: () async {
                    if (!await _confirmDlg(context, 'حذف المشروع؟', 'سيُحذف المشروع وكل ما فيه.')) return;
                    final all = await ProjectsStore.projects();
                    all.removeWhere((x) => x['id'] == p['id']);
                    await ProjectsStore.saveProjects(all);
                    reload();
                  },
                  child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.delete_outline, size: 20, color: AsfarPalette.muted)),
                ),
              ]),
            ),
          ),
      ]);
}

// ---------------------------------------------------------------- project screen

class ProjectScreen extends StatefulWidget {
  final String id;
  const ProjectScreen({super.key, required this.id});
  @override
  State<ProjectScreen> createState() => _ProjectScreenState();
}

class _ProjectScreenState extends State<ProjectScreen> {
  Map<String, dynamic>? p;
  final question = TextEditingController(), conclusion = TextEditingController();
  final evRef = <TextEditingController>[], evText = <TextEditingController>[], obText = <TextEditingController>[], obReply = <TextEditingController>[];
  int selNode = -1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await ProjectsStore.projects();
    final m = all.where((x) => x['id'] == widget.id).firstOrNull;
    if (m == null) {
      if (mounted) Navigator.pop(context);
      return;
    }
    question.text = '${m['question'] ?? ''}';
    conclusion.text = '${m['conclusion'] ?? ''}';
    for (final e in ProjectsStore.evidence(m)) {
      evRef.add(TextEditingController(text: '${e['ref'] ?? ''}'));
      evText.add(TextEditingController(text: '${e['text'] ?? ''}'));
    }
    for (final o in ProjectsStore.objections(m)) {
      obText.add(TextEditingController(text: '${o['text'] ?? ''}'));
      obReply.add(TextEditingController(text: '${o['reply'] ?? ''}'));
    }
    if (mounted) setState(() => p = m);
  }

  /// يبني المشروع من الحقول الحالية.
  Map<String, dynamic> _current() => {
        ...?p,
        'question': question.text,
        'conclusion': conclusion.text,
        'evidence': [for (var i = 0; i < evRef.length; i++) {'ref': evRef[i].text, 'text': evText[i].text}],
        'objections': [for (var i = 0; i < obText.length; i++) {'text': obText[i].text, 'reply': obReply[i].text}],
      };

  Future<void> _save() async {
    final cur = _current();
    final all = await ProjectsStore.projects();
    final i = all.indexWhere((x) => x['id'] == widget.id);
    if (i >= 0) all[i] = cur;
    await ProjectsStore.saveProjects(all);
    if (mounted) setState(() => p = cur);
  }

  Future<void> _addFromNotes() async {
    final notes = await VerseMarks.notes();
    if (!mounted) return;
    if (notes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا توجد ملاحظات قراءة بعد.')));
      return;
    }
    String label(String k) {
      final a = k.split('|');
      if (a.isNotEmpty && a[0] == 'quran' && a.length > 3) return 'القرآن ${a[1]}:${a[3]}';
      if (a.isNotEmpty && (a[0] == 'jewish' || a[0] == 'church')) return k.length > 40 ? k.substring(0, 40) : k;
      return a.length > 3 ? '${a[1]} ${a[2]}:${a[3]} (${a[0]})' : k;
    }

    final keys = notes.keys.toList();
    final pick = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .7),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(padding: const EdgeInsets.all(14), child: Text('إضافة من ملاحظاتي', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final k in keys)
                    ListTile(
                      dense: true,
                      title: Text(label(k), style: TextStyle(fontSize: 13.5, color: AsfarPalette.text)),
                      subtitle: Text('${notes[k]}'.replaceAll('\n', ' '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                      onTap: () => Navigator.pop(c, k),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
    if (pick == null) return;
    final t = '${notes[pick] ?? ''}';
    setState(() {
      evRef.add(TextEditingController(text: label(pick)));
      evText.add(TextEditingController(text: t.length > 600 ? t.substring(0, 600) : t));
    });
    _save();
  }

  Widget _field(TextEditingController c, String hint, {int lines = 1}) => TextField(
        controller: c, minLines: lines, maxLines: lines == 1 ? 1 : 8, onChanged: (_) => _save(),
        style: TextStyle(color: AsfarPalette.text, fontSize: 14, height: 1.6), decoration: _dec(hint),
      );

  Future<void> _export(String kind) async {
    final cur = _current();
    await _save();
    if (!mounted) return;
    final name = _safeName('${cur['title'] ?? 'project'}');
    if (kind == 'bib') {
      await _shareText(context, '$name.bib', ProjectsStore.bibtex(cur));
    } else if (kind == 'ris') {
      await _shareText(context, '$name.ris', ProjectsStore.ris(cur));
    } else if (kind == 'svg') {
      await _shareText(context, '$name-map.svg', MapModel.of(cur).svg());
    } else if (kind == 'png') {
      final b = await MapModel.of(cur).png();
      if (b == null) return;
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name-map.png');
      await f.writeAsBytes(b);
      await Share.shareXFiles([XFile(f.path, name: safeFileName('$name-map', path: f.path, mime: 'image/png'))]);
    } else if (kind == 'cards') {
      final cs = await ProjectsStore.cards();
      for (final e in ProjectsStore.evidence(cur)) {
        final ref = '${e['ref'] ?? ''}';
        if (ref.isNotEmpty && !cs.any((c) => c['front'] == ref && c['pid'] == cur['id'])) {
          cs.add({'id': ProjectsStore.uid(), 'pid': cur['id'], 'front': ref, 'back': '${e['text'] ?? ''}', 'due': DateTime.now().millisecondsSinceEpoch, 'ease': 2.5, 'reps': 0, 'int': 0});
        }
      }
      await ProjectsStore.saveCards(cs);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم. عدد البطاقات: ${cs.length}')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = p == null ? null : _current();
    final model = cur == null ? null : MapModel.of(cur);
    return Scaffold(
      backgroundColor: AsfarPalette.bg,
      appBar: AppBar(backgroundColor: AsfarPalette.bg, title: Text('${p?['title'] ?? ''}', style: const TextStyle(fontSize: 16))),
      body: p == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(14), children: [
              _sec('المسألة', [_field(question, 'ما المسألة التي يبحثها هذا المشروع؟', lines: 2)]),
              _sec('الأدلة (مواضع مرتبطة)', [
                for (var i = 0; i < evRef.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(flex: 2, child: _field(evRef[i], 'الموضع')),
                      const SizedBox(width: 6),
                      Expanded(flex: 3, child: _field(evText[i], 'ملاحظة أو نص', lines: 2)),
                      GestureDetector(
                        onTap: () { setState(() { evRef.removeAt(i); evText.removeAt(i); }); _save(); },
                        child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.close, size: 18, color: AsfarPalette.muted)),
                      ),
                    ]),
                  ),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _pill('+ دليل', () { setState(() { evRef.add(TextEditingController()); evText.add(TextEditingController()); }); _save(); }),
                  _pill('إضافة من ملاحظاتي', _addFromNotes),
                ]),
              ]),
              _sec('الاعتراضات والردود', [
                for (var i = 0; i < obText.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: _field(obText[i], 'اعتراض', lines: 2)),
                      const SizedBox(width: 6),
                      Expanded(child: _field(obReply[i], 'رد', lines: 2)),
                      GestureDetector(
                        onTap: () { setState(() { obText.removeAt(i); obReply.removeAt(i); }); _save(); },
                        child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.close, size: 18, color: AsfarPalette.muted)),
                      ),
                    ]),
                  ),
                _pill('+ اعتراض', () { setState(() { obText.add(TextEditingController()); obReply.add(TextEditingController()); }); _save(); }),
              ]),
              _sec('النتيجة', [_field(conclusion, 'خلاصة البحث', lines: 3)]),
              _sec('خريطة الربط', [
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
                  child: LayoutBuilder(builder: (c, k) {
                    final m = model!;
                    final scale = k.maxWidth / m.w;
                    return GestureDetector(
                      onTapUp: (t) {
                        var best = -1;
                        var bd = 22.0;
                        for (var i = 0; i < m.nodes.length; i++) {
                          final d = (Offset(m.nodes[i].x * scale, m.nodes[i].y * scale) - t.localPosition).distance;
                          if (d < bd) { bd = d; best = i; }
                        }
                        setState(() => selNode = best);
                      },
                      child: SizedBox(width: k.maxWidth, height: m.h * scale, child: CustomPaint(painter: _ScaledMap(m, AsfarPalette.text, selNode, scale))),
                    );
                  }),
                ),
                const SizedBox(height: 6),
                Text(selNode >= 0 && selNode < model!.nodes.length ? model.nodes[selNode].full : '${model!.nodes.length - 2} عقدة بين أدلة واعتراضات. المس أي دائرة لعرض اسمها كاملًا.', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [_pill('تنزيل SVG', () => _export('svg')), _pill('تنزيل PNG', () => _export('png'))]),
              ]),
              _sec('تصدير ومراجعة', [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _pill('BibTeX', () => _export('bib')),
                  _pill('RIS', () => _export('ris')),
                  _pill('إنشاء بطاقات مراجعة', () => _export('cards')),
                ]),
              ]),
            ]),
    );
  }
}

class _ScaledMap extends CustomPainter {
  final MapModel m;
  final Color ink;
  final int sel;
  final double scale;
  _ScaledMap(this.m, this.ink, this.sel, this.scale);
  @override
  void paint(Canvas canvas, Size s) {
    canvas.scale(scale);
    MapPainter(m, ink: ink, sel: sel).paint(canvas, s);
  }

  @override
  bool shouldRepaint(_ScaledMap old) => true;
}

// ---------------------------------------------------------------- review cards

class ReviewCardsScreen extends StatefulWidget {
  const ReviewCardsScreen({super.key});
  @override
  State<ReviewCardsScreen> createState() => _ReviewCardsScreenState();
}

class _ReviewCardsScreenState extends State<ReviewCardsScreen> {
  List<Map<String, dynamic>> cs = [];
  bool shown = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await ProjectsStore.cards();
    if (mounted) setState(() => cs = c);
  }

  List<Map<String, dynamic>> get _due {
    final now = DateTime.now().millisecondsSinceEpoch;
    return cs.where((c) => (asNumOrNull(c['due']) ?? 0) <= now).toList();
  }

  Future<void> _grade(int q) async {
    final d = _due;
    if (d.isEmpty) return;
    ProjectsStore.grade(d.first, q);
    await ProjectsStore.saveCards(cs);
    setState(() => shown = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = _due;
    final c = d.firstOrNull;
    return Scaffold(
      backgroundColor: AsfarPalette.bg,
      appBar: AppBar(backgroundColor: AsfarPalette.bg, title: const Text('بطاقات المراجعة', style: TextStyle(fontSize: 16))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Text('${cs.length} بطاقة · مستحق ${d.length}', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
        const SizedBox(height: 10),
        if (c == null)
          Text(cs.isEmpty ? 'لا توجد بطاقات. أنشئها من أدلة مشروع بحثي بزر «إنشاء بطاقات مراجعة».' : 'لا توجد بطاقات مستحقة الآن.', style: TextStyle(fontSize: 14, height: 1.7, color: AsfarPalette.muted))
        else
          _sec('${c['front'] ?? ''}', [
            if (shown) Text('${c['back'] ?? ''}', style: TextStyle(fontSize: 14.5, height: 1.8, color: AsfarPalette.text)),
            const SizedBox(height: 8),
            if (!shown)
              _pill('أظهر الجواب', () => setState(() => shown = true))
            else
              Wrap(spacing: 8, runSpacing: 8, children: [
                _pill('نسيت', () => _grade(0)),
                _pill('صعب', () => _grade(3)),
                _pill('تمام', () => _grade(4)),
                _pill('سهل', () => _grade(5)),
              ]),
          ]),
      ]),
    );
  }
}
