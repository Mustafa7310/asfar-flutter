import 'dart:convert';
import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/account_sync.dart';
import '../core/personal.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../core/reader_marks.dart';
import '../core/reading_positions.dart';
import 'dart:async';
import '../data/hadith_store.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'home.dart' show svgIcon;
import '../core/log.dart';

class SunnaScreen extends StatefulWidget {
  final VoidCallback onSourceBack, onDownloads;
  const SunnaScreen({super.key, required this.onSourceBack, required this.onDownloads});
  @override
  State<SunnaScreen> createState() => _SunnaScreenState();
}

class _SunnaScreenState extends State<SunnaScreen> {
  List<HadithBook> have = [];
  HadithBook? cur;
  HadithData? data;
  String q = '', sec = '', chap = '';
  int page = 0;
  bool loading = true;
  String? error;
  static const pageSize = 20;
  // تمييز الكلمات (نظام المقارنة نفسه): زر تمييز ثم نقر الكلمات، وملاحظة مرتبطة بكل مدى.
  final rmarks = ReaderMarks('sunna');
  bool hlMode = false;
  String hlColor = 'yellow';

  String _passage(Hadith h) => 'sunna|${cur?.name ?? ''}|${h.n}|h';

  // حفظ آخر موضع قراءة: الكتاب والقسم والباب والصفحة وموضع التمرير.
  final _scroll = ScrollController();
  Timer? _posDebounce;
  bool _posRestored = false;

  Future<void> _savePos() async {
    if (cur == null || !_scroll.hasClients) return;
    await ReadingPositions.save('sunna', label: '${cur!.name}', offset: _scroll.offset, state: {'b': cur!.name, 's': sec, 'c': chap, 'p': page});
  }

