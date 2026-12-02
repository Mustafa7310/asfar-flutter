import 'dart:convert';
import '../data/downloader.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/notify.dart';
import '../core/reader_marks.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../data/jewish.g.dart';
import '../data/jewish_parse.dart';
import '../data/jewish_repo.dart';
import '../data/quran_repo.dart' show arabicDigits;
import 'church.dart' show asfarFocusMode, focusButton, focusScope;
import 'home.dart' show svgIcon;

const _langNames = {'he': 'العبرية', 'en': 'الإنجليزية', 'ar': 'العربية', 'arc': 'الآرامية', 'de': 'الألمانية', 'fr': 'الفرنسية', 'es': 'الإسبانية', 'ru': 'الروسية', 'yi': 'اليديشية', 'la': 'اللاتينية', 'grc': 'اليونانية'};
String _lang(String c) => _langNames[c] ?? c;

String _num(String s) => s.split('').map((c) => RegExp(r'\d').hasMatch(c) ? arabicDigits(int.parse(c)) : c.replaceAll('.', '٫')).join();
String _bytesLabel(int b) => b < 1048576 ? '${arabicDigits((b / 1024).round())} ك.ب' : '${_num((b / 1048576).toStringAsFixed(1))} م.ب';

List<JewishWork> _inGroup(String g) => [for (final w in jewishWorks) if (w.group == g) w];

/// Jewish tradition reader (Sefaria): group, work, edition and section; text from the device when that edition is downloaded.
class JewishScreen extends StatefulWidget {
  final VoidCallback onSourceBack, onDownloads;
  const JewishScreen({super.key, required this.onSourceBack, required this.onDownloads});
  @override
  State<JewishScreen> createState() => _JewishScreenState();
}

class _JewishScreenState extends State<JewishScreen> {
  final repo = JewishRepo();
  String group = jewishGroups.first;
  late JewishWork work = _inGroup(group).first;
  (String, String)? member;
  List<JLeaf> leaves = [];
  JLeaf? leaf;
  List<JVersion> vers = [];
  JVersion? ver;
  JSaved? saved;
  int sec = 0;
  List<JSeg> segs = [];
  // The page's عبري/إنجليزي/الاثنين toggle: ver2/segs2 hold the English layer in «both» mode.
  String langMode = 'he';
  JVersion? ver2;
  List<JSeg> segs2 = [];
  bool loading = true;
  String? error;
  double fs = 18;
  // تمييز الكلمات (نظام المقارنة نفسه): زر تمييز ثم نقر الكلمات، وملاحظة مرتبطة بكل مدى.
  final rmarks = ReaderMarks('jewish');
  bool hlMode = false;
  String hlColor = 'yellow';

  String get _title => work.collection ? (member?.$1 ?? '') : work.title;

  @override
  void initState() {
    super.initState();
    rmarks.load().then((_) { if (mounted) setState(() {}); });
    _restore();
  }

  @override
  void dispose() {
    asfarFocusMode.value = false;
    super.dispose();
  }

  String _passage(JSeg s) => 'jewish|${_title.isEmpty ? work.title : _title}|${leaf?.label ?? ''}|${s.n}';

