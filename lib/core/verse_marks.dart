import 'at_insert.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/note_topics.dart';
import 'account_sync.dart';
import 'personal.dart';
import 'theme.dart';
import 'light_menu.dart';
import 'verse_audio.dart';
import '../core/log.dart';
import 'num_safe.dart';

/// Verse highlights and notes in the web's 0.11.0 formats so account sync carries them:
/// asfar_verse_highlights_v1 {noteKey: color}, asfar_verse_notes_v1 {noteKey: text},
/// asfar_verse_note_dates_v1 {noteKey: epochMillis}. noteKey is "version|book|chapter|verse".
class VerseMarks {
  VerseMarks._();

  /// اللوحة الواحدة لكل تمييز في التطبيق: المقارنة والتقليد اليهودي والكنسي
  /// والقرآن والكتاب المقدس تقرأ من هنا، فالشكل لا يختلف بين شاشة وأخرى.
  static const palette = <String, Color>{
    'yellow': Color(0xFFFACC15),
    'red': Color(0xFFEF4444),
    'green': Color(0xFF22C55E),
    'blue': Color(0xFF3B82F6),
    // «pink» بقي مفتاحًا محفوظًا كما هو، وقيمته صارت بنفسجيًا بطلب المستخدم:
    // كل تمييز محفوظ بالوردي يظهر بالبنفسجي بلا ترحيل بيانات.
    'pink': Color(0xFFA855F7),
  };

  /// شفافية التمييز الواحدة في التطبيق كله: ٧٥٪، بطلب المستخدم.
  static const highlightAlpha = .75;

  /// لون النص فوق التمييز: يُحسب من سطوع لون التمييز نفسه، فيبقى النص مقروءًا
  /// بدل أن يختفي فوق لون فاتح.
  static Color textOn(String? name) {
    final c = palette[name ?? ''] ?? const Color(0xFFFFD54F);
    return c.computeLuminance() > .5 ? const Color(0xFF111111) : const Color(0xFFFFFFFF);
  }

  /// لون التمييز الجاهز للرسم: اللوحة نفسها بالشفافية نفسها.
  static Color? hlColor(String? name) => name == null ? null : palette[name]?.withValues(alpha: highlightAlpha);

  /// خلفية النص المتدفق: اللون نفسه بالشفافية نفسها (TextSpan لا يرسم زوايا مستديرة).
  /// مشتقة من اللوحة والشفافية، فلا تبقى نسخة ثانية تُحرَّر وحدها.
  static final colors = <String, Color>{
    for (final e in palette.entries) e.key: e.value.withValues(alpha: highlightAlpha),
  };

  /// The page's verse popover shows exactly these four color buttons plus «إزالة».
  static const colorOrder = ['yellow', 'green', 'blue', 'red'];

  /// Swatch order in the note window (أصفر، أحمر، أخضر، أزرق).
  static const swatchOrder = ['yellow', 'red', 'green', 'blue'];

  /// لون الرقاقة هو **نفس** لون التمييز المرسوم، من اللوحة الواحدة بلا نسخة
  /// ثانية: كانت هنا درجات باهتة (أخضر ٠x69BE82) تُرسم أخضر مشبعًا (٠x22C55E)،
  /// فيختار المستخدم لونًا ويظهر غيره. الرقاقة الآن تُرسم بالشفافية نفسها فوق
  /// خلفية البطاقة، فما تراه هو ما يُرسم.
  static Color swatchColor(String name, Color background) {
    final c = palette[name];
    if (c == null) return background;
    return Color.alphaBlend(c.withValues(alpha: highlightAlpha), background);
  }

  /// لون رقم الآية صاحبة الملاحظة: اللون المعاكس للون الثيم المميز (يختلف حسب الثيم).
  static Color noteIndicator(Color accent) {
    final h = HSVColor.fromColor(accent);
    return h.withHue((h.hue + 180) % 360).toColor();
  }

  /// الأسماء القديمة أو الغريبة تُقرأ على أقرب لون في اللوحة، فلا يرجع تمييز
  /// محفوظ بشكل قديم أو بلا لون.
  static String normalizeColor(String? name) {
    if (name == null) return 'yellow';
    final n = name.trim().toLowerCase();
    if (palette.containsKey(n)) return n;
    if (n.contains('yellow') || n.contains('amber')) return 'yellow';
    if (n.contains('red')) return 'red';
    if (n.contains('green')) return 'green';
    if (n.contains('blue')) return 'blue';
    if (n.contains('pink') || n.contains('rose')) return 'pink';
    return 'yellow';
  }

