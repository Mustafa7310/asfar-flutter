import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/learn_pack.dart';
import '../data/learn_progress.dart';
import '../data/learn_srs.dart';
import '../data/learn_sessions.dart';
import 'tappable_text.dart';
import 'learn_status.dart';
import '../data/refs.dart';

/// قسم «إعداد المحاور»: مسارات تعلّم تفاعلية، من الدروس إلى التمارين والمراجعة.
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key});
  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  LearnPack? pack;
  Map<String, bool> done = {};
  List<String> due = [];
  String? error;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  int mistakeCount = 0;
  ({bool open, int topicsFamiliar, int topicsProficient, Duration wait})? gate;
  Map<Mastery, int> mastery = {for (final m in Mastery.values) m: 0};

  Future<void> _boot() async {
    try {
      final p = await LearnPack.load();
      final d = <String, bool>{};
      for (final c in p.courses) {
        for (final u in c.units) {
          for (final l in u.lessons) {
            d[l.id] = await LearnProgress.isDone(l.id);
          }
        }
      }
      final q = await LearnSrs.todayReview();
      final mk = await LearnSrs.mistakes();
      final mc = await LearnSrs.masteryCounts();
      final g = await LearnSessions.mixedGate(p);
      if (!mounted) return;
      setState(() {
        pack = p;
        done = d;
        due = q;
        mistakeCount = mk.length;
        mastery = mc;
        gate = g;
      });
    } catch (e) {
      if (mounted) setState(() => error = 'تعذر تحميل مسارات التعلّم: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = pack;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg,
          elevation: 0,
          title: Text('إعداد المحاور', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          iconTheme: IconThemeData(color: AsfarPalette.text),
        ),
        body: p == null
            ? Center(child: error != null ? Text(error!, style: TextStyle(color: AsfarPalette.muted)) : const CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                if (due.isNotEmpty) _reviewCard(),
                if (gate != null && gate!.open) _mixedCard(p),
                GestureDetector(
                  onTap: () async {
                    final p2 = pack;
                    if (p2 == null) return;
                    await Navigator.push(context,
                        MaterialPageRoute(builder: (_) => LearnStatusScreen(pack: p2)));
                    if (mounted) _boot();
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: AsfarPalette.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AsfarPalette.border)),
                    child: Row(children: [
                      Icon(Icons.list_alt, size: 18, color: AsfarPalette.accentText),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('حالة المراجعة: كل عنصر بموعده، وقائمة الأخطاء، وقائمة صعب، والسلسلة',
                            style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.text)),
                      ),
                      Icon(Icons.chevron_left, size: 18, color: AsfarPalette.muted),
                    ]),
                  ),
                ),
                for (final c in p.courses) _courseCard(c),
                const SizedBox(height: 12),
                Text('المحتوى في حزمة تُحدَّث بلا إصدار تطبيق، وكل درس يحمل مصدره المسمّى، وكل نص يُقرأ من مصادر التطبيق نفسها.',
                    style: TextStyle(fontSize: 11.5, height: 1.7, color: AsfarPalette.muted)),
                if (p.dropped.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('أُسقط عند التحقق: ${p.dropped.join(' · ')}', style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
                ],
              ]),
      ),
    );
  }

  Widget _mixedCard(LearnPack p) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(Icons.shuffle, size: 18, color: AsfarPalette.accentText),
          const SizedBox(width: 8),
          Expanded(
            child: Text('مجموعة مختلطة: ستة عناصر من ${gate?.topicsFamiliar ?? 0} محاور',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          ),
          TextButton(
            onPressed: () async {
              final ids = await LearnSessions.mixedSet(p);
              if (ids.isEmpty || !mounted) return;
              final steps = <LearnStep>[];
              for (final id in ids) {
                final parts = id.split('#');
                final l = p.lesson(parts[0]);
                final k = int.tryParse(parts.length > 1 ? parts[1] : '');
                if (l == null || k == null || k >= l.steps.length) continue;
                steps.add(l.steps[k]);
              }
              if (steps.isEmpty) return;
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => LessonScreen(
                          lesson: LearnLesson(
                              id: 'mixed',
                              title: 'مراجعة مختلطة',
                              summary: 'عناصر من محاور مختلفة',
                              source: 'عناصر سبق أن درستها',
                              sourceRef: '',
                              steps: steps),
                          itemIds: ids)));
              if (mounted) _boot();
            },
            child: Text('ابدأ', style: TextStyle(color: AsfarPalette.accentText, fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  Widget _reviewCard() => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Icon(Icons.refresh, size: 18, color: AsfarPalette.accentText),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${due.length} عنصرًا في مراجعة اليوم', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 3),
              Text('${mastery[Mastery.proficient]! + mastery[Mastery.mastered]!} متقنًا · ${mastery[Mastery.familiar]!} مألوف · ${mistakeCount} في قائمة الأخطاء',
                  style: TextStyle(fontSize: 11, height: 1.6, color: AsfarPalette.muted)),
            ]),
          ),
          TextButton(
            onPressed: () async {
              final l = pack?.lesson(due.first);
              if (l == null) return;
              await Navigator.push(context, MaterialPageRoute(builder: (_) => LessonScreen(lesson: l)));
              if (mounted) _boot();
            },
            child: Text('راجع', style: TextStyle(color: AsfarPalette.accentText, fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  Widget _courseCard(LearnCourse c) {
    final total = c.lessons;
    final finished = [for (final u in c.units) for (final l in u.lessons) if (done[l.id] == true) l].length;
    return GestureDetector(
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => CourseScreen(course: c, done: done)));
        if (mounted) _boot();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(c.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('$finished / $total', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(c.subtitle, style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : finished / total,
              minHeight: 6,
              backgroundColor: AsfarPalette.inset,
              valueColor: AlwaysStoppedAnimation(AsfarPalette.accent),
            ),
          ),
        ]),
      ),
    );
  }
}