  Widget _markedText(JSeg s, {required bool hebrew, required bool rtl, double? size, Color? color}) => readerMarkText(
        text: s.text,
        style: TextStyle(fontFamily: hebrew ? 'AsfarHebrew' : null, fontSize: size ?? fs, height: 1.9, color: color ?? AsfarPalette.text),
        passage: _passage(s),
        store: rmarks,
        highlightMode: hlMode,
        activeColor: hlColor,
        rtl: rtl,
        refLabel: '${_title.isEmpty ? work.title : _title} · ${_num(s.n)}',
        onChanged: () async {
          setState(() {});
          await rmarks.pruneNotes(_passage(s));
        },
        onOpenNote: (k, label) async {
          await showReaderMarkNote(context, noteKey: k, refLabel: label, verseText: s.text);
          if (mounted) setState(() {});
        },
      );

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    fs = p.getDouble('asfar_jewish_fs') ?? 18;
    langMode = p.getString('asfar_jewish_lang') ?? 'he';
    try {
      final m = jsonDecode(p.getString('asfar_jewish_pos') ?? '{}') as Map<String, dynamic>;
      final w = jewishWorks.where((x) => x.id == m['w']);
      if (w.isNotEmpty) {
        work = w.first;
        group = work.group;
        if (work.collection) {
          final ms = (jewishCollections[work.id] ?? []).where((x) => x.$1 == m['m']);
          member = ms.isNotEmpty ? ms.first : null;
        }
        await _openWork(wantLeaf: m['l'] as String?, wantVer: m['v'] as String?, wantSec: (m['s'] as num?)?.toInt());
        return;
      }
    } catch (_) {}
    await _openWork();
  }

  Future<void> _savePos() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('asfar_jewish_pos', jsonEncode({'w': work.id, 'm': member?.$1, 'l': leaf?.ref, 'v': ver?.key, 's': sec}));
  }

  Future<void> _openWork({String? wantLeaf, String? wantVer, int? wantSec}) async {
    if (work.collection && member == null) {
      setState(() { loading = false; leaves = []; leaf = null; vers = []; ver = null; segs = []; error = null; });
      return;
    }
    setState(() { loading = true; error = null; segs = []; });
    try {
      final ls = await repo.leaves(_title);
      if (ls.isEmpty) {
        setState(() { loading = false; leaves = []; leaf = null; error = 'هذا العمل غير متوفر في Sefaria حاليًا.'; });
        return;
      }
      final vs = await repo.versions(_title);
      if (!mounted) return;
      leaves = ls;
      leaf = ls.firstWhere((x) => x.ref == wantLeaf, orElse: () => ls.first);
      vers = vs;
      ver = vs.isEmpty ? null : vs.firstWhere((x) => x.key == wantVer, orElse: () => vs.first);
      sec = wantSec ?? leaf!.firstIndex;
      if (ver == null) {
        setState(() { loading = false; error = 'لا توجد نسخ متاحة لهذا العمل.'; });
        return;
      }
      await _loadText();
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر الاتصال بـ Sefaria. تحقق من الاتصال ثم أعد المحاولة.'; });
    }
  }

  /// The page's default edition per language: the source (he/arc) edition for عبري, the first English one for إنجليزي.
  JVersion? _verFor(String lang) {
    if (lang == 'he') {
      for (final x in vers) { if (x.isSource && (x.lang == 'he' || x.lang == 'arc')) return x; }
      for (final x in vers) { if (x.lang == 'he' || x.lang == 'arc') return x; }
      return null;
    }
    for (final x in vers) { if (x.lang == 'en') return x; }
    return null;
  }

  Future<void> _setLangMode(String m) async {
    if (m == langMode) return;
    setState(() {
      langMode = m;
      if (m == 'he') { ver = _verFor('he') ?? ver; ver2 = null; segs2 = []; }
      if (m == 'en') { ver = _verFor('en') ?? ver; ver2 = null; segs2 = []; }
      if (m == 'both') { ver = _verFor('he') ?? ver; ver2 = _verFor('en'); }
    });
    final p = await SharedPreferences.getInstance();
    await p.setString('asfar_jewish_lang', m);
    _loadText();
  }

  Future<void> _loadText() async {
    final l = leaf, v = ver;
    if (l == null || v == null) return;
    setState(() { loading = true; error = null; });
    try {
      saved = leaves.length == 1 ? await JewishRepo.savedFor(_title, v) : null;
      final s = await repo.section(l, sec, v, saved: saved, workTitle: _title);
      List<JSeg> s2 = const [];
      final v2 = langMode == 'both' ? ver2 : null;
      if (v2 != null) {
        final saved2 = leaves.length == 1 ? await JewishRepo.savedFor(_title, v2) : null;
        s2 = await repo.section(l, sec, v2, saved: saved2, workTitle: _title);
      }
      if (!mounted) return;
      setState(() { segs = s; segs2 = s2; loading = false; });
      _savePos();
      Reminders.setLastReading('${work.collection ? _title : work.nameAr} ${l.depth > 1 ? l.sectionLabel(sec) : ''}'.trim());
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر تحميل هذا القسم. تحقق من الاتصال ثم أعد المحاولة.'; });
    }
  }

  int? get _last => leaf == null || leaf!.depth <= 1 ? 0 : (leaf!.count == null ? null : leaf!.count! - 1);

  void _step(int d) {
    final n = sec + d;
    if (leaf == null || n < leaf!.firstIndex) return;
    final last = _last;
    if (last != null && n > last) return;
    sec = n;
    _loadText();
  }

  Future<void> _setFs(double v) async {
    setState(() => fs = v.clamp(14, 30));
    final p = await SharedPreferences.getInstance();
    await p.setDouble('asfar_jewish_fs', fs);
  }

  Future<T?> _sheet<T>(List<(String, T)> items, {bool search = false}) => showModalBottomSheet<T>(
        context: context,
        backgroundColor: AsfarPalette.card,
        isScrollControlled: true,
        builder: (c) {
          var q = '';
          return StatefulBuilder(builder: (c, set) {
            final list = q.isEmpty ? items : [for (final i in items) if (i.$1.toLowerCase().contains(q.toLowerCase())) i];
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (search)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                        child: TextField(
                          onChanged: (v) => set(() => q = v),
                          style: TextStyle(color: AsfarPalette.text, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'بحث', hintStyle: TextStyle(color: AsfarPalette.muted),
                            filled: true, fillColor: AsfarPalette.inset, isDense: true,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                          ),
                        ),
                      ),
                    Flexible(
                      child: ListView(shrinkWrap: true, children: [
                        for (final i in list) ListTile(title: Text(i.$1, style: TextStyle(color: AsfarPalette.text, fontSize: 14)), onTap: () => Navigator.pop(c, i.$2)),
                      ]),
                    ),
                  ]),
                ),
              ),
            );
          });
        },
      );

  Widget _field(String t, VoidCallback f, {double? w}) => GestureDetector(
        onTap: f,
        child: Container(
          width: w, height: 44, padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
          ]),
        ),
      );

  Widget _nav(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: f == null ? AsfarPalette.card : AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );

  Widget _pill(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 52, height: 40, alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
      );

  Widget _hlPill() => GestureDetector(
        onTap: () => setState(() => hlMode = !hlMode),
        child: Container(
          height: 40, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
          decoration: BoxDecoration(color: hlMode ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text('تمييز', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: hlMode ? AsfarPalette.onAccent : AsfarPalette.text)),
        ),
      );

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

  String _verLabel(JVersion v) => '${_lang(v.lang)} · ${v.title}';

  /// The page's header language toggle: عبري / إنجليزي / الاثنين.
  Widget _langToggle() {
    const modes = [('he', 'عبري'), ('en', 'إنجليزي'), ('both', 'الاثنين')];
    return Container(
      height: 40,
      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final m in modes)
          GestureDetector(
            onTap: () => _setLangMode(m.$1),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: langMode == m.$1 ? AsfarPalette.text : null, borderRadius: BorderRadius.circular(999)),
              child: Text(m.$2, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: langMode == m.$1 ? AsfarPalette.bg : AsfarPalette.muted)),
            ),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = leaf, v = ver;
    final canPrev = l != null && sec > l.firstIndex;
    final last = _last;
    final canNext = l != null && (last == null || sec < last) && segs.isNotEmpty;
    final rtl = v == null ? true : v.direction == 'rtl';
    final hebrew = v != null && (v.lang == 'he' || v.lang == 'arc');
    return focusScope(ValueListenableBuilder<bool>(valueListenable: asfarFocusMode, builder: (ctx, focus, _) => ListView(padding: EdgeInsets.fromLTRB(16, focus ? 56 : 23, 16, 20), children: [
      if (!focus) SizedBox(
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
          Text('التقليد اليهودي', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      if (!focus) const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _pill('−', () => _setFs(fs - 1)),
        Text(arabicDigits(fs.round()), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        _pill('+', () => _setFs(fs + 1)),
        _langToggle(),
        if (!focus) focusButton(),
        _hlPill(),
        if (hlMode)
          for (final c in ReaderMarks.colorOrder) _swatch(c),
      ]),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          SizedBox(
            height: 36,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final x in jewishGroups) ...[
                GestureDetector(
                  onTap: () {
                    if (x == group) return;
                    setState(() { group = x; work = _inGroup(x).first; member = null; });
                    _openWork();
                  },
                  child: Container(
                    height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                    decoration: BoxDecoration(color: x == group ? AsfarPalette.text : null, borderRadius: BorderRadius.circular(999), border: x == group ? null : Border.all(color: AsfarPalette.border)),
                    child: Text(x, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: x == group ? AsfarPalette.bg : AsfarPalette.muted)),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ]),
          ),
          const SizedBox(height: 10),
          _field(work.nameAr, () async {
            final w = await _sheet<JewishWork>([for (final x in _inGroup(group)) (x.nameAr, x)], search: true);
            if (w != null) { work = w; member = null; _openWork(); }
          }),
          if (work.collection) ...[
            const SizedBox(height: 10),
            _field(member?.$1 ?? 'اختر العمل', () async {
              final ms = jewishCollections[work.id] ?? [];
              final m = await _sheet<(String, String)>([for (final x in ms) (x.$2.isEmpty ? x.$1 : '${x.$1} · ${x.$2}', x)], search: true);
              if (m != null) { member = m; _openWork(); }
            }),
          ],
          if (leaves.length > 1) ...[
            const SizedBox(height: 10),
            _field(leaf?.label ?? '', () async {
              final x = await _sheet<JLeaf>([for (final k in leaves) (k.label, k)], search: true);
              if (x != null) { leaf = x; sec = x.firstIndex; _loadText(); }
            }),
          ],
          if (vers.isNotEmpty) ...[
            const SizedBox(height: 10),
            _field(v == null ? '' : _verLabel(v), () async {
              final x = await _sheet<JVersion>([for (final k in vers) (_verLabel(k), k)], search: true);
              if (x != null) {
                if (langMode == 'both' && x.lang == 'en') { ver2 = x; } else { ver = x; if (langMode != 'both') langMode = (x.lang == 'en') ? 'en' : 'he'; }
                SharedPreferences.getInstance().then((p) => p.setString('asfar_jewish_lang', langMode));
                _loadText();
              }
            }),
          ],
          if (l != null && l.depth > 1) ...[
            const SizedBox(height: 10),
            _field(l.talmud ? 'الصفحة ${l.sectionLabel(sec)}' : 'القسم ${arabicDigits(sec + 1)}', () async {
              final n = l.count ?? 60;
              final x = await _sheet<int>([for (var k = l.firstIndex; k < n; k++) (l.talmud ? 'الصفحة ${l.sectionLabel(k)}' : 'القسم ${arabicDigits(k + 1)}', k)]);
              if (x != null) { sec = x; _loadText(); }
            }),
          ],
        ]),
      ),
      const SizedBox(height: 10),
      Text(saved != null ? 'محفوظ على الجهاز' : 'يُقرأ مباشرة من Sefaria', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (work.collection && member == null) Text('اختر العمل من القائمة أعلاه.', style: TextStyle(color: AsfarPalette.muted)),
          if (loading) Center(child: Padding(padding: const EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
          if (error != null) Text(error!, style: TextStyle(color: AsfarPalette.muted)),
          if (!loading && error == null && v != null) ...[
            if (segs.isEmpty) Text('لا يوجد نص في هذا القسم لهذه النسخة.', style: TextStyle(color: AsfarPalette.muted)),
            if (langMode == 'both' && ver2 == null)
              Text('لا توجد نسخة إنجليزية لهذا العمل.', style: TextStyle(color: AsfarPalette.muted))
            else if (langMode == 'both')
              for (var i = 0; i < (segs.length > segs2.length ? segs.length : segs2.length); i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 34, child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(i < segs.length && segs[i].n.isNotEmpty ? _num(segs[i].n) : (i < segs2.length ? _num(segs2[i].n) : ''), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AsfarPalette.accent)))),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (i < segs.length)
                        Directionality(
                          textDirection: TextDirection.rtl,
                          child: SizedBox(width: double.infinity, child: _markedText(segs[i], hebrew: true, rtl: true)),
                        ),
                      if (i < segs2.length)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: SizedBox(width: double.infinity, child: Text(segs2[i].text, style: TextStyle(fontSize: fs - 2, height: 1.8, color: AsfarPalette.muted))),
                          ),
                        ),
                    ])),
                  ]),
                )
            else
              for (final s in segs)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Directionality(
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (s.n.isNotEmpty) SizedBox(width: 34, child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(_num(s.n), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AsfarPalette.accent)))),
                      Expanded(child: _markedText(s, hebrew: hebrew, rtl: rtl)),
                    ]),
                  ),
                ),
            const SizedBox(height: 6),
            Text('المصدر: Sefaria · ${v.title}${v.license.isEmpty ? '' : ' · الترخيص: ${v.license}'}${langMode == 'both' && ver2 != null ? ' · ${ver2!.title}' : ''}', style: TextStyle(fontSize: 11.5, height: 1.6, color: AsfarPalette.muted)),
          ],
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: _nav(l != null && l.talmud ? 'الصفحة السابقة' : 'القسم السابق', canPrev ? () => _step(-1) : null)),
        const SizedBox(width: 6),
        Expanded(child: _nav(l != null && l.talmud ? 'الصفحة التالية' : 'القسم التالي', canNext ? () => _step(1) : null)),
      ]),
    ])));
  }
}