  static Future<Map<String, String>> highlights() async {
    final raw = (await SharedPreferences.getInstance()).getString(Personal.highlightsKey);
    if (raw == null) return {};
    try {
      // الترحيل عند القراءة: أي اسم لون قديم أو غريب يُرد إلى اللوحة الحالية.
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: normalizeColor('${e.value}')};
    } catch (_) {
      return {};
    }
  }

  static Future<Map<String, String>> notes() async {
    final raw = (await SharedPreferences.getInstance()).getString(Personal.notesKey);
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  static Future<void> setHighlight(String key, String? color) async {
    final p = await SharedPreferences.getInstance();
    final m = await highlights();
    if (color == null || color == 'none') {
      m.remove(key);
    } else {
      m[key] = color;
    }
    await p.setString(Personal.highlightsKey, jsonEncode(m));
    Personal.bump();
    AccountSync.poke();
  }

  /// Empty or null text deletes the note, like the page.
  static Future<void> setNote(String key, String? text) async {
    final p = await SharedPreferences.getInstance();
    final notesMap = await notes();
    final dates = <String, int>{};
    final rawD = p.getString(Personal.noteDatesKey);
    if (rawD != null) {
      try {
        dates.addAll({for (final e in (jsonDecode(rawD) as Map).entries) e.key as String: asInt(e.value)});
      } catch (e) { quietCatch(e); }
    }
    if (text == null || text.trim().isEmpty) {
      notesMap.remove(key);
      dates.remove(key);
    } else {
      notesMap[key] = text.trim();
      dates[key] = DateTime.now().millisecondsSinceEpoch;
    }
    await p.setString(Personal.notesKey, jsonEncode(notesMap));
    await p.setString(Personal.noteDatesKey, jsonEncode(dates));
    Personal.bump();
    AccountSync.poke();
  }

  // ---- notes meta (asfar_notes_meta_v45): { drafts, history, topics, groups } -- other fields preserved ----

  static Future<Map<String, dynamic>> _meta() async {
    final raw = (await SharedPreferences.getInstance()).getString(NoteTopics.metaKey);
    Map<String, dynamic> m = {};
    if (raw != null) {
      try {
        final d = jsonDecode(raw);
        if (d is Map) m = Map<String, dynamic>.from(d);
      } catch (e) { quietCatch(e); }
    }
    for (final k in ['drafts', 'history', 'topics', 'groups']) {
      if (m[k] is! Map) m[k] = <String, dynamic>{};
    }
    return m;
  }

  static Future<void> _putMeta(Map<String, dynamic> m) async => (await SharedPreferences.getInstance()).setString(NoteTopics.metaKey, jsonEncode(m));

  /// The page's remember(): the previous text goes to history (last 8, no consecutive duplicates).
  static void _remember(Map<String, dynamic> meta, String k, String old) {
    final h = Map<String, dynamic>.from(meta['history'] as Map);
    final list = [...((h[k] as List?) ?? const [])];
    if (list.isEmpty || (list.last as Map)['text'] != old) list.add({'text': old, 'at': DateTime.now().millisecondsSinceEpoch});
    h[k] = list.length > 8 ? list.sublist(list.length - 8) : list;
    meta['history'] = h;
  }

  /// The page's commit(): saves the text for the note and every position linked to it
  /// (meta.groups), records history, copies the tags to the linked positions, drops the draft.
  /// Empty text deletes the note.
  static Future<void> saveNote(String key, String text) async {
    final meta = await _meta();
    final cur = await notes();
    final groups = meta['groups'] as Map;
    final linked = <String>{key, ...((groups[key] as List?)?.map((e) => '$e') ?? const <String>[])};
    final tags = await NoteTopics.tags(key);
    for (final ref in linked) {
      _remember(meta, ref, cur[ref] ?? '');
      await setNote(ref, text);
      if (ref != key) await NoteTopics.setTags(ref, text.trim().isEmpty ? [] : tags);
    }
    (meta['drafts'] as Map).remove(key);
    final fresh = await _meta(); // setTags may have written topics: merge, keep ours for history/drafts
    meta['topics'] = fresh['topics'];
    await _putMeta(meta);
    if (text.trim().isEmpty) await NoteTopics.removeNote(key);
  }

  static Future<void> _saveDraft(String key, String text) async {
    final meta = await _meta();
    (meta['drafts'] as Map)[key] = {'text': text, 'at': DateTime.now().millisecondsSinceEpoch};
    await _putMeta(meta);
  }

  /// The page's template menu (notes46-templates).
  static const noteTemplates = <List<String>>[
    ['اقتباس', '> نص الشاهد\n'],
    ['قائمة', '\n• فكرة\n• فكرة\n'],
    ['تمييز', '==مصطلح=='],
    ['فاصل', '\n────────\n'],
    ['مقارنة ترجمات', '\nالترجمة الأولى:\nالترجمة الثانية:\nأوجه الاتفاق:\nأوجه الاختلاف:\n'],
    ['ملحوظة لغوية', '\nالمصطلح:\nالجذر/المعنى:\nالشاهد المعجمي:\nالنتيجة:\n'],
    ['شاهد وإشكال ورد', '\nنص الشاهد:\nالملاحظة/الإشكال:\nالرد/الاعتراض:\nالمرجع المقابل:\n'],
    ['ملخص فكرة', '\nالفكرة:\nالأدلة:\nالخلاصة:\n'],
  ];

  /// The page's verse-actions popover (#verse-action-popover): a floating card dragged by its
  /// title bar. Header «العدد N» + reference + ✕; «تمييز:» with the four colors (+ إزالة);
  /// «التصنيف ▾» (searchable multi-select of fixed + custom topics, with «إضافة تصنيف جديد»)
  /// and ✎ to edit an existing note; the icon row (تفسير، اللغة الأصلية، الشواهد النصية،
  /// مراجع مرتبطة، تفسير القرآن، ＋ مجموعة توازٍ، قالب جاهز، سجل التعديلات، ربط مواضع، نسخ);
  /// a ~170px note field; full-width «حفظ الملاحظة» and «حذف الملاحظة».
  /// Each icon-row button appears only when its callback is passed (the screen owns navigation).
  static Future<void> showActions(
    BuildContext context,
    String key,
    String refLabel, {
    String? bookName,
    int? chapter,
    int? verse,
    String? versionName,
    VoidCallback? onChanged,
    VoidCallback? onCommentary,
    VoidCallback? onInterlinear,
    VoidCallback? onWitnesses,
    VoidCallback? onRelatedRefs,
    VoidCallback? onQuranTafsir,
    VoidCallback? onParallelSet,
    VoidCallback? onDiffTable,
    VoidCallback? onPlayChapter,
    String? headerTitle,
    bool showHighlight = true,
    /// لون التمييز الحالي حين لا يكون في مخزن VerseMarks (تمييزات أقسام
    /// القراءة محفوظة في ReaderMarks).
    String? highlightOverride,
    /// كتابة اللون في مخزن الشاشة نفسها؛ غيابه يعني المخزن العام.
    Future<void> Function(String? color)? onSetColor,
    /// مرشحو الشواهد حين تبنيها الشاشة محليًا (القرآن): تُعرض في منتقي واحد
    /// داخل البطاقة ويُدرج المختار في نص الملاحظة نفسه.
    Future<List<Map<String, String>>> Function()? witnessCandidates,
    /// اسم زر الصوت حين يختلف عن «صوت الإصحاح» (القرآن: «تلاوة الآية»).
    String? playLabel,
  }) async {
    final hi = await highlights();
    final notesMap = await notes();
    final meta = await _meta();
    final draft = (meta['drafts'] as Map)[key];
    final saved = notesMap[key] ?? '';
    final draftText = draft is Map && draft['text'] is String && draft['text'] != saved ? draft['text'] as String : null;
    if (!context.mounted) return;
    final verseNo = verse != null ? '$verse' : key.split('|').last;
    await showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (c, _, __) => _VerseActionCard(
        noteKey: key,
        refLabel: refLabel + (versionName != null ? ' · $versionName' : ''),
        verseNo: verseNo,
        highlight: highlightOverride ?? hi[key],
        savedNote: saved,
        draftText: draftText,
        onChanged: onChanged,
        onCommentary: onCommentary,
        onInterlinear: onInterlinear,
        onWitnesses: onWitnesses,
        onRelatedRefs: onRelatedRefs,
        onQuranTafsir: onQuranTafsir,
        onParallelSet: onParallelSet,
        onDiffTable: onDiffTable,
        onPlayChapter: onPlayChapter,
        headerTitle: headerTitle,
        showHighlight: showHighlight,
        highlightOverride: highlightOverride,
        onSetColor: onSetColor,
        witnessCandidates: witnessCandidates,
        playLabel: playLabel,
      ),
    );
  }

  static String arabicNum(String n) {
    const ar = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return n.split('').map((c) => int.tryParse(c) != null ? ar[(int.tryParse(c) ?? 0)] : c).join();
  }
}

