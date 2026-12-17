import 'quran.dart' show AsfarGlyph;
import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/reminders.dart';
import '../core/theme.dart';
import '../core/reader_marks.dart';
import '../core/reading_positions.dart';
import 'dart:async';
import '../data/qtafsir.g.dart';
import '../data/qtafsir_repo.dart';
import '../data/quran_repo.dart';
import 'home.dart' show svgIcon;
import '../core/log.dart';
import '../core/num_safe.dart';

class QTafsirScreen extends StatefulWidget {
  final VoidCallback onSourceBack;
  const QTafsirScreen({super.key, required this.onSourceBack});
  @override
  State<QTafsirScreen> createState() => _QTafsirScreenState();
}

class _QTafsirScreenState extends State<QTafsirScreen> {
  final repo = QTafsirRepo();
  List<Surah> surahs = [];
  String slug = 'ar-tafsir-ibn-kathir';
  int s = 1, a = 1;
  String text = '';
  String? note, error;
  bool loading = true;
  double fs = 16;
  bool focusMode = false;
  // تمييز الكلمات (نظام المقارنة نفسه): زر تمييز ثم نقر الكلمات، وملاحظة مرتبطة بكل مدى.
  final rmarks = ReaderMarks('qtafsir');
  bool hlMode = false;
  String hlColor = 'yellow';

  String get _passage => 'qtafsir|$s|$a|$slug';

  // حفظ آخر موضع قراءة: التفسير والسورة والآية وموضع التمرير.
  final _scroll = ScrollController();
  Timer? _posDebounce;
  double _pendingOffset = 0;

  Future<void> _savePos() async {
    if (!_scroll.hasClients || surahs.isEmpty) return;
    await ReadingPositions.save('qtafsir', label: 'تفسير ${surahs[(s - 1).clamp(0, surahs.length - 1)].name} ${arabicDigits(a)}', offset: _scroll.offset, state: {'slug': slug, 's': s, 'a': a});
  }

  Future<void> _loadPos() async {
    final r = await ReadingPositions.load('qtafsir');
    final st = r?['state'];
    if (st is Map) {
      slug = (st['slug'] ?? slug).toString();
      s = asNumOrNull(st['s'])?.toInt() ?? 1;
      a = asNumOrNull(st['a'])?.toInt() ?? 1;
      _pendingOffset = asDouble(r!['offset']);
    }
  }

  void _applyPendingOffset() {
    final off = _pendingOffset;
    _pendingOffset = 0;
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

  Future<void> _setFs(double v) async {
    setState(() => fs = v.clamp(13, 26));
    final p = await SharedPreferences.getInstance();
    await p.setDouble('asfar_qtafsir_fs', fs);
  }

  Future<void> _loadFs() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getDouble('asfar_qtafsir_fs');
    if (v != null && mounted) setState(() => fs = v);
  }