/// Downloads tab «التقليد اليهودي»: category headings, works hidden until "+", editions listed under each work.
class JewishDownloadsTab extends StatefulWidget {
  const JewishDownloadsTab({super.key});
  @override
  State<JewishDownloadsTab> createState() => _JewishDownloadsTabState();
}

class _JewishDownloadsTabState extends State<JewishDownloadsTab> {
  final repo = JewishRepo();
  final open = <String>{};
  final loaded = <String, ({List<JVersion> v, int leaves})>{};
  final failedLoad = <String>{};
  final saved = <String, JSaved>{}; // title|lang|version -> record
  final progress = <String, double?>{};
  final failed = <String>{};
  final failMsg = <String, String>{};
  final queue = <String>[];
  bool pumping = false;
  String search = '';

  String _k(String title, JVersion v) => '$title|${v.lang}|${v.title}';

  @override
  void initState() {
    super.initState();
    JewishRepo.saved().then((l) {
      if (mounted) setState(() { for (final s in l) { saved['${s.title}|${s.lang}|${s.versionTitle}'] = s; } });
    });
  }

  void _want(String title) {
    if (loaded.containsKey(title) || queue.contains(title)) return;
    queue.add(title);
    _pump();
  }

  Future<void> _pump() async {
    if (pumping) return;
    pumping = true;
    while (queue.isNotEmpty && mounted) {
      final t = queue.removeAt(0);
      try {
        final ls = await repo.leaves(t);
        final vs = ls.isEmpty ? <JVersion>[] : await repo.versions(t);
        if (mounted) setState(() => loaded[t] = (v: vs, leaves: ls.length));
      } catch (_) {
        if (mounted) setState(() => failedLoad.add(t));
      }
    }
    pumping = false;
  }