class CourseScreen extends StatelessWidget {
  final LearnCourse course;
  final Map<String, bool> done;
  const CourseScreen({super.key, required this.course, required this.done});
  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AsfarPalette.bg,
          appBar: AppBar(
            backgroundColor: AsfarPalette.bg, elevation: 0,
            title: Text(course.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            iconTheme: IconThemeData(color: AsfarPalette.text),
          ),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            for (final u in course.units) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 6),
                child: Text(u.title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
              ),
              if (u.summary.isNotEmpty)
                Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(u.summary, style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted))),
              for (final l in u.lessons)
                GestureDetector(
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LessonScreen(lesson: l))),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
                    child: Row(children: [
                      Icon(done[l.id] == true ? Icons.check_circle : Icons.play_circle_outline,
                          size: 20, color: done[l.id] == true ? AsfarPalette.accent : AsfarPalette.muted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(l.title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                          if (l.summary.isNotEmpty) Text(l.summary, style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
                          Text('${l.steps.length} خطوة · ${l.exercises} تمرين', style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: OutlinedButton(
                  onPressed: () => _checkpoint(context, u),
                  child: Text('بوابة الوحدة: فحص مختلط من دروسها',
                      style: TextStyle(fontSize: 12, color: AsfarPalette.accentText)),
                ),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => _placement(context),
              child: Text('اختبار تحديد المستوى', style: TextStyle(fontSize: 12, color: AsfarPalette.accentText)),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('من ينجح في الاختبار تُسجَّل له الدروس بحالة «تم الاختبار» لا «مكتمل»، وتبقى عناصرها في المراجعة.',
                  style: TextStyle(fontSize: 11, height: 1.7, color: AsfarPalette.muted)),
            ),
          ]),
        ),
      );

  Future<void> _checkpoint(BuildContext context, LearnUnit u) async {
    final pack = await LearnPack.load();
    final ids = await LearnSessions.unitCheckpoint(pack, u.id);
    if (!context.mounted) return;
    if (ids.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('لا عناصر مسجّلة في هذه الوحدة بعد')));
      return;
    }
    await _run(context, pack, ids, 'بوابة ${u.title}');
  }

  Future<void> _placement(BuildContext context) async {
    final pack = await LearnPack.load();
    final map = LearnSessions.topicOf(pack);
    final rows = await LearnSrs.table();
    final ids = [for (final r in rows) if (map['${r['id']}'.split('#').first] != null) '${r['id']}'].take(8).toList();
    if (!context.mounted) return;
    if (ids.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('اختبار تحديد المستوى يحتاج عناصر مسجّلة؛ ابدأ درسًا واحدًا أولًا')));
      return;
    }
    final passed = await _run(context, pack, ids, 'اختبار تحديد المستوى');
    // لا تُسجَّل الدروس «تم الاختبار» إلا بنجاح فعلي: كل تمرين صحيح من أول مرة.
    if (passed != true) return;
    for (final l in [for (final u in course.units) ...u.lessons]) {
      await LearnSessions.markTested(l.id);
    }
  }

  Future<bool?> _run(BuildContext context, LearnPack pack, List<String> ids, String title) async {
    final steps = <LearnStep>[];
    final used = <String>[];
    for (final id in ids) {
      final parts = id.split('#');
      final l = pack.lesson(parts[0]);
      final k = int.tryParse(parts.length > 1 ? parts[1] : '');
      if (l == null || k == null || k >= l.steps.length) continue;
      steps.add(l.steps[k]);
      used.add(id);
    }
    if (steps.isEmpty) return null;
    final r = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (_) => LessonScreen(
                lesson: LearnLesson(
                    id: 'mixed', title: title, summary: '', source: 'عناصر سبق أن درستها', sourceRef: '', steps: steps),
                itemIds: used)));
    return r;
  }
}