  Future<void> _restorePos() async {
    if (_posRestored) return;
    _posRestored = true;
    final r = await ReadingPositions.load('sunna');
    if (r == null || !mounted) return;
    final st = r['state'];
    if (st is! Map) return;
    if (st['b'] != cur?.name) {
      HadithBook? b;
      for (final x in hadithBooks) { if (x.name == st['b']) b = x; }
      if (b == null) return;
      await _open(b);
      if (!mounted) return;
    }
    setState(() { sec = (st['s'] ?? '').toString(); chap = (st['c'] ?? '').toString(); page = (st['p'] as num?)?.toInt() ?? 0; });
    final off = (r['offset'] as num?)?.toDouble() ?? 0;
    if (off <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      try { _scroll.jumpTo(off.clamp(0, _scroll.position.maxScrollExtent)); } catch (e) { quietCatch(e); }
    });
  }

  @override
  void dispose() {
    _posDebounce?.cancel();
    _savePos();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _posDebounce?.cancel();
      _posDebounce = Timer(const Duration(milliseconds: 600), _savePos);
    });
    rmarks.load().then((_) { if (mounted) setState(() {}); });
    _init();
  }

  Widget _swatch(String c) => GestureDetector(
        onTap: () => setState(() => hlColor = c),
        child: Container(
          width: 28, height: 28,
          decoration: BoxDecoration(
            color: ReaderMarks.hlColors[c],
            shape: BoxShape.circle,
            border: Border.all(color: hlColor == c ? AsfarPalette.text : Colors.transparent, width: 2),
          ),
        ),
      );

  Future<void> _init() async {
    final h = <HadithBook>[];
    for (final b in hadithBooks) { if (await HadithStore.has(b)) h.add(b); }
    have = h;
    await _open(h.isNotEmpty ? h.first : hadithBooks.first);
    await _restorePos();
  }

  Future<void> _open(HadithBook b) async {
    setState(() { loading = true; cur = b; page = 0; q = ''; sec = ''; chap = ''; });
    String? err;
    HadithData? l;
    try {
      l = have.contains(b) ? await HadithStore.load(b) : await HadithStore.loadOnline(b);
    } catch (e) {
      err = '$e'.contains('sha256') ? 'فشل فحص السلامة (sha256)، لم يتم الحفظ' : 'تعذر جلب الكتاب عبر الإنترنت. تحقق من الاتصال أو نزّله من التنزيلات.';
    }
    if (!mounted) return;
    setState(() { data = l; loading = false; error = err; });
    Reminders.setLastReading(b.name);
  }

  String _label(String k) => hadithSectionLabel(cur ?? hadithBooks.first, k, data?.sections ?? const {});

  List<Hadith> _list() {
    var h = data?.h ?? const <Hadith>[];
    if (sec.isNotEmpty) h = [for (final x in h) if (x.k == sec) x];
    if (chap.isNotEmpty) h = [for (final x in h) if (x.c == chap) x];
    final nq = hadithNorm(q);
    if (q.isNotEmpty) h = [for (final x in h) if (hadithNorm(x.text).contains(nq) || '${x.n}' == q.trim()) x];
    return h;
  }

  Future<void> _pickSec() async {
    final d = data;
    if (d == null) return;
    final keys = d.sections.keys.toList();
    final v = await _sheet<String>([
      ('كل الكتب', ''),
      for (final k in keys) ('$k. ${_label(k)}', k),
    ]);
    if (v != null) setState(() { sec = v; chap = ''; page = 0; });
  }

  Future<void> _pickChap() async {
    final chs = data?.chaps[sec] ?? const <(String, String)>[];
    final v = await _sheet<String>([
      ('كل الأبواب', ''),
      for (final c in chs) (c.$2, c.$1),
    ]);
    if (v != null) setState(() { chap = v; page = 0; });
  }

  Future<T?> _sheet<T>(List<(String, T)> items) => showLightMenuAtTap<T>(context, items);

  Widget _dd(String label, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 44, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: AlignmentDirectional.centerStart,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
          child: Row(children: [
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
            Icon(Icons.keyboard_arrow_down, size: 20, color: AsfarPalette.muted),
          ]),
        ),
      );

  Future<void> _note(Hadith h) async {
    final c = TextEditingController();
    final t = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('ملاحظة على ${cur?.name ?? ''} ${arabicDigits(h.n)}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        content: TextField(
          controller: c, maxLines: 4, autofocus: true,
          style: TextStyle(fontSize: 14, color: AsfarPalette.text),
          decoration: InputDecoration(hintText: 'اكتب ملاحظتك', hintStyle: TextStyle(color: AsfarPalette.muted)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    if (t == null || t.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final map = <String, String>{};
    final raw = p.getString(Personal.notesKey);
    if (raw != null) { try { map.addAll({for (final e in (jsonDecode(raw) as Map).entries) e.key as String: '${e.value}'}); } catch (e) { quietCatch(e); } }
    final dates = <String, int>{};
    final rawD = p.getString(Personal.noteDatesKey);
    if (rawD != null) { try { dates.addAll({for (final e in (jsonDecode(rawD) as Map).entries) e.key as String: (e.value as num).toInt()}); } catch (e) { quietCatch(e); } }
    final key = 'HADITH|${cur?.id ?? ''}|${h.n}';
    final at = DateTime.now().millisecondsSinceEpoch;
    map[key] = t;
    dates[key] = at;
    await p.setString(Personal.notesKey, jsonEncode(map));
    await p.setString(Personal.noteDatesKey, jsonEncode(dates));
    Personal.bump();
    AccountSync.poke();
    if (mounted) setState(() {});
  }

  Future<void> _copy(Hadith h) async {
    await Clipboard.setData(ClipboardData(text: '${h.text}\n— ${cur?.name ?? ''} رقم ${arabicDigits(h.n)}'));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نُسخ الحديث مع المرجع'), duration: Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final list = _list();
    final pages = (list.length / pageSize).ceil();
    final shown = list.skip(page * pageSize).take(pageSize).toList();
    final d = data;
    final secs = d == null ? const <String>[] : [for (final e in d.sections.entries) if (e.value.isNotEmpty) e.key];
    final chs = sec.isEmpty ? const <(String, String)>[] : (d?.chaps[sec] ?? const <(String, String)>[]);
    return ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      SizedBox(
        height: 36,
        child: Row(children: [
          GestureDetector(
            onTap: widget.onSourceBack,
            child: Container(
              width: 135, height: 36,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('اختيار المصدر', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                const SizedBox(width: 8),
                svgIcon('back', AsfarPalette.text, 16),
              ]),
            ),
          ),
          Text('السنة النبوية', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 14),
      ...[
        SizedBox(
          height: 36,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final b in hadithBooks)
              GestureDetector(
                onTap: () => _open(b),
                child: Container(
                  margin: const EdgeInsetsDirectional.only(end: 8), padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                  decoration: BoxDecoration(color: cur == b ? AsfarPalette.text : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text(b.name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cur == b ? AsfarPalette.bg : AsfarPalette.text)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        // بند ١١: كل الكتب والبحث في سطر واحد.
        if (!loading && d != null && secs.isNotEmpty) ...[
          Row(children: [
            Expanded(child: _dd(sec.isEmpty ? 'كل الكتب' : '$sec. ${_label(sec)}', _pickSec)),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 44,
                child: TextField(
                  onChanged: (v) => setState(() { q = v; page = 0; }),
                  style: TextStyle(fontSize: 14, color: AsfarPalette.text),
                  decoration: InputDecoration(
                    hintText: 'ابحث في النص أو برقم الحديث', hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 14),
                    filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                  ),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
        ] else if (!loading) ...[
          SizedBox(
            height: 44,
            child: TextField(
              onChanged: (v) => setState(() { q = v; page = 0; }),
              style: TextStyle(fontSize: 14, color: AsfarPalette.text),
              decoration: InputDecoration(
                hintText: 'ابحث في النص أو برقم الحديث', hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 14),
                filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AsfarPalette.border)),
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (!loading && chs.isNotEmpty) ...[
          _dd(chap.isEmpty ? 'كل الأبواب' : (chs.firstWhere((x) => x.$1 == chap, orElse: () => ('', 'كل الأبواب')).$2), _pickChap),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 4),
        if (loading) Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
        Row(children: [
          GestureDetector(
            onTap: () => setState(() => hlMode = !hlMode),
            child: IntrinsicWidth(child: Container(
              height: 36, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
              decoration: BoxDecoration(color: hlMode ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('تمييز', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: hlMode ? AsfarPalette.onAccent : AsfarPalette.text)),
            )),
          ),
          if (hlMode) ...[
            const SizedBox(width: 8),
            for (final c in ReaderMarks.colorOrder) Padding(padding: const EdgeInsets.only(left: 4), child: _swatch(c)),
          ],
        ]),
        const SizedBox(height: 8),
        if (error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(error!, style: TextStyle(fontSize: 13, color: AsfarPalette.muted))),
        if (!loading) Text('${arabicDigits(list.length)} حديث', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
        const SizedBox(height: 8),
        for (final h in shown)
          Container(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              hlMode || rmarks.of(_passage(h)).isNotEmpty
                  ? readerMarkText(
                      text: h.text,
                      style: TextStyle(fontSize: 16, height: 1.9, color: AsfarPalette.text),
                      passage: _passage(h),
                      store: rmarks,
                      highlightMode: hlMode,
                      activeColor: hlColor,
                      refLabel: '${cur?.name ?? ''} رقم ${arabicDigits(h.n)}',
                      onChanged: () async {
                        setState(() {});
                        await rmarks.pruneNotes(_passage(h));
                      },
                      onOpenNote: (k, label) async {
                        await showReaderMarkNote(context, noteKey: k, refLabel: label, verseText: h.text);
                        if (mounted) setState(() {});
                      },
                    )
                  : Text(h.text, style: TextStyle(fontSize: 16, height: 1.9, color: AsfarPalette.text)),
              const SizedBox(height: 10),
              // بيانات الحديث على نمط الدرر السنية: المصدر، الكتاب والباب، الرقم، خلاصة حكم المحدث.
              _meta('المصدر', '${cur?.name ?? ''}${hadithAuthors[cur?.id] != null ? ' — ${hadithAuthors[cur?.id]}' : ''}'),
              if (h.k != null && _label(h.k!).isNotEmpty) _meta('الكتاب', _label(h.k!)),
              if (_chapName(h).isNotEmpty) _meta('الباب', _chapName(h)),
              _meta('رقم الحديث', arabicDigits(h.n)),
              _meta('خلاصة حكم المحدث', h.g.isEmpty ? 'لا توجد درجة في هذا المصدر' : h.g.map((x) => '${x.$1}: ${x.$2}').join(' | ')),
              const SizedBox(height: 8),
              Row(children: [
                _cardBtn('ملاحظة', () => _note(h)),
                const Spacer(),
                _cardIcon(Icons.copy_outlined, 'نسخ الحديث مع المرجع', () => _copy(h)),
              ]),
            ]),
          ),
        if (!loading && pages > 1)
          Row(children: [
            Expanded(child: _nav('السابق', page > 0 ? () => setState(() => page--) : null)),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text('${arabicDigits(page + 1)} / ${arabicDigits(pages)}', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
            Expanded(child: _nav('التالي', page < pages - 1 ? () => setState(() => page++) : null)),
          ]),
      ],
    ]);
  }

  Widget _meta(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: '$k: ', style: TextStyle(fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            TextSpan(text: v),
          ]),
          style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted),
        ),
      );

  String _chapName(Hadith h) {
    if (h.k == null || h.c == null) return '';
    for (final x in (data?.chaps[h.k!] ?? const <(String, String)>[])) {
      if (x.$1 == h.c) return x.$2;
    }
    return '';
  }

  Widget _cardIcon(IconData icon, String tip, VoidCallback f) => Tooltip(
        message: tip,
        child: GestureDetector(
          onTap: f,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 34, height: 30, margin: const EdgeInsetsDirectional.only(start: 6), alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, size: 17, color: AsfarPalette.text),
          ),
        ),
      );

  Widget _cardBtn(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: IntrinsicWidth(child: Container(
          height: 30, padding: const EdgeInsets.symmetric(horizontal: 12), alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        )),
      );

  Widget _nav(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );
}