  Future<void> _get(String title, String nameAr, JVersion v) async {
    final key = _k(title, v);
    setState(() { progress[key] = null; failed.remove(key); });
    final nid = 400 + (key.hashCode.abs() % 500);
    await Notify.init();
    var last = -1;
    try {
      final rec = await repo.download(title, v, onProgress: (f) {
        if (mounted) setState(() => progress[key] = f);
        if (f != null) {
          final pct = (f * 100).round();
          if (pct != last && pct % 5 == 0) { last = pct; Notify.downloadProgress(nid, nameAr, f); }
        }
      });
      Notify.downloadDone(nid, nameAr);
      if (mounted) setState(() { progress.remove(key); saved[key] = rec; });
    } catch (e) {
      Notify.downloadFailed(nid, nameAr);
      if (mounted) setState(() { progress.remove(key); failed.add(key); failMsg[key] = dlErrorText(e); });
    }
  }

  Future<void> _del(String key) async {
    final s = saved[key];
    if (s == null) return;
    await JewishRepo.delete(s);
    if (mounted) setState(() => saved.remove(key));
  }

  Widget _chip(String t, Color c, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: c)),
      );

  Widget _plus(bool isOpen) => Container(
        width: 30, height: 30, alignment: Alignment.center,
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
        child: Text(isOpen ? '−' : '+', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
      );

  @override
  Widget build(BuildContext context) {
    final q = search.trim().toLowerCase();
    return Column(children: [
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(15),
        width: double.infinity,
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('التقليد اليهودي', style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 19, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip('${arabicDigits(jewishWorks.length)} عمل', AsfarPalette.muted, AsfarPalette.inset),
            _chip('نسخ محفوظة: ${arabicDigits(saved.length)}', AsfarPalette.accent, AsfarPalette.accent.withValues(alpha: .12)),
          ]),
          const SizedBox(height: 10),
           Text('النصوص من Sefaria مع ترخيص كل نسخة. أسفار غير تجارية فتُقبل الرخص غير التجارية (CC-BY-NC). يمكن القراءة مباشرة بدون تنزيل.',
              style: TextStyle(fontSize: 13, height: 1.7, color: AsfarPalette.muted)),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => search = v),
            style: TextStyle(color: AsfarPalette.text, fontSize: 14),
            decoration: InputDecoration(
              hintText: 'بحث في الأعمال', hintStyle: TextStyle(color: AsfarPalette.muted),
              filled: true, fillColor: AsfarPalette.inset, isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            ),
          ),
        ]),
      ),
      for (final g in jewishGroups) ..._group(g, q),
    ]);
  }

  List<Widget> _group(String g, String q) {
    final all = _inGroup(g);
    final items = q.isEmpty ? all : [for (final w in all) if (w.nameAr.toLowerCase().contains(q) || w.title.toLowerCase().contains(q)) w];
    if (items.isEmpty) return [];
    final isOpen = open.contains(g) || q.isNotEmpty;
    return [
      GestureDetector(
        onTap: () => setState(() { open.contains(g) ? open.remove(g) : open.add(g); }),
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          height: 52,
          decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
          child: Row(children: [
            Expanded(child: Text(g, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
            Text(arabicDigits(items.length), style: TextStyle(fontSize: 13, color: AsfarPalette.muted)),
            const SizedBox(width: 12),
            _plus(isOpen),
          ]),
        ),
      ),
      if (isOpen) for (final w in items) _work(w),
    ];
  }

  Widget _box(List<Widget> kids) => Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        padding: const EdgeInsets.all(14),
        width: double.infinity,
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: kids),
      );

  final openWork = <String>{};

  Widget _work(JewishWork w) {
    if (w.collection) {
      final ms = jewishCollections[w.id] ?? [];
      final isOpen = openWork.contains(w.id);
      return _box([
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() { isOpen ? openWork.remove(w.id) : openWork.add(w.id); }),
          child: Row(children: [
            Expanded(child: Text(w.nameAr, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
            Text('${arabicDigits(ms.length)} عمل', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
            const SizedBox(width: 10),
            _plus(isOpen),
          ]),
        ),
        const SizedBox(height: 6),
        Text('بطاقة مجموعة: النسخ تخص كل عمل من أعمالها على حدة.', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
        if (isOpen) for (final m in ms) _member(m),
      ]);
    }
    _want(w.title);
    return _box([
      Text(w.nameAr, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
      const SizedBox(height: 4),
      Text('${w.title} · نحو ${_num(w.mb.toString())} م.ب', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
      ..._versions(w.title, w.nameAr),
    ]);
  }

  Widget _member((String, String) m) {
    final isOpen = openWork.contains('m:${m.$1}');
    if (isOpen) _want(m.$1);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: AsfarPalette.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() { isOpen ? openWork.remove('m:${m.$1}') : openWork.add('m:${m.$1}'); }),
          child: Row(children: [
            Expanded(child: Text(m.$2.isEmpty ? m.$1 : '${m.$1} · ${m.$2}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            _plus(isOpen),
          ]),
        ),
        if (isOpen) ..._versions(m.$1, m.$1),
      ]),
    );
  }

  List<Widget> _versions(String title, String nameAr) {
    if (failedLoad.contains(title)) {
      return [const Padding(padding: EdgeInsets.only(top: 8), child: Text('تعذر جلب النسخ. تحقق من الاتصال.', style: TextStyle(fontSize: 12.5, color: Color(0xFFEF4444))))];
    }
    final info = loaded[title];
    if (info == null) return [Padding(padding: EdgeInsets.only(top: 8), child: Text('جارٍ جلب النسخ…', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)))];
    if (info.v.isEmpty) return [Padding(padding: EdgeInsets.only(top: 8), child: Text('غير متوفر في Sefaria حاليًا.', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)))];
    final canDl = info.leaves == 1;
    return [
      if (!canDl) Padding(padding: EdgeInsets.only(top: 8), child: Text('عمل مركّب من أقسام: يُقرأ مباشرة من Sefaria ولا يُنزَّل كاملًا.', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
      for (final v in info.v) _versionRow(title, nameAr, v, canDl),
    ];
  }

  Widget _versionRow(String title, String nameAr, JVersion v, bool canDl) {
    final key = _k(title, v);
    final p = progress.containsKey(key) ? progress[key] : -1.0;
    final busy = progress.containsKey(key);
    final s = saved[key];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${_lang(v.lang)} · ${v.title}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        if (v.license.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text('الترخيص: ${v.license}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        if (s != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text('الحجم ${_bytesLabel(s.bytes)}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
        if (failed.contains(key)) Padding(padding: const EdgeInsets.only(top: 4), child: Text('تعذر التنزيل: ${failMsg[key] ?? 'تحقق من الاتصال وأعد المحاولة.'}', style: const TextStyle(fontSize: 12.5, color: Color(0xFFEF4444)))),
        const SizedBox(height: 8),
        if (busy)
          Row(children: [
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(99), child: LinearProgressIndicator(value: p == null || p < 0 ? null : p, minHeight: 8, color: AsfarPalette.accent, backgroundColor: AsfarPalette.inset))),
            const SizedBox(width: 10),
            if (p != null && p >= 0) Text('${arabicDigits((p * 100).round())}٪', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
          ])
        else if (s != null)
          Row(children: [
            Text('تم التنزيل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
            const Spacer(),
            GestureDetector(onTap: () => _del(key), child: const Text('حذف', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFEF4444)))),
          ])
        else if (canDl)
          GestureDetector(
            onTap: () => _get(title, nameAr, v),
            child: Container(
              width: 90, height: 33, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Text('تنزيل', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
                const SizedBox(width: 8),
                svgIcon('dr_downloads', Colors.white, 16),
              ]),
            ),
          ),
      ]),
    );
  }
}