class _VerseActionCard extends StatefulWidget {
  final String noteKey, refLabel, verseNo, savedNote;
  final String? highlight, draftText, headerTitle;
  final bool showHighlight;
  final String? highlightOverride;
  final Future<void> Function(String? color)? onSetColor;
  final Future<List<Map<String, String>>> Function()? witnessCandidates;
  final String? playLabel;
  final VoidCallback? onChanged, onCommentary, onInterlinear, onWitnesses, onRelatedRefs, onQuranTafsir, onParallelSet, onDiffTable, onPlayChapter;
  const _VerseActionCard({
    required this.noteKey,
    required this.refLabel,
    required this.verseNo,
    required this.savedNote,
    this.highlight,
    this.draftText,
    this.onChanged,
    this.onCommentary,
    this.onInterlinear,
    this.onWitnesses,
    this.onRelatedRefs,
    this.onQuranTafsir,
    this.onParallelSet,
    this.onDiffTable,
    this.onPlayChapter,
    this.headerTitle,
    this.highlightOverride,
    this.onSetColor,
    this.witnessCandidates,
    this.playLabel,
    this.showHighlight = true,
  });

  @override
  State<_VerseActionCard> createState() => _VerseActionCardState();
}

class _VerseActionCardState extends State<_VerseActionCard> {
  late final RichNoteController note = RichNoteController(raw: widget.draftText ?? widget.savedNote);
  Offset? pos; // top-left of the card, set on first layout, moved by dragging the title bar
  bool editing = false; // false: the saved note is shown as text with ✎
  bool dirty = false;
  bool closing = false;
  String? status;
  List<String> tags = [];
  List<String> allTopics = [];