  Widget _round(String t, VoidCallback? f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 32, height: 32, alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.card, shape: BoxShape.circle),
          child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
        ),
      );

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      _posDebounce?.cancel();
      _posDebounce = Timer(const Duration(milliseconds: 600), _savePos);
    });
    rmarks.load().then((_) { if (mounted) setState(() {}); });
    _loadFs();
    _loadPos().then((_) { if (mounted) _load(); });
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

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      if (surahs.isEmpty) surahs = await QuranRepo().surahs();
      if (a > surahs[s - 1].ayahCount) a = 1;
      final r = await repo.ayah(slug, s, a);
      if (!mounted) return;
      setState(() {
        loading = false;
        text = r.$1.isEmpty ? 'لا يوجد تعليق على هذه الآية في هذا الكتاب.' : r.$1;
        note = r.$3 ? 'هذا التعليق مشترك مع الآية ${arabicDigits(r.$2)} (المصدر يجمع عدة آيات في تعليق واحد).' : null;
      });
      Reminders.setLastReading('تفسير ${surahs[s - 1].name} ${arabicDigits(a)}');
      _applyPendingOffset();
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر تحميل التفسير. تحقق من الاتصال ثم أعد المحاولة.'; });
    }
  }

  Future<T?> _sheet<T>(List<(String, T)> items) => showLightMenuAtTap<T>(context, items);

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

  void _step(int d) {
    var ns = s, na = a + d;
    if (na < 1) { if (ns == 1) return; ns--; na = surahs[ns - 1].ayahCount; }
    else if (na > surahs[ns - 1].ayahCount) { if (ns == 114) return; ns++; na = 1; }
    s = ns; a = na;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final book = qTafsirBooks.firstWhere((b) => b.$1 == slug, orElse: () => qTafsirBooks.first);
    final cur = surahs.isEmpty ? null : surahs[s - 1];
    return ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      if (!focusMode) ...[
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
          Text('تفاسير القرآن الكريم', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: AsfarPalette.text, height: 1.6)),
        ]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          _field('${book.$2} · ${book.$3}', () async {
            final v = await _sheet<String>([for (final b in qTafsirBooks) ('${b.$2} · ${b.$3}', b.$1)]);
            if (v != null) { slug = v; _load(); }
          }),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _field(cur == null ? '' : '${arabicDigits(cur.number)}. ${cur.name}', () async {
              if (surahs.isEmpty) return;
              final v = await _sheet<int>([for (final x in surahs) ('${arabicDigits(x.number)}. ${x.name}', x.number)]);
              if (v != null) { s = v; a = 1; _load(); }
            })),
            const SizedBox(width: 10),
            _field('آية ${arabicDigits(a)}', () async {
              if (cur == null) return;
              final v = await _sheet<int>([for (var k = 1; k <= cur.ayahCount; k++) ('آية ${arabicDigits(k)}', k)]);
              if (v != null) { a = v; _load(); }
            }, w: 120),
          ]),
        ]),
      ),
      ],
      const SizedBox(height: 10),
      if (!focusMode)
        Row(children: [
          Expanded(
            child: Container(
              height: 38, padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(children: [
                // في وضع التمييز تظهر نقاط الألوان فنخفي التسمية حتى لا يتجاوز الصف حافة الشاشة.
                if (!hlMode) Text('حجم نص القراءة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                const Spacer(),
                _round('−', fs <= 13 ? null : () => _setFs(fs - 1)),
                SizedBox(width: 28, child: Center(child: Text(arabicDigits(fs.round()), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)))),
                _round('＋', fs >= 26 ? null : () => _setFs(fs + 1)),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() => hlMode = !hlMode),
            child: IntrinsicWidth(child: Container(
              height: 40, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
              decoration: BoxDecoration(color: hlMode ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text('تمييز', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: hlMode ? AsfarPalette.onAccent : AsfarPalette.text)),
            )),
          ),
          if (hlMode) ...[
            const SizedBox(width: 6),
            for (final c in ReaderMarks.colorOrder) Padding(padding: const EdgeInsets.only(left: 4), child: _swatch(c)),
          ],
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => setState(() => focusMode = true),
            child: Container(
              width: 40, height: 40, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: AsfarGlyph('focus', size: 20, stroke: 1.8),
            ),
          ),
        ])
      else
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: () => setState(() => focusMode = false),
            child: Container(
              width: 40, height: 40, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Icon(Icons.close_fullscreen, size: 20, color: AsfarPalette.text),
            ),
          ),
        ),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (loading) Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator(color: AsfarPalette.accent))),
          if (error != null) Text(error!, style: TextStyle(color: AsfarPalette.muted)),
          if (!loading && error == null)
            hlMode || rmarks.of(_passage).isNotEmpty
                ? readerMarkText(
                    text: text,
                    style: TextStyle(fontSize: fs, height: 1.9, color: AsfarPalette.text),
                    passage: _passage,
                    store: rmarks,
                    highlightMode: hlMode,
                    activeColor: hlColor,
                    refLabel: '${surahs.isNotEmpty ? surahs[s - 1].name : ''} : ${arabicDigits(a)}',
                    onChanged: () async {
                      setState(() {});
                      await rmarks.pruneNotes(_passage);
                    },
                    onOpenNote: (k, label) async {
                      await showReaderMarkNote(context, noteKey: k, refLabel: label, verseText: text);
                      if (mounted) setState(() {});
                    },
                  )
                : Text(text, style: TextStyle(fontSize: fs, height: 1.9, color: AsfarPalette.text)),
          if (note != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(note!, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: _nav('الآية السابقة', surahs.isEmpty || (s == 1 && a == 1) ? null : () => _step(-1))),
        const SizedBox(width: 6),
        Expanded(child: _nav('الآية التالية', surahs.isEmpty || (s == 114 && a == surahs[113].ayahCount) ? null : () => _step(1))),
      ]),
    ]);
  }
}
