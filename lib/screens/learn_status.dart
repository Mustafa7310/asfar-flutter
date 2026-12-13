import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/learn_pack.dart';
import '../data/learn_srs.dart';

/// حالة المراجعة: كل عنصر بموعده ومستوى إتقانه، وقائمة الأخطاء، وقائمة «صعب»، والسلسلة.
class LearnStatusScreen extends StatefulWidget {
  final LearnPack pack;
  const LearnStatusScreen({super.key, required this.pack});
  @override
  State<LearnStatusScreen> createState() => _LearnStatusScreenState();
}

class _LearnStatusScreenState extends State<LearnStatusScreen> {
  List<Map<String, dynamic>> rows = [];
  Map<String, dynamic> streak = {};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await LearnSrs.table();
    final s = await LearnSrs.streak();
    if (!mounted) return;
    setState(() {
      rows = t;
      streak = s;
      loading = false;
    });
  }

  String _title(String id) {
    final parts = id.split('#');
    final lesson = widget.pack.lesson(parts[0]);
    if (lesson == null) return id;
    final i = int.tryParse(parts.length > 1 ? parts[1] : '');
    final step = (i != null && i >= 0 && i < lesson.steps.length) ? lesson.steps[i] : null;
    final stepTitle = step == null ? '' : (step.title.isNotEmpty ? step.title : step.prompt);
    return stepTitle.isEmpty ? lesson.title : '${lesson.title} — $stepTitle';
  }

  String _dueLabel(String? iso) {
    final d = DateTime.tryParse(iso ?? '');
    if (d == null) return '—';
    final diff = d.difference(DateTime.now());
    if (diff.isNegative) return 'مستحق الآن';
    if (diff.inHours < 24) return 'بعد ${diff.inHours} ساعة';
    return 'بعد ${diff.inDays} يومًا';
  }

  @override
  Widget build(BuildContext context) {
    final mistakes = [for (final r in rows) if ((r['misses'] as int? ?? 0) > 0 && r['ignored'] != true) r];
    final hard = [for (final r in rows) if (r['hard'] == true && r['ignored'] != true) r];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          iconTheme: IconThemeData(color: AsfarPalette.text),
          title: Text('حالة المراجعة',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        ),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: AsfarPalette.card,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AsfarPalette.border)),
                  child: Row(children: [
                    Icon(Icons.local_fire_department, size: 18, color: AsfarPalette.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'سلسلة ${streak['count'] ?? 0} يومًا · ${streak['freeze'] == true ? 'التجميد مكتسب' : 'التجميد يُكتسب بعد سبعة أيام نظيفة'} · إصلاح ${streak['repair'] ?? 0}',
                        style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.text),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                _section('صعب — علاجه تغيير الخطوة لا تكرارها', hard),
                _section('الأخطاء — يخرج العنصر بعد نجاحين متتاليين', mistakes),
                _section('كل العناصر', rows),
                if (rows.isEmpty)
                  Text('لا عناصر بعد. ابدأ درسًا ليُسجَّل أول عنصر.',
                      style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
              ]),
      ),
    );
  }

  Widget _section(String title, List<Map<String, dynamic>> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 4),
        child: Text('$title (${items.length})',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
      ),
      for (final r in items.take(30))
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: r['ignored'] == true ? AsfarPalette.inset : AsfarPalette.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AsfarPalette.border)),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_title('${r['id']}'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.text)),
                const SizedBox(height: 2),
                Text('${r['mastery']} · ${_dueLabel(r['due'] as String?)} · أخطأ ${r['misses']} من ${r['seen']}',
                    style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
              ]),
            ),
            TextButton(
              onPressed: () async {
                await LearnSrs.setIgnored('${r['id']}', r['ignored'] != true);
                await _load();
              },
              child: Text(r['ignored'] == true ? 'أعد' : 'تجاهل',
                  style: TextStyle(fontSize: 11, color: AsfarPalette.accentText, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      const SizedBox(height: 6),
    ]);
  }
}