  @override
  void initState() {
    super.initState();
    // النافذة تفتح مختصرة دائمًا في كل الأقسام: محتوى الملاحظة وشارة «محفوظ»
    // وقلم. الأدوات (الألوان والتصنيف وصف الأيقونات وحفظ وحذف) لا تظهر إلا
    // بعد ضغط القلم أو بدء الكتابة.
    editing = false;
    dirty = widget.draftText != null;
    if (dirty) status = 'استُعيدت المسودة المحفوظة';
    note.addListener(() {
      if (!dirty && note.text != widget.savedNote) dirty = true;
    });
    _loadTags();
  }

  Future<void> _loadTags() async {
    final t = await NoteTopics.tags(widget.noteKey);
    final a = await NoteTopics.all();
    if (mounted) setState(() {
      tags = t;
      allTopics = a;
    });
  }

  /// Leaves a draft behind when the text was changed and not saved (the page's draft()).
  Future<void> _close() async {
    if (closing) return;
    closing = true;
    if (dirty && note.text != widget.savedNote) await VerseMarks._saveDraft(widget.noteKey, note.text);
    if (mounted) Navigator.of(context).pop();
  }

  void _closeThen(VoidCallback? f) {
    Navigator.of(context).pop();
    f?.call();
  }

  Future<void> _color(String name) async {
    final off = widget.highlight == name;
    final next = off ? null : name;
    if (widget.onSetColor != null) {
      // تمييز أقسام القراءة: يُكتب في مخزنها (ReaderMarks) لا في المخزن العام.
      await widget.onSetColor!(next);
    } else {
      await VerseMarks.setHighlight(widget.noteKey, next ?? 'none');
    }
    widget.onChanged?.call();
    if (mounted) Navigator.of(context).pop(); // the page closes the popover after a color
  }

  Future<void> _save() async {
    await VerseMarks.saveNote(widget.noteKey, note.text);
    widget.onChanged?.call();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await _confirm('حذف الملاحظة؟ آخر نسخة ستظل في سجل التعديلات.');
    if (ok != true) return;
    note.text = '';
    await _save();
  }