/// مشغّل الدرس: خطوة خطوة، مع تصحيح فوري، ثم نتيجة وموعد مراجعة.
class LessonScreen extends StatefulWidget {
  /// معرّفات العناصر عندما تكون الجلسة مجموعة مختارة من دروس عدة.
  final List<String>? itemIds;
  final LearnLesson lesson;
  const LessonScreen({super.key, required this.lesson, this.itemIds});
  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  int i = 0;
  int missed = 0;
  int exercises = 0;
  bool checked = false;
  bool correct = false;
  int? choice;
  List<int> order = [];
  Map<int, int> matches = {};
  final fill = TextEditingController();
  bool finished = false;

  LearnStep get step => widget.lesson.steps[i];

  @override
  void dispose() {
    fill.dispose();
    super.dispose();
  }

  bool _verify() {
    switch (step.kind) {
      case 'choice':
        return choice == step.answer;
      case 'order':
        return order.length == step.items.length && [for (var k = 0; k < order.length; k++) order[k] == k].every((x) => x);
      case 'match':
        return matches.length == step.pairs.length && step.pairs.asMap().entries.every((e) => matches[e.key] == e.key);
      case 'fill':
        final t = _norm(fill.text);
        return step.answers.any((a) => _norm(a) == t);
      case 'produce':
        // لا يُقبل النسخ: التقدير على تغطية الكلمات المفتاحية، لا على المطابقة الحرفية.
        final t = _norm(fill.text);
        if (t.isEmpty) return false;
        final hits = step.answers.where((a) => t.contains(_norm(a))).length;
        return hits >= (step.answers.length * 0.6).ceil();
    }
    return true;
  }

  String _norm(String s) => s
      .replaceAll(RegExp('[\u064B-\u065F\u0670]'), '')
      .replaceAll('أ', 'ا').replaceAll('إ', 'ا').replaceAll('آ', 'ا')
      .replaceAll('ة', 'ه').replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  int attempts = 0;

  void _check() {
    final ok = _verify();
    setState(() {
      checked = true;
      correct = ok;
      attempts++;
      if (step.kind != 'explain') exercises++;
      if (!ok) missed++;
    });
    if (step.kind != 'explain') {
      final g = !ok
          ? Grade.again
          : (attempts > 1
              ? Grade.hard
              : (step.kind == 'produce' ? Grade.easy : Grade.good));
      LearnSrs.grade(
        widget.itemIds != null && i < widget.itemIds!.length ? widget.itemIds![i] : '${widget.lesson.id}#$i',
        g,
        mixed: widget.itemIds != null,
      );
    }
  }