  Future<bool?> _confirm(String body) => showDialog<bool>(
        context: context,
        builder: (c) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AsfarPalette.card,
            title: Text('تأكيد', style: TextStyle(color: AsfarPalette.text, fontWeight: FontWeight.w800, fontSize: 16)),
            content: Text(body, style: TextStyle(color: AsfarPalette.text, height: 1.6)),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: Text('إلغاء', style: TextStyle(color: AsfarPalette.muted))),
              TextButton(onPressed: () => Navigator.pop(c, true), child: Text('متابعة', style: TextStyle(color: AsfarPalette.accentText))),
            ],
          ),
        ),
      );

  void _insert(String text) {
    note.insertRaw(text);
    setState(() {
      editing = true;
      dirty = true;
    });
  }

  Future<void> _topics() async {
    final search = TextEditingController();
    final add = TextEditingController();
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black26,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (c, setD) {
          final shown = ([...allTopics]..sort((a, b) => a.compareTo(b))).where((t) => t.contains(search.text)).toList();
          return Dialog(
            backgroundColor: AsfarPalette.card,
            insetPadding: const EdgeInsets.all(20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320, maxHeight: 460),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: search, onChanged: (_) => setD(() {}), style: TextStyle(color: AsfarPalette.text, fontSize: 13), decoration: const InputDecoration(hintText: 'بحث في التصنيفات', isDense: true)),
                  const SizedBox(height: 6),
                  Flexible(
                    child: ListView(shrinkWrap: true, children: [
                      for (final t in shown)
                        InkWell(
                          onTap: () async {
                            await NoteTopics.toggle(widget.noteKey, t);
                            final nt = await NoteTopics.tags(widget.noteKey);
                            setD(() => tags = nt);
                            if (mounted) setState(() => tags = nt);
                            AccountSync.poke();
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                            margin: const EdgeInsets.only(bottom: 3),
                            decoration: BoxDecoration(color: tags.contains(t) ? AsfarPalette.accent.withOpacity(.16) : AsfarPalette.inset, borderRadius: BorderRadius.circular(9)),
                            child: Text((tags.contains(t) ? '✓ ' : '') + t, style: TextStyle(fontSize: 13, color: AsfarPalette.text)),
                          ),
                        ),
                    ]),
                  ),
                  Divider(color: AsfarPalette.border),
                  Row(children: [
                    Expanded(child: TextField(controller: add, style: TextStyle(color: AsfarPalette.text, fontSize: 12), decoration: const InputDecoration(hintText: 'إضافة تصنيف جديد...', isDense: true))),
                    const SizedBox(width: 6),
                    _btn('إضافة', () async {
                      final n = add.text.trim();
                      if (n.isEmpty) return;
                      await NoteTopics.addCustomTopic(n);
                      final a = await NoteTopics.all();
                      add.clear();
                      setD(() => allTopics = a);
                      if (mounted) setState(() => allTopics = a);
                    }),
                  ]),
                  const SizedBox(height: 6),
                  _btn('إغلاق', () => Navigator.pop(c)),
                ]),
              ),
            ),
          );
        }),
      ),
    );
    search.dispose();
    add.dispose();
  }

  Future<void> _templates() async {
    final v = await showLightMenuAtTap<String>(context, [for (final t in VerseMarks.noteTemplates) (t[0], t[1])]);
    if (v != null) _insert(v);
  }

  Future<void> _history() async {
    final meta = await VerseMarks._meta();
    final list = ([...(((meta['history'] as Map)[widget.noteKey] as List?) ?? const [])]).reversed.toList();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('آخر 8 تعديلات', style: TextStyle(color: AsfarPalette.text, fontSize: 16, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 320,
            child: list.isEmpty
                ? Text('لا توجد تعديلات سابقة', style: TextStyle(color: AsfarPalette.muted))
                : ListView(shrinkWrap: true, children: [
                    for (final Map it in list.cast<Map>())
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(DateTime.fromMillisecondsSinceEpoch(asInt(it['at'])).toString().substring(0, 16), style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
                          const SizedBox(height: 4),
                          Text((it['text'] as String?)?.isNotEmpty == true ? it['text'] as String : 'ملاحظة فارغة', style: TextStyle(fontSize: 13, color: AsfarPalette.text, height: 1.6)),
                          const SizedBox(height: 6),
                          _btn('استعادة', () {
                            note.text = (it['text'] as String?) ?? '';
                            setState(() {
                              editing = true;
                              dirty = true;
                            });
                            Navigator.pop(c);
                          }),
                        ]),
                      ),
                  ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text('إغلاق', style: TextStyle(color: AsfarPalette.accentText)))],
        ),
      ),
    );
  }

  /// «ربط مواضع»: one note key per line (version|book|chapter|verse); later edits save to all linked positions.
  Future<void> _link() async {
    final meta = await VerseMarks._meta();
    final cur = ((meta['groups'] as Map)[widget.noteKey] as List?)?.map((e) => '$e').toList() ?? [widget.noteKey];
    final ctl = TextEditingController(text: cur.join('\n'));
    String? err;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (c, setD) {
          return AlertDialog(
            backgroundColor: AsfarPalette.card,
            title: Text('ربط نفس النوتة بمواضع أخرى', style: TextStyle(color: AsfarPalette.text, fontSize: 15, fontWeight: FontWeight.w800)),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(err ?? 'مفتاح كل موضع في سطر، بنفس الصيغة أدناه. التعديلات التالية تُحفظ لكل المواضع المرتبطة.', style: TextStyle(fontSize: 12, color: err != null ? Colors.redAccent : AsfarPalette.muted, height: 1.6)),
                const SizedBox(height: 8),
                TextField(controller: ctl, maxLines: 6, style: TextStyle(color: AsfarPalette.text, fontSize: 12.5)),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: Text('إغلاق', style: TextStyle(color: AsfarPalette.muted))),
              TextButton(
                onPressed: () async {
                  final refs = <String>{widget.noteKey, ...ctl.text.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty)}.toList();
                  final bad = refs.any((x) {
                    final p = x.split('|');
                    if (p.length < 4) return true;
                    if (p[0] == 'quran') {
                      final b = int.tryParse(p[1]), n = int.tryParse(p[3]);
                      return b == null || b < 1 || b > 114 || n == null || n < 1;
                    }
                    return false;
                  });
                  if (bad) return setD(() => err = 'مرجع غير صالح. استخدم مفتاحًا كاملًا.');
                  final notesNow = await VerseMarks.notes();
                  if (refs.any((x) => x != widget.noteKey && (notesNow[x] ?? '').isNotEmpty && notesNow[x] != note.text.trim())) {
                    return setD(() => err = 'هناك نوتة مختلفة في موضع مختار. لن نستبدلها. اختر موضعًا فارغًا أو نسخة مطابقة.');
                  }
                  final m = await VerseMarks._meta();
                  final g = Map<String, dynamic>.from(m['groups'] as Map);
                  for (final r in refs) {
                    g[r] = refs;
                  }
                  m['groups'] = g;
                  await VerseMarks._putMeta(m);
                  if (c.mounted) Navigator.pop(c);
                  await _save();
                },
                child: Text('حفظ الروابط', style: TextStyle(color: AsfarPalette.accentText)),
              ),
            ],
          );
        }),
      ),
    );
    ctl.dispose();
  }

  Widget _btn(String label, VoidCallback f, {IconData? icon}) => GestureDetector(
        onTap: f,
        child: Container(
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 15, color: AsfarPalette.text), const SizedBox(width: 5)],
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
          ]),
        ),
      );

  /// زر أيقونة مربع صغير في صف الإجراءات (شكل الموقع).
  Widget _sqIcon(IconData icon, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 34,
          height: 34,
          margin: const EdgeInsetsDirectional.only(end: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, size: 17, color: AsfarPalette.text),
        ),
      );

  /// منتقي شواهد واحد داخل البطاقة: مرشحون من الشاشة، بحث، تحديد، ثم إدراج
  /// الشواهد المختارة في نص الملاحظة نفسها (كان في نافذة القرآن القديمة).
  Future<void> _witnessPicker() async {
    final f = widget.witnessCandidates;
    if (f == null) return;
    setState(() => status = 'جارٍ تجهيز الشواهد من النصوص المحفوظة…');
    List<Map<String, String>> cands;
    try {
      cands = await f();
    } catch (e) {
      quietCatch(e);
      if (mounted) setState(() => status = 'تعذر تجهيز الشواهد الآن. أعد المحاولة.');
      return;
    }
    if (!mounted) return;
    setState(() => status = null);
    final q = TextEditingController();
    final sel = <String, Map<String, String>>{};
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final nq = q.text.trim();
        final shown = [
          for (final x in cands)
            if (nq.isEmpty || '${x['text']} ${x['label']}'.contains(nq)) x,
        ];
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            backgroundColor: AsfarPalette.card,
            title: Text('ربط الشواهد والآيات', style: TextStyle(fontSize: 16, color: AsfarPalette.text)),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('مطابقة آلية بقواعد معلنة وليست إحالات موثقة. عدد المرشحين: ${VerseMarks.arabicNum('${cands.length}')}. يُعرض أول ١٠٠ مطابق.',
                    style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.6)),
                const SizedBox(height: 6),
                TextField(
                  controller: q,
                  onChanged: (_) => set(() {}),
                  style: TextStyle(color: AsfarPalette.text, fontSize: 13),
                  decoration: const InputDecoration(hintText: 'بحث في نص الشاهد أو مرجعه'),
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: ListView(shrinkWrap: true, children: [
                    for (final x in shown.take(100))
                      CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: sel.containsKey(x['token']),
                        onChanged: (v) => set(() {
                          if (v == true) {
                            sel[x['token']!] = x;
                          } else {
                            sel.remove(x['token']);
                          }
                        }),
                        title: Text('${x['label']}\n${x['text']}', style: TextStyle(fontSize: 13, color: AsfarPalette.text, height: 1.6)),
                      ),
                  ]),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: Text('إلغاء', style: TextStyle(color: AsfarPalette.muted))),
              TextButton(
                onPressed: sel.isEmpty
                    ? null
                    : () {
                        final add = sel.values.map((x) => '${x['token']}\n${x['text']}').join('\n\n');
                        note.text = (note.text.isEmpty ? '' : '${note.text}\n\n') + add;
                        setState(() => dirty = true);
                        Navigator.pop(c);
                      },
                child: Text('إدراج الشواهد المحددة', style: TextStyle(color: AsfarPalette.accentText)),
              ),
            ],
          ),
        );
      }),
    );
    q.dispose();
  }

  /// موضوع الموضع كما يسمّيه عنوان النافذة: «ملاحظة على الحديث» ← «الحديث».
  String get _subject {
    final t = widget.headerTitle;
    if (t == null) return 'هذا الموضع';
    final i = t.indexOf('على ');
    return i >= 0 ? t.substring(i + 4) : t;
  }

  /// شارة «محفوظ»: تظهر في وضع العرض حين للموضع ملاحظة محفوظة.
  Widget _savedBadge() => Container(
        margin: const EdgeInsetsDirectional.only(end: 8),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check_circle_outline, size: 13, color: AsfarPalette.muted),
          const SizedBox(width: 4),
          Text('محفوظ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
        ]),
      );

  /// زر الحفظ البرتقالي المدور في صف الإجراءات (شكل الموقع).
  Widget _saveBtn() => GestureDetector(
        onTap: _save,
        child: Container(
          width: 38,
          height: 38,
          margin: const EdgeInsetsDirectional.only(end: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.save_outlined, size: 19, color: AsfarPalette.onAccent),
        ),
      );

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = (mq.size.width - 16).clamp(240.0, 360.0);
    final full = mq.size.height - mq.viewInsets.bottom - mq.padding.top - 16;
    final maxH = mq.size.height * .75 < full ? mq.size.height * .75 : full;
    pos ??= Offset((mq.size.width - w) / 2, mq.padding.top + 56);
    final p = Offset(pos!.dx.clamp(4.0, (mq.size.width - w - 4).clamp(4.0, 9999.0)), pos!.dy.clamp(4.0, (mq.size.height - 120).clamp(4.0, 9999.0)));
    final highlight = widget.highlight;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Stack(children: [
        Positioned(
          left: p.dx,
          top: p.dy,
          width: w,
          child: Material(
            color: AsfarPalette.card,
            elevation: 14,
            borderRadius: BorderRadius.circular(18),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (maxH - p.dy + mq.padding.top).clamp(220.0, maxH)),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // title bar: drag handle
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (d) => setState(() => pos = p + d.delta),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(widget.headerTitle ?? 'العدد ${VerseMarks.arabicNum(widget.verseNo)}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                          Text(widget.refLabel, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
                        ]),
                      ),
                      GestureDetector(
                        onTap: _close,
                        child: Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
                          child: Text('✕', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        // ترتيب الموقع (بند ٣): المحرر أولًا، ثم سطر الحالة، ثم صف الإجراءات
                        // (حذف + حفظ برتقالي + ربط مواضع + ألوان التمييز الكامل للعدد)، ثم صفوف الأيقونات.
                        if (editing)
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 170),
                            child: AtInsertField(
                              controller: note,
                              minLines: 7,
                              style: TextStyle(color: AsfarPalette.text, fontSize: 14, height: 1.7),
                              decoration: const InputDecoration(hintText: 'اكتب ملاحظتك على هذا الموضع — اكتب @ لإدراج شاهد...'),
                            ),
                          )
                        else if (widget.savedNote.isEmpty)
                          GestureDetector(
                            onTap: () => setState(() => editing = true),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
                              child: Row(children: [
                                Icon(Icons.edit_note, size: 18, color: AsfarPalette.accentText),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text('اكتب ملاحظتك على $_subject',
                                      style: TextStyle(fontSize: 13.5, height: 1.7, color: AsfarPalette.muted)),
                                ),
                              ]),
                            ),
                          )
                        else
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                            child: SelectableText.rich(
                              AtInsert.noteSpans(widget.savedNote, onTokenTap: (t) => AtInsert.preview(context, t)) as TextSpan,
                              style: TextStyle(color: AsfarPalette.text, fontSize: 14, height: 1.7),
                            ),
                          ),
                        if (status != null)
                          Padding(padding: const EdgeInsets.only(top: 4), child: Text(status!, style: TextStyle(fontSize: 11, color: AsfarPalette.muted))),
                        const SizedBox(height: 8),
                        // الأيقونات لا تظهر إلا في وضع التعديل؛ في وضع العرض يظهر زر التعديل فقط.
                        if (!editing)
                          Row(children: [
                            if (widget.savedNote.isNotEmpty) _savedBadge(),
                            _sqIcon(Icons.edit_outlined, () => setState(() => editing = true)),
                          ])
                        else
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [
                            if (widget.savedNote.isNotEmpty)
                              _sqIcon(Icons.delete_outline, _delete),
                            _saveBtn(),
                            _sqIcon(Icons.link_outlined, _link),
                            const SizedBox(width: 4),
                            if (widget.showHighlight)
                            for (final name in VerseMarks.swatchOrder)
                              GestureDetector(
                                // ضغطة ثانية على اللون النشط تزيل التمييز (بدل رقاقة «إزالة»).
                                onTap: () => _color(highlight == name ? 'none' : name),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  margin: const EdgeInsetsDirectional.only(end: 4),
                                  decoration: BoxDecoration(
                                    color: VerseMarks.swatchColor(name, AsfarPalette.card),
                                    borderRadius: BorderRadius.circular(9),
                                    border: highlight == name ? Border.all(color: AsfarPalette.text, width: 2) : null,
                                  ),
                                ),
                              ),
                          ]),
                        ),
                        const SizedBox(height: 8),
                        // الأدوات (التصنيف وصف الأيقونات وقالب جاهز وسجل التعديلات
                        // والنسخ) لا تظهر في وضع العرض المختصر؛ مكانها وضع التعديل فقط.
                        if (editing)
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          _btn(tags.isEmpty ? 'التصنيف ▾' : 'التصنيف (${tags.length}) ▾', _topics),
                          if (widget.onPlayChapter != null)
                            _btn(widget.playLabel ?? 'صوت الإصحاح', () {
                              widget.onPlayChapter!();
                              final s = VerseAudio.instance.state.value;
                              setState(() => status = s.error ?? (s.credit.isEmpty ? 'جارٍ تشغيل الإصحاح من أوله…' : s.credit));
                            }, icon: Icons.headphones_outlined),
                          if (widget.onDiffTable != null) _btn('جدول الاختلافات', () => _closeThen(widget.onDiffTable), icon: Icons.table_chart_outlined),
                          if (widget.onCommentary != null) _btn('تفسير', () => _closeThen(widget.onCommentary), icon: Icons.menu_book_outlined),
                          if (widget.onQuranTafsir != null) _btn('تفسير القرآن', () => _closeThen(widget.onQuranTafsir), icon: Icons.nightlight_outlined),
                          if (widget.onRelatedRefs != null) _btn('مراجع مرتبطة', () => _closeThen(widget.onRelatedRefs), icon: Icons.link),
                          if (widget.onInterlinear != null) _btn('اللغة الأصلية', () => _closeThen(widget.onInterlinear), icon: Icons.translate),
                          if (widget.onWitnesses != null || widget.witnessCandidates != null)
                            _btn('الشواهد النصية', () => widget.witnessCandidates != null ? _witnessPicker() : _closeThen(widget.onWitnesses), icon: Icons.layers_outlined),
                          if (widget.onParallelSet != null) _btn('＋ مجموعة توازٍ', () => _closeThen(widget.onParallelSet), icon: Icons.add),
                          _btn('قالب جاهز ▾', _templates, icon: Icons.view_agenda_outlined),
                          _btn('سجل التعديلات', _history, icon: Icons.history),
                          _btn('نسخ', () {
                            Clipboard.setData(ClipboardData(text: '${widget.refLabel}\n${note.text}'.trim()));
                            setState(() => status = 'تم النسخ');
                          }, icon: Icons.copy_outlined),
                        ]),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