  void _next() {
    if (i + 1 >= widget.lesson.steps.length) {
      LearnProgress.finish(widget.lesson.id, total: exercises, missed: missed);
      setState(() => finished = true);
      return;
    }
    setState(() {
      i++;
      checked = false;
      correct = false;
      attempts = 0;
      choice = null;
      order = [];
      matches = {};
      fill.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        appBar: AppBar(
          backgroundColor: AsfarPalette.bg, elevation: 0,
          title: Text(widget.lesson.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          iconTheme: IconThemeData(color: AsfarPalette.text),
        ),
        body: finished ? _done() : _body(),
      ),
    );
  }

  Widget _done() => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(missed == 0 ? Icons.verified : Icons.school, size: 48, color: AsfarPalette.accent),
          const SizedBox(height: 12),
          Text(missed == 0 ? 'أتممت الدرس بلا خطأ' : 'أتممت الدرس، وأخطأت في $missed',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          const SizedBox(height: 8),
          Text(missed == 0 ? 'سيُعاد عليك بعد أيام للتثبيت.' : 'سيعود هذا الدرس في المراجعة غدًا.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.muted)),
          const SizedBox(height: 18),
          if (widget.lesson.source.isNotEmpty)
            Text('المصدر: ${widget.lesson.source}', textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
          const SizedBox(height: 18),
          FilledButton(onPressed: () => Navigator.pop(context, missed == 0), child: const Text('رجوع')),
        ]),
      );

  Widget _body() => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (i + 1) / widget.lesson.steps.length,
              minHeight: 5, backgroundColor: AsfarPalette.inset,
              valueColor: AlwaysStoppedAnimation(AsfarPalette.accent),
            ),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            if (step.title.isNotEmpty) Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(step.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            ),
            if (step.kind == 'explain') TappableText(step.text),
            if (step.kind != 'explain') Text(step.prompt, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.8, color: AsfarPalette.text)),
            const SizedBox(height: 12),
            ..._exercise(),
            if (checked) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (correct ? AsfarPalette.accent : AsfarPalette.muted).withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  correct ? (step.why.isEmpty ? 'صحيح.' : 'صحيح. ${step.why}') : (step.why.isEmpty ? 'غير صحيح.' : 'غير صحيح. ${step.why}'),
                  style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.text),
                ),
              ),
            ],
            if (checked && !correct && step.refs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => showModalBottomSheet(
                    context: context,
                    backgroundColor: AsfarPalette.card,
                    builder: (_) => Directionality(
                      textDirection: TextDirection.rtl,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: ListView(shrinkWrap: true, children: [for (final r in step.refs) _RefCard(r)]),
                      ),
                    ),
                  ),
                  icon: Icon(Icons.menu_book, size: 16, color: AsfarPalette.accentText),
                  label: Text('افتح المقطع من المصدر', style: TextStyle(fontSize: 12, color: AsfarPalette.accentText)),
                ),
              ),
            ],
            if (step.kind == 'compare' && step.note.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(step.note, style: TextStyle(fontSize: 12, height: 1.7, color: AsfarPalette.muted))),
            if (widget.lesson.source.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 14), child: Text('المصدر: ${widget.lesson.source}', style: TextStyle(fontSize: 11, color: AsfarPalette.muted))),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: step.kind == 'explain' || checked ? _next : _check,
                child: Text(step.kind == 'explain' ? 'متابعة' : (checked ? 'التالي' : 'تحقق')),
              ),
            ),
          ),
        ),
      ]);

  List<Widget> _exercise() {
    switch (step.kind) {
      case 'explain':
        return const [];
      case 'choice':
        return [
          for (var k = 0; k < step.options.length; k++)
            GestureDetector(
              onTap: checked ? null : () => setState(() => choice = k),
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: choice == k ? AsfarPalette.accent.withValues(alpha: .14) : AsfarPalette.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: choice == k ? AsfarPalette.accent : AsfarPalette.border),
                ),
                child: Text(step.options[k], style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.text)),
              ),
            ),
        ];
      case 'order':
        return [
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var k = 0; k < step.items.length; k++)
              if (!order.contains(k))
                ActionChip(
                  label: Text(step.items[k], style: TextStyle(fontSize: 12, color: AsfarPalette.text)),
                  backgroundColor: AsfarPalette.card,
                  onPressed: checked ? null : () => setState(() => order.add(k)),
                ),
          ]),
          const SizedBox(height: 10),
          for (var k = 0; k < order.length; k++)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                Text('${k + 1}. ', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                Expanded(child: Text(step.items[order[k]], style: TextStyle(fontSize: 12.5, color: AsfarPalette.text))),
                if (!checked)
                  IconButton(
                    icon: Icon(Icons.close, size: 16, color: AsfarPalette.muted),
                    onPressed: () => setState(() => order.removeAt(k)),
                  ),
              ]),
            ),
        ];
      case 'match':
        return [
          for (var k = 0; k < step.pairs.length; k++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
              child: Row(children: [
                Expanded(child: Text(step.pairs[k][0], style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                DropdownButton<int>(
                  value: matches[k],
                  hint: Text('اختر', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  dropdownColor: AsfarPalette.card,
                  onChanged: checked ? null : (v) => setState(() => matches[k] = v ?? -1),
                  items: [
                    for (var j = 0; j < step.pairs.length; j++)
                      DropdownMenuItem(value: j, child: Text(step.pairs[j][1], style: TextStyle(fontSize: 12, color: AsfarPalette.text))),
                  ],
                ),
              ]),
            ),
        ];
      case 'fill':
        return [
          TextField(
            controller: fill,
            enabled: !checked,
            style: TextStyle(fontSize: 13.5, color: AsfarPalette.text),
            decoration: InputDecoration(
              hintText: 'اكتب الإجابة',
              hintStyle: TextStyle(fontSize: 12.5, color: AsfarPalette.muted),
              filled: true, fillColor: AsfarPalette.inset,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ];
      case 'produce':
        // لا يُعرض شيء ينسخه: يُطلب النص من الذاكرة، ثم يظهر النموذج بعد التحقق.
        return [
          TextField(
            controller: fill,
            enabled: !checked,
            maxLines: 4,
            style: TextStyle(fontSize: 13.5, height: 1.8, color: AsfarPalette.text),
            decoration: InputDecoration(
              hintText: 'اكتب من ذاكرتك، لا يوجد نص أمامك تنسخه',
              hintStyle: TextStyle(fontSize: 12.5, color: AsfarPalette.muted),
              filled: true, fillColor: AsfarPalette.inset,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
          if (checked) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('النموذج', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AsfarPalette.muted)),
                const SizedBox(height: 4),
                Text(step.answers.join(' · '), style: TextStyle(fontSize: 12.5, height: 1.7, color: AsfarPalette.text)),
              ]),
            ),
          ],
        ];
      case 'compare':
        return [for (final r in step.refs) _RefCard(r)];
    }
    return const [];
  }
}

class _RefCard extends StatefulWidget {
  final String ref;
  const _RefCard(this.ref);
  @override
  State<_RefCard> createState() => _RefCardState();
}

class _RefCardState extends State<_RefCard> {
  RefText? text;
  String? err;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = parseRef(widget.ref);
    if (r == null) {
      setState(() => err = 'مرجع غير مفهوم: ${widget.ref}');
      return;
    }
    try {
      final t = await loadRefText(r);
      if (mounted) setState(() => text = t);
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = parseRef(widget.ref);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(r != null ? refLabel(r) : widget.ref,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
        const SizedBox(height: 6),
        if (err != null) Text(err!, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        if (text != null)
          for (final l in text!.lines)
            Padding(padding: const EdgeInsets.only(bottom: 3), child: Text('${l.n}. ${l.text}', style: TextStyle(fontSize: 13, height: 1.8, color: AsfarPalette.text))),
      ]),
    );
  }
}
