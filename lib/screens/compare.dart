import 'quran.dart' show AsfarGlyph;
import 'church.dart' show focusExitButton;
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io' show SocketException;

import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import '../core/verse_marks.dart';
import '../core/hl_text.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/abd_inbound.dart';
import 'abd.dart' show AbdAttachment;
import '../core/account_sync.dart';
import '../core/nav_target.dart';
import '../core/reading_positions.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/extra_books.dart';
import '../data/compare_export.dart';
import '../data/dl_service.dart';
import '../data/downloader.dart' show dlErrorText;
import '../data/dl_catalog.dart';
import '../data/source_adapters.dart';
import '../data/translation_store.dart';
import 'lexical_card.dart';
import '../data/original_lang.dart' show bookCodes;
import '../data/quran_repo.dart' show arabicDigits, stripTashkeel;
import '../core/log.dart';
import '../core/num_safe.dart';

/// A translation entry in the comparison: the installed BibleVersion when the app has one,
/// otherwise a live-catalog (HelloAO) edition fetched straight from the API.
class CmpV {
  final String api, name, shortName, group, lang;
  final bool rtl;
  final BibleVersion? bv;
  final String? helloId;
  const CmpV(this.api, this.name, this.shortName, this.group, this.lang, this.rtl, {this.bv, this.helloId});
}

/// Verse-by-verse comparison across several translations. Translation names use the theme accent (user edit, Dec 1).
class CompareScreen extends StatefulWidget {
  final VoidCallback? onSendToAbd;
  /// فتح آية في قارئ الكتاب المقدس (يستعملها زر «الورود» في البطاقة اللغوية).
  final void Function(String code, int chapter, int verse)? onOpenBibleVerse;
  const CompareScreen({super.key, this.onSendToAbd, this.onOpenBibleVerse});
  @override
  State<CompareScreen> createState() => CompareScreenState();
}

class CompareScreenState extends State<CompareScreen> {
  final repo = BibleRepo();
  // The page's 0.11.0 defaults: SVD, Beblia LA, Beblia GNA, KJV.
  final selected = <String>{'SVD', 'BEBLIA_LA', 'BEBLIA_GNA', 'KJV'};
  // الفهرس الحي: 151 ترجمة (ثابتة + HelloAO) مجمعة بلغاتها، يتحدث بكاش 24 ساعة.
  final _cat = <String, CmpV>{};
  final _dlById = <String, DlVersion>{};
  final versErrors = <String, String>{};
  /// ترجمات لا تغطي هذا السفر/الأصحاح (ليست خطأ اتصال): بطاقة هادئة بلا زر إعادة.
  final versNA = <String, String>{};
  List<CmpV> catalog = [];
  Future<void>? _catFuture;
  final openGroups = <String>{};
  String versionFilter = '';
  static const _groupOrder = ['العربية', 'اللهجات العربية', 'الإنجليزية', 'الفرنسية', 'الألمانية', 'اليونانية', 'العبرية', 'اللاتينية', 'السريانية', 'المخطوطات', 'الهندية', 'الصينية', 'الإيطالية', 'الروسية'];
  static const _groupByLang = {'ar': 'العربية', 'en': 'الإنجليزية', 'fr': 'الفرنسية', 'de': 'الألمانية', 'el': 'اليونانية', 'he': 'العبرية', 'la': 'اللاتينية', 'sy': 'السريانية'};

  CmpV _fromBible(BibleVersion b) {
    final l = _lang(b.api);
    return CmpV(b.api, b.name, '${b.shortName}', _groupByLang[l] ?? 'أخرى', l, b.rtl, bv: b);
  }

  Future<void> _ensureCatalog() => _catFuture ??= () async {
        final bibles = {for (final b in bibleVersions) b.api: b};
        final list = <CmpV>[];
        try {
          for (final d in await DlCatalogService.all()) {
            final id = d.id;
            _dlById[id] = d;
            final lang = (d.lang ?? '').isEmpty ? _lang(id) : d.lang!;
            final bv = bibles[id];
            String g;
            try {
              g = (d as dynamic).group as String;
            } catch (_) {
              g = _groupByLang[lang] ?? 'أخرى';
            }
            list.add(CmpV(id, d.name, d.shortName ?? id, g, lang, bv?.rtl ?? (lang == 'ar' || lang == 'he'), bv: bv, helloId: id.startsWith('HELLOAO_') ? id.substring(8) : null));
          }
        } catch (e) { quietCatch(e); }
        for (final b in bibleVersions) {
          if (!list.any((x) => x.api == b.api)) list.add(_fromBible(b));
        }
        catalog = list;
        _cat..clear()..addEntries(list.map((x) => MapEntry(x.api, x)));
        if (mounted) setState(() {});
      }();

  CmpV? _byId(String id) {
    final c = _cat[id];
    if (c != null) return c;
    for (final b in bibleVersions) {
      if (b.api == id) return _fromBible(b);
    }
    return null;
  }

  /// HelloAO chapter -> verse map (the page reads the same API).
  Future<Map<int, String>> _helloVerses(String apiId, String bookId, int ch) async {
    final r = await http.get(Uri.parse('${BibleRepo.base}/$apiId/$bookId/$ch.json')).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) return {};
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    String flat(dynamic c) {
      if (c is String) return c;
      if (c is List) return c.map(flat).where((x) => x.isNotEmpty).join(' ');
      if (c is Map) {
        if (c.containsKey('noteId')) return '';
        if (c['text'] is String) return c['text'] as String;
        if (c['content'] != null) return flat(c['content']);
      }
      return '';
    }
    final out = <int, String>{};
    for (final e in (j['chapter']?['content'] as List? ?? const [])) {
      if (e is Map && e['type'] == 'verse') {
        final n = int.tryParse('${e['number']}');
        final t = flat(e['content']).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (n != null && t.isNotEmpty) out[n] = t;
      }
    }
    return out;
  }
  List<BibleBook> books = [];
  int bookIdx = 0, chapter = 1;
  int verse = 1; // 0 = all, -1 = multi-selection
  Set<int> multiVerses = {};
  bool hideTashkeel = false, loading = true;
  Set<String> downloaded = {}; // منزّلة count in the الترجمات button, like the page
  bool showDifferences = NavTarget.compareShowDiff ?? false; // الافتراضي: الاختلافات مخفية (طلب المستخدم) - إلا لو جاء الطلب من نافذة الملاحظة
  // المرجع لكل لغة (referenceByLang): بلا مرجع افتراضي — «مرجع» في المنتقي يعيّنه لكل لغة مستقلة (قراره، دفعة ١).
  final refByLang = <String, String>{};
  // العدد النشط: بطاقته تأخذ إطارًا بلون التمييز (قراره، دفعة ١ بند ٩).
  int activeVerse = 1;
  final _hlLink = LayerLink();
  static String _lang(String api) => api.startsWith('grc')
      ? 'el'
      : api.startsWith('hbo')
          ? 'he'
          : api.startsWith('lat')
              ? 'la'
              : api == 'KJV'
                  ? 'en'
                  : 'ar';

  /// Word-level difference against the reference text, the page's LCS alignment:
  /// returns (word, isDifferent) for each word of [cmpText].
  static List<(String, bool)> diffWords(String baseText, String cmpText, bool ar) {
    String norm(String s) {
      if (ar) {
        return s
            .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
            .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
            .replaceAll('ى', 'ي')
            .replaceAll('ة', 'ه')
            .trim();
      }
      return s.toLowerCase().replaceAll(RegExp(r'[^0-9A-Za-zÀ-ɏͰ-῿Ѐ-ԯ֑-׿؀-ۿ]'), '');
    }

    final a = baseText.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final b = cmpText.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final aa = a.map(norm).toList(), bb = b.map(norm).toList();
    final n = aa.length, m = bb.length;
    if (n * m > 160000) {
      final freq = <String, int>{};
      for (final x in aa) freq[x] = (freq[x] ?? 0) + 1;
      return [
        for (var k = 0; k < m; k++)
          () {
            final key = bb[k];
            final c = freq[key] ?? 0;
            if (c > 0) {
              freq[key] = c - 1;
              return (b[k], false);
            }
            return (b[k], true);
          }()
      ];
    }
    final dp = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        dp[i][j] = aa[i] == bb[j] ? dp[i + 1][j + 1] + 1 : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
      }
    }
    final aligned = List.filled(m, false);
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (aa[i] == bb[j]) {
        aligned[j] = true;
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    return [for (var k = 0; k < m; k++) (b[k], !aligned[k])];
  }

  /// Verse text with diff words highlighted like the page's .diff-highlight
  /// (dark: bg rgba(255,107,0,.18), text #ffb380; the 1px accent underline is approximated).
  /// نص عدد واحد بمرسام التمييز الموحّد نفسه الذي يستعمله القرآن والكتاب المقدس:
  /// مستطيلات مستديرة تحت النص، لا عناصر منفصلة لكل كلمة. النقر يُترجم من موضع
  /// الحرف إلى رقم الكلمة عبر نفس التخطيط.
  Widget _hlVerse({
    required List<String> ws,
    required Map<int, String> hl,
    required TextStyle style,
    bool Function(int k)? isDiff,
    void Function(int k)? onTap,
  }) {
    final spans = <InlineSpan>[];
    final runs = <({int start, int end, Color color})>[];
    final starts = <int>[];
    // النصّ يُبنى مقطعًا واحدًا لكل لون مختلف فقط (لا مقطع لكل كلمة): تقطيع النص
    // إلى كلمات يفتح حدًّا للشكل بين كل كلمتين، فيُشكَّل كل جزء وحده ويختار
    // المحرّك خطًا احتياطيًا مختلفًا، فيتغيّر العرض ويتزحزح النص عند التمييز.
    // بلا اختلاف في اللون يبقى النصّ مقطعًا واحدًا مطابقًا للنصّ غير المميّز.
    final buf = StringBuffer();
    var pos = 0;
    var curDiff = false;
    void flush() {
      if (buf.isEmpty) return;
      spans.add(TextSpan(text: buf.toString(), style: curDiff ? style.copyWith(color: const Color(0xFFFFB380)) : style));
      buf.clear();
    }

    for (var k = 0; k < ws.length; k++) {
      starts.add(pos);
      final diff = isDiff?.call(k) ?? false;
      final col = VerseMarks.colors[hl[k]];
      if (col != null) {
        runs.add((start: pos, end: pos + ws[k].length, color: col));
      } else if (diff) {
        runs.add((start: pos, end: pos + ws[k].length, color: const Color(0x2EFF6B00)));
      }
      if (diff != curDiff) {
        flush();
        curDiff = diff;
      }
      buf.write(ws[k]);
      pos += ws[k].length;
      // مسافة بين الكلمات فقط: مسافة زائدة بعد آخر كلمة تغيّر كسر السطر فتزحزح النص.
      if (k < ws.length - 1) {
        buf.write(' ');
        pos += 1;
      }
    }
    flush();
    void Function(int)? tap;
    if (onTap != null) {
      tap = (off) {
        var k = 0;
        for (var i = 0; i < starts.length; i++) {
          if (starts[i] <= off) {
            k = i;
          } else {
            break;
          }
        }
        onTap(k);
      };
    }
    return HlText(spans: spans, align: TextAlign.start, style: style, runs: runs, onTapAt: tap);
  }

  Widget _verseText(CmpV v, int n) {
    final raw = data[v.api]![n]!;
    final shown = hideTashkeel ? stripTashkeel(raw) : raw;
    final style = TextStyle(fontSize: asfarBody(fontSize), height: 1.75, color: AsfarPalette.text);
    var refId = refByLang[v.lang];
    // التحقق مثل الموقع: المرجع لازم يكون مختارًا وبنفس اللغة.
    if (refId != null && (!selected.contains(refId) || (_cat[refId]?.lang ?? _lang(refId)) != v.lang)) refId = null;
    final refText = (showDifferences && refId != null && refId != v.api) ? (data[refId] ?? const {})[n] : null;
    final hl = highlights['${v.api}|$bookIdx|$chapter|$n'] ?? const <int, String>{};
    if (refText == null) {
      final ws = shown.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      // المسار المميّز وغير المميّز يرسمان النصّ نفسه بالضبط (كلمات بمسافة واحدة)،
      // فلا يتغيّر كسر السطر ولا موضع النصّ لحظة تطبيق التمييز.
      final flat = ws.join(' ');
      if (highlightMode || inspectorMode) {
        return _hlVerse(ws: ws, hl: hl, style: style, onTap: (k) => inspectorMode ? _inspect(v, n, ws, k) : _toggleHl(v, n, k));
      }
      if (hl.isEmpty) return Text(flat, style: style);
      return _hlVerse(ws: ws, hl: hl, style: style);
    }
    final words = diffWords(hideTashkeel ? stripTashkeel(refText) : refText, shown, v.lang == 'ar');
    final dw = [for (final w in words) w.$1];
    final tap = (highlightMode || inspectorMode) ? (int k) => inspectorMode ? _inspect(v, n, dw, k) : _toggleHl(v, n, k) : null;
    return _hlVerse(ws: dw, hl: hl, style: style, isDiff: (k) => words[k].$2, onTap: tap);
  }

  double fontSize = 19;
  String? error;
  // ☷ ترتيب: manual version order (the page's compareReorderMode + data-move-ver buttons)
  bool reorderMode = false;
  List<String> order = [];
  // تمييز: manual word highlights (the page's btn-compare-highlight + 4-color picker)
  bool highlightMode = false;
  String highlightColor = 'yellow';
  Map<String, Map<int, String>> highlights = {}; // "api|bookIdx|chapter|verse" -> word index -> color
  /// اللوحة المشتركة نفسها التي ترسم بها بقية الشاشات.
  static const hlColors = VerseMarks.palette;
  static const hlNames = {'yellow': 'أصفر', 'red': 'أحمر', 'green': 'أخضر', 'blue': 'أزرق'};
  // فحص لغوي: tap a word for its lexical card (the page's asfar20 inspector)
  bool inspectorMode = false;
  // focus-shortcut39: hide chrome and keep only the comparison
  static final focusMode = ValueNotifier<bool>(false);
  bool focus = false;
  final _bookKey = GlobalKey(), _chKey = GlobalKey(), _verseKey = GlobalKey();

  /// قائمة تخرج من الزر نفسه (مثل الموقع) بعرض ضيق، والعنصر المحدد باللون المميز.
  Future<T?> _menu<T>(GlobalKey key, List<(String, T)> items, T? sel, {double maxWidth = 220}) async {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final pos = RelativeRect.fromRect(box.localToGlobal(Offset.zero, ancestor: overlay) & box.size, Offset.zero & overlay.size);
    return showMenu<T>(
      context: context,
      position: pos,
      color: AsfarPalette.card,
      constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: MediaQuery.of(context).size.height * .6),
      items: [
        for (final i in items)
          PopupMenuItem<T>(
            value: i.$2,
            height: 40,
            child: Text(i.$1,
                style: TextStyle(fontSize: 14, fontWeight: i.$2 == sel ? FontWeight.w800 : FontWeight.w400, color: i.$2 == sel ? AsfarPalette.accentText : AsfarPalette.text)),
          ),
      ],
    );
  }

  /// Default order = the picker's order: language groups in the picker's group order,
  /// then the catalog order inside each group.
  List<CmpV> get _selVers {
    final list = [for (final id in selected) if (_byId(id) != null) _byId(id)!];
    int gi(CmpV v) => _groupOrder.contains(v.group) ? _groupOrder.indexOf(v.group) : 99;
    final pos = {for (var i = 0; i < catalog.length; i++) catalog[i].api: i};
    list.sort((a, b) {
      final g = gi(a).compareTo(gi(b));
      return g != 0 ? g : (pos[a.api] ?? 0).compareTo(pos[b.api] ?? 0);
    });
    return list;
  }

  List<CmpV> get _ordered {
    final sel = _selVers;
    if (order.isEmpty) return sel;
    final byApi = {for (final v in sel) v.api: v};
    final out = [for (final a in order) if (byApi.containsKey(a)) byApi.remove(a)!];
    out.addAll(byApi.values);
    return out;
  }

  /// السحب داخل بطاقة: [visible] هي الترجمات الظاهرة فيها، والترتيب العام يبقى في asfar_compare_order_v1.
  void _reorder(List<String> visible, int oldI, int newI) {
    if (newI > oldI) newI -= 1;
    if (oldI == newI) return;
    final moved = visible[oldI];
    final l = _ordered.map((v) => v.api).toList();
    final tmp = [...visible]..removeAt(oldI);
    tmp.insert(newI, moved);
    // رتّب العناصر الظاهرة في مواضعها العامة بحسب الترتيب الجديد.
    final slots = [for (var k = 0; k < l.length; k++) if (visible.contains(l[k])) k];
    for (var k = 0; k < slots.length; k++) {
      l[slots[k]] = tmp[k];
    }
    setState(() => order = l);
    SharedPreferences.getInstance().then((p) => p.setString('asfar_compare_order_v1', jsonEncode(l)));
  }

  void _toggleHl(CmpV v, int n, int idx) {
    final k = '${v.api}|$bookIdx|$chapter|$n';
    final m = highlights.putIfAbsent(k, () => {});
    setState(() { m.containsKey(idx) ? m.remove(idx) : m[idx] = highlightColor; });
    SharedPreferences.getInstance().then((p) => p.setString('asfar_compare_hl_v1', jsonEncode(highlights.map((a, b) => MapEntry(a, b.map((x, y) => MapEntry('$x', y)))))));
  }

  /// فحص لغوي: البطاقة اللغوية لكلمة من بطاقة مقارنة (البطاقة المشتركة في lexical_card.dart).
  Future<void> _inspect(CmpV v, int n, List<String> shown, int k) async {
    final word = RegExp(r"[\p{L}\p{M}]+(?:['’־-][\p{L}\p{M}]+)*", unicode: true).firstMatch(shown[k])?.group(0) ?? shown[k];
    final code = bookIdx < bookCodes.length ? bookCodes[bookIdx] : null;
    final full = data[v.api]?[n] ?? '';
    await showLexicalInspect(
      context,
      word: word,
      language: v.lang,
      label: '$_bookName ${arabicDigits(chapter)} : ${arabicDigits(n)} · ${v.name}',
      contextText: full,
      section: 'compare',
      bookCode: code,
      chapter: chapter,
      verse: n,
      versionApi: v.api,
      fullText: full,
      wordIndex: lexicalWordIndex(full, shown, k),
      onSendToAbd: widget.onSendToAbd,
      onGoVerse: widget.onOpenBibleVerse,
    );
  }

  void _setFont(int delta) {
    setState(() => fontSize = (fontSize + delta).clamp(12, 32));
    SharedPreferences.getInstance().then((p) => p.setDouble('asfar_compare_font_size_v1', fontSize));
  }

  void _setFocus(bool f) {
    setState(() => focus = f);
    focusMode.value = f;
  }
  final data = <String, Map<int, String>>{};

  // حفظ موضع القراءة (قراره، دفعة ٢ بند ٧): سفر+أصحاح+ترجمات مختارة+مدى.
  final scroll = ScrollController();
  Timer? _posDebounce;
  late final ReadingPositionSaver _pos = ReadingPositionSaver(
    section: 'compare',
    controller: scroll,
    label: () => books.isEmpty ? 'مقارنة الترجمات' : '${books[bookIdx].name} ${arabicDigits(chapter)} · ${selected.length} ترجمات',
    state: () => {'b': bookIdx, 'c': chapter, 'vs': (selected.toList()..sort()), 'r': verse},
    anchor: () => books.isEmpty ? '' : '${books[bookIdx].name} $chapter',
  );

  @override
  void initState() {
    super.initState();
    final cb = NavTarget.compareBook;
    if (cb != null) {
      bookIdx = cb;
      chapter = NavTarget.compareChapter ?? 1;
      verse = NavTarget.compareVerse ?? 1;
      NavTarget.compareBook = NavTarget.compareChapter = NavTarget.compareVerse = null;
      NavTarget.compareShowDiff = null;
    }
    final cv = NavTarget.compareVersions;
    if (cv != null && cv.isNotEmpty) {
      selected..clear()..addAll(cv);
      NavTarget.compareVersions = null;
    }
    scroll.addListener(() {
      _posDebounce?.cancel();
      _posDebounce = Timer(const Duration(milliseconds: 600), _pos.saveNow);
    });
    if (cb == null && cv == null) {
      _restorePos();
    } else {
      _load();
    }
    Future(() async {
      try {
        final ids = await TranslationStore.downloadedIds();
        if (mounted) setState(() => downloaded = ids);
      } catch (e) { quietCatch(e); }
      try {
        final p = await SharedPreferences.getInstance();
        // One-time reset: a manual order saved by an earlier build must not hide the picker order.
        if (p.getBool('asfar_compare_order_picker_v1') != true) {
          // Keep the old manual order as a backup instead of deleting it.
          final old = p.getString('asfar_compare_order_v1');
          if (old != null && p.getString('asfar_compare_order_backup_v1') == null) await p.setString('asfar_compare_order_backup_v1', old);
          await p.remove('asfar_compare_order_v1');
          await p.setBool('asfar_compare_order_picker_v1', true);
        }
        final o = jsonDecode(p.getString('asfar_compare_order_v1') ?? '[]');
        final h = jsonDecode(p.getString('asfar_compare_hl_v1') ?? '{}') as Map;
        final c = p.getString('asfar_highlight_color') ?? 'yellow';
        if (!mounted) return;
        setState(() {
          if (o is List) order = [for (final x in o) '$x'];
          try {
            final rbl = jsonDecode(p.getString('asfar_compare_ref_by_lang_v1') ?? '{}') as Map;
            refByLang
              ..clear()
              ..addEntries([for (final e in rbl.entries) MapEntry('${e.key}', '${e.value}')]);
          } catch (e) { quietCatch(e); }
          highlightColor = hlColors.containsKey(c) ? c : 'yellow';
          fontSize = (p.getDouble('asfar_compare_font_size_v1') ?? 19).clamp(12, 32);
          highlights = {for (final e in h.entries) e.key as String: {for (final x in (e.value as Map).entries) int.tryParse(x.key as String) ?? -1: x.value as String}..remove(-1)};
        });
      } catch (e) { quietCatch(e); }
    });
  }

  /// تحميل المقارنة بمهلة كلية: لا سبينر مفتوح إلى ما لا نهاية.
  /// كل ترجمة لها مهلة ٣٠ ثانية داخل _loadVersion، ومهلة المرحلة كلها ٤٥ ثانية،
  /// وبعدها رسالة عربية وزر إعادة.
  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      await _loadWork().timeout(const Duration(seconds: 45));
    } on TimeoutException {
      if (!mounted) return;
      setState(() { loading = false; error = 'استغرق تحميل المقارنة وقتًا طويلًا. تحقق من الاتصال ثم أعد المحاولة.'; });
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر التحميل. تحقق من الاتصال.'; });
    }
  }

  Future<void> _loadWork() async {
      await _ensureCatalog();
      // الأسفار الزائدة تظهر في القائمة فقط إن كانت ترجمة مختارة تحملها،
      // فلا تُقارن ترجمة لا تملك السفر إلا بوسم «غير متوفرة في هذا السفر».
      final withExtras = selected.any((v) => _byId(v)?.bv?.extras == true);
      books = await repo.books('arb_gna', extras: withExtras);
      if (bookIdx >= books.length) bookIdx = 0;
      if (chapter > books[bookIdx].chapters) chapter = 1;
      data.clear();
      versErrors.clear();
      versNA.clear();
      // تحميل متوازٍ على دفعات (تحديد الكل كان تسلسليًا فيبطئ كثيرًا مع ١٥١ ترجمة).
      final ids = selected.toList();
      const pool = 8;
      for (var i = 0; i < ids.length; i += pool) {
        await Future.wait([for (final v in ids.sublist(i, i + pool > ids.length ? ids.length : i + pool)) _loadVersion(v)]);
        if (!mounted) return;
        setState(() {});
      }
      setState(() => loading = false);
      _pos.saveNow();
  }

  /// يستعيد آخر موضع مقارنة (سفر+أصحاح+ترجمات+مدى ثم التمرير) إلا لو جاء هدف صريح.
  Future<void> _restorePos() async {
    final r = await ReadingPositions.load('compare');
    if (r == null || !mounted) return;
    final st = r['state'];
    if (st is Map) {
      bookIdx = asInt(st['b']);
      chapter = asNumOrNull(st['c'])?.toInt() ?? 1;
      verse = asNumOrNull(st['r'])?.toInt() ?? 1;
      final vs = st['vs'];
      if (vs is List && vs.isNotEmpty) {
        selected
          ..clear()
          ..addAll([for (final x in vs) '$x']);
      }
    }
    await _load();
    _pos.restore();
  }

  /// يحمّل إصحاح ترجمة واحدة: المنزّل أولًا ثم المصدر المتصل (مثل تدفق الموقع)،
  /// ويسجل سبب التعذر ليظهر في البطاقة مع زر إعادة.
  Future<void> _loadVersion(String v) async {
    final bookId = books.isEmpty ? '' : books[bookIdx].id;
    if (isExtraBook(bookId) && _byId(v)?.bv?.extras != true) {
      // لا مقارنة بين سفر زائد وترجمة لا تحمله: تُعلَّم غير متوفرة بلا طلب شبكة.
      data[v] = const {};
      versNA[v] = 'هذا السفر من الأسفار الزائدة، وغير موجود في هذه الترجمة.';
      return;
    }
    try {
      final cv = _byId(v);
      if (cv?.bv != null) {
        data[v] = await repo.verses(cv!.bv!, bookIdx, books[bookIdx].id, chapter);
      } else if (cv?.helloId != null) {
        data[v] = await _helloVerses(cv!.helloId!, books[bookIdx].id, chapter);
      } else {
        final dv = _dlById[v];
        Map<int, String>? m;
        if (dv != null) {
          try {
            m = await TranslationStore.chapter(v, bookIdx + 1, chapter);
          } catch (e) { quietCatch(e); }
          m ??= await SourceAdapters.fetch(dv, bookIdx + 1, chapter);
        }
        data[v] = m ?? {};
      }
    } catch (e) {
      data[v] = {};
      final t = '$e';
      if (e is! SocketException && e is! TimeoutException && (t.contains('HTTP 404') || t.contains('Exception: empty'))) {
        // 404 أو نص فارغ: الترجمة لا تتضمن هذا السفر (مثل العبري WLC والتوراة السامرية مع العهد الجديد).
        versNA[v] = 'غير متوفرة في هذا السفر.';
      } else if (t.contains('حزمتها المنزّلة')) {
        versNA[v] = 'لا تُقرأ هنا قبل تنزيل حزمتها من قسم التنزيلات.';
      } else {
        versErrors[v] = dlErrorText(e);
      }
    }
  }

  Future<void> _retryVersion(CmpV v) async {
    setState(() { versErrors.remove(v.api); versNA.remove(v.api); });
    await _loadVersion(v.api);
    if (mounted) setState(() {});
  }

  String get _bookName => books.isEmpty ? '' : books[bookIdx].name;


  void _toast(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 1)));
  }

  /// نسخ نص الفقرة: الاسم إصحاح : عدد ثم [الترجمة]: النص لكل ترجمة، مثل الصفحة.
  String _vLabel(List<int> ns) {
    final c = [for (var i = 1; i < ns.length; i++) ns[i] == ns[i - 1] + 1].every((x) => x);
    return ns.length == 1 ? arabicDigits(ns.first) : c ? '${arabicDigits(ns.first)}–${arabicDigits(ns.last)}' : ns.map(arabicDigits).join('، ');
  }

  Future<void> _copyVerse(List<int> ns) async {
    final b = StringBuffer('$_bookName ${arabicDigits(chapter)} : ${_vLabel(ns)}');
    for (final v in _ordered) {
      for (final n in ns) {
        final t = data[v.api]?[n];
        if (t != null) b.write(ns.length == 1 ? '\n[${v.name}]: $t' : '\n[${v.name}] ${arabicDigits(n)}: $t');
      }
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    _toast('تم النسخ');
  }

  /// حفظ الفقرة في المحفوظات بنفس شكل الصفحة (اختيار قائمة + ملاحظة).
  Future<void> _saveVerse(List<int> ns) async {
    final n = ns.first;
    final p = await SharedPreferences.getInstance();
    Map<String, dynamic> saved;
    try {
      saved = Map<String, dynamic>.from(jsonDecode(p.getString(Personal.savedKey) ?? '') as Map);
      if (saved['folders'] is! List || saved['lists'] is! List) throw StateError('shape');
      saved['items'] = saved['items'] is List ? saved['items'] : <dynamic>[];
    } catch (_) {
      saved = {
        'folders': [
          {'id': 'f_default', 'name': 'مجلد رئيسي'}
        ],
        'lists': [
          {'id': 'l_default', 'folderId': 'f_default', 'name': 'مقارنات مهمة'}
        ],
        'items': <dynamic>[],
      };
    }
    final lists = saved['lists'] as List;
    if (lists.isEmpty) return;
    String listId = '${(lists.first as Map)['id']}';
    final note = TextEditingController();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('حفظ في المحفوظات — $_bookName ${arabicDigits(chapter)} : ${_vLabel(ns)}',
            style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            initialValue: listId,
            dropdownColor: AsfarPalette.card,
            items: [
              for (final l in lists)
                DropdownMenuItem(
                  value: '${(l as Map)['id']}',
                  child: Text('${(saved['folders'] as List).whereType<Map>().where((f) => f['id'] == l['folderId']).map((f) => f['name']).firstOrNull ?? ''} / ${l['name']}',
                      style: TextStyle(color: AsfarPalette.text, fontSize: 14)),
                )
            ],
            onChanged: (v) => listId = v ?? listId,
          ),
          TextField(
            controller: note,
            style: TextStyle(color: AsfarPalette.text),
            decoration: const InputDecoration(hintText: 'ملاحظة (اختياري)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('حفظ المقارنة')),
        ],
      ),
    );
    if (ok != true) return;
    (saved['items'] as List).insert(0, {
      'id': 'i_${DateTime.now().millisecondsSinceEpoch}',
      'listId': listId,
      'bookId': bookIdx + 1,
      'chapter': chapter,
      'verse': n,
      'range': ns.length > 1 ? ns : null,
      'versions': selected.toList(),
      'baseVersion': selected.first,
      'referenceByLang': <String, String>{},
      'note': note.text.trim(),
    });
    await p.setString(Personal.savedKey, jsonEncode(saved));
    Personal.bump();
    AccountSync.poke();
    _toast('حُفظت في المحفوظات');
  }

  /// قائمة تصدير جدول المقارنة: الصيغة (PNG / PDF / نص بحثي) والتخطيط (صف واحد / صفّان)، مثل الصفحة.
  Future<void> _exportVerse(List<int> ns) async {
    var format = 'png', layout = 'single', theme = 'cur';
    final p = await SharedPreferences.getInstance();
    format = p.getString('asfar_compare_export_format_v1') ?? 'png';
    layout = p.getString('asfar_compare_export_layout_v1') ?? 'single';
    theme = p.getString('asfar_compare_export_theme_v1') ?? 'cur';
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, set) {
          Widget radio(String group, String v, String label, String cur, void Function(String) f) => InkWell(
                onTap: () => set(() => f(v)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(children: [
                    Icon(cur == v ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: AsfarPalette.accentText),
                    const SizedBox(width: 8),
                    Expanded(child: Text(label, style: TextStyle(color: AsfarPalette.text, fontSize: 14))),
                  ]),
                ),
              );
          Widget legend(String t) => Padding(padding: const EdgeInsets.only(top: 6, bottom: 2), child: Text(t, style: TextStyle(fontWeight: FontWeight.w700, color: AsfarPalette.text)));
          return AlertDialog(
            backgroundColor: AsfarPalette.card,
            title: Text('تصدير جدول المقارنة', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              legend('الصيغة'),
              radio('f', 'png', 'صورة (PNG)', format, (v) => format = v),
              radio('f', 'pdf', 'ملف PDF', format, (v) => format = v),
              radio('f', 'research', 'نص بحثي', format, (v) => format = v),
              legend('التخطيط'),
              radio('l', 'single', 'صف واحد (عمود رأسي)', layout, (v) => layout = v),
              radio('l', 'double', 'صفّان جنبًا إلى جنب (شبكة عمودين)', layout, (v) => layout = v),
              legend('المظهر'),
              radio('t', 'cur', 'مثل التطبيق الآن', theme, (v) => theme = v),
              radio('t', 'light', 'فاتح', theme, (v) => theme = v),
              radio('t', 'dark', 'داكن', theme, (v) => theme = v),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
              TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('تصدير')),
            ],
          );
        },
      ),
    );
    if (ok != true) return;
    await p.setString('asfar_compare_export_format_v1', format);
    await p.setString('asfar_compare_export_layout_v1', layout);
    await p.setString('asfar_compare_export_theme_v1', theme);
    final scheme = theme == 'cur' ? null : AsfarPalettes.of(ThemeController.instance.palette, theme == 'dark');
    final ref = '$_bookName ${arabicDigits(chapter)} : ${_vLabel(ns)}';
    final n = ns.first;
    // جدول واحد: لكل ترجمة نصوص كل الأعداد المحددة مرتبة، يسبق كلًّا رقمه.
    final sec = ExportSection(ref, [
      for (final v in _ordered)
        if (ns.any((x) => data[v.api]?[x] != null))
          if (ns.length == 1)
            ExportBlock(
              v.name,
              hideTashkeel ? stripTashkeel(data[v.api]![n]!) : data[v.api]![n]!,
              v.rtl,
              hlBg: () {
                final hl = highlights['${v.api}|$bookIdx|$chapter|$n'];
                if (hl == null || hl.isEmpty) return null;
                return {for (final e in hl.entries) e.key: hlColors[e.value]!.withValues(alpha: .45)};
              }(),
            )
          else
            ExportBlock(
              v.name,
              [for (final x in ns) if (data[v.api]?[x] != null) '${arabicDigits(x)} ${hideTashkeel ? stripTashkeel(data[v.api]![x]!) : data[v.api]![x]!}'].join('\n'),
              v.rtl,
            ),
    ]);
    try {
      final two = layout == 'double';
      final base = 'asfar_compare_${chapter}_$n';
      if (format == 'png') {
        _toast('جاري إنشاء الصورة…');
        final imgs = await CompareExport.png([sec], twoCols: two, scheme: scheme);
        final saved = await CompareExport.saveToGallery(imgs, base);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (d) => Dialog(
            backgroundColor: AsfarPalette.card,
            insetPadding: const EdgeInsets.all(20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(saved == imgs.length ? 'تم حفظ الصورة في المعرض' : (CompareExport.lastSaveError == 'permission' ? 'اسمح بالتخزين ثم أعد التصدير، أو شارك الصورة' : 'تعذر الحفظ في المعرض، يمكنك المشاركة'), textAlign: TextAlign.center, style: TextStyle(color: AsfarPalette.text, fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                Flexible(child: SingleChildScrollView(child: Column(children: [for (final b in imgs) Padding(padding: const EdgeInsets.only(bottom: 8), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(imgs.length == 1 && CompareExport.lastPreview != null ? CompareExport.lastPreview! : b)))]))),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: TextButton(onPressed: () => Navigator.pop(d), child: Text('إغلاق', style: TextStyle(color: AsfarPalette.text)))),
                  Expanded(child: TextButton(onPressed: () => CompareExport.shareBytes(imgs, base, 'png', ref), child: Text('مشاركة', style: TextStyle(color: AsfarPalette.accentText, fontWeight: FontWeight.w800)))),
                ]),
              ]),
            ),
          ),
        );
      } else if (format == 'pdf') {
        _toast('جاري إنشاء PDF…');
        await CompareExport.shareBytes([await CompareExport.pdf([sec], twoCols: two, scheme: scheme)], base, 'pdf', ref);
      } else {
        final text = CompareExport.research(ref, [sec]);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
            backgroundColor: AsfarPalette.card,
            title: Text('تصدير كنص بحثي', style: TextStyle(color: AsfarPalette.text, fontSize: 16)),
            content: SingleChildScrollView(child: SelectableText(text, style: TextStyle(color: AsfarPalette.text, height: 1.7))),
            actions: [
              TextButton(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    _toast('تم النسخ');
                  },
                  child: const Text('نسخ')),
              TextButton(
                  onPressed: () => CompareExport.shareBytes([Uint8List.fromList(utf8.encode(text))], 'asfar-comparison', 'txt', ref),
                  child: const Text('تنزيل TXT')),
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق')),
            ],
          ),
        );
      }
    } catch (_) {
      _toast('تعذر التصدير');
    }
  }

  static String _esc(String t) => t.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

  /// تحليل الفقرة بالمساعد: تُدرج المقارنة في صندوق وارد العبد ثم تُفتح شاشة المساعد.
  void _askAi(List<int> ns) {
    if (selected.isEmpty || data.isEmpty) return;
    final vs = _ordered.where((v) => ns.any((n) => data[v.api]?[n] != null)).toList();
    final html = StringBuffer('<table><thead><tr><th>${_esc('$_bookName $chapter:${ns.length == 1 ? ns.first : ns.join(',')}')}</th>');
    for (final v in vs) {
      html.write('<th>${_esc(v.name)}</th>');
    }
    html.write('</tr></thead><tbody>');
    for (final n in ns) {
      html.write('<tr><td>$n</td>');
      for (final v in vs) {
        html.write('<td>${_esc(data[v.api]?[n] ?? '')}</td>');
      }
      html.write('</tr>');
    }
    html.write('</tbody></table>');
    // المقارنة تذهب مرفقًا في المسودة (جدول نصي) والمستخدم يكتب رسالته بنفسه.
    final md = StringBuffer('| ${_bookName} $chapter:${ns.length == 1 ? ns.first : ns.join(',')} | ${vs.map((v) => v.name).join(' | ')} |\n|${List.filled(vs.length + 1, '---').join('|')}|\n');
    for (final n in ns) {
      md.writeln('| $n | ${vs.map((v) => (data[v.api]?[n] ?? '').replaceAll('|', '/').replaceAll('\n', ' ')).join(' | ')} |');
    }
    // لقطة المقارنة تُرفق مع النص، فتظهر في المحادثة بطاقةً بعدد ترجماتها
    // وتُفتح بنقرة إلى العرض بمقاس صفحة المقارنة.
    final snap = <String, dynamic>{
      'book': _bookName,
      'chapter': chapter,
      'verses': ns,
      'versions': [
        for (final v in vs)
          {
            'name': v.name,
            'lang': v.rtl ? 'ar' : 'en',
            'rtl': v.rtl,
            'verses': [
              for (final n in ns)
                {
                  'n': n,
                  'words': [for (final w in (data[v.api]?[n] ?? '').split(RegExp(r'\s+')).where((x) => x.isNotEmpty)) [w, 0]],
                  'hl': <String, String>{},
                }
            ],
          }
      ],
    };
    AbdInbound.enqueueAttachment(AbdAttachment(
      name: 'مقارنة $_bookName $chapter:${ns.length == 1 ? ns.first : ns.join(',')}',
      type: 'text',
      text: md.toString(),
      meta: snap,
    ));
    widget.onSendToAbd?.call();
  }

  @override
  void dispose() {
    focusMode.value = false;
    _posDebounce?.cancel();
    _pos.dispose();
    scroll.dispose();
    super.dispose();
  }

  /// اختيار «متعدد»: تحديد أكثر من عدد لعرضها في جدول المقارنة.
  Future<void> _pickMultiVerses(int maxVerse) async {
    final tmp = {...multiVerses};
    final r = await showModalBottomSheet<Set<int>>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(builder: (c, set) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
              child: Row(children: [
                Expanded(child: Text('تحديد أعداد متعددة', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                Text('${arabicDigits(tmp.length)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
              ]),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (var k = 1; k <= maxVerse; k++)
                  CheckboxListTile(
                    dense: true,
                    value: tmp.contains(k),
                    activeColor: AsfarPalette.accent,
                    title: Text('عدد ${arabicDigits(k)}', style: TextStyle(color: AsfarPalette.text, fontSize: 14)),
                    onChanged: (x) => set(() { x == true ? tmp.add(k) : tmp.remove(k); }),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: GestureDetector(
                onTap: () => Navigator.pop(c, tmp),
                child: Container(height: 42, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                    child: Text('تم', style: TextStyle(color: AsfarPalette.onAccent, fontWeight: FontWeight.w700))),
              ),
            ),
          ]),
        ),
      )),
    );
    if (r != null) setState(() { multiVerses = r; verse = -1; if (r.isNotEmpty) activeVerse = (r.toList()..sort()).first; });
  }

  Future<T?> _sheet<T>(List<(String, T)> items) => showLightMenuAtTap<T>(context, items);

  Widget _sel(String t, VoidCallback f, {double? w, GlobalKey? key}) => GestureDetector(
        key: key,
        onTap: f,
        child: Container(
          width: w, height: 38, padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AsfarPalette.text))),
            Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
          ]),
        ),
      );

  Widget _pill(String t, VoidCallback f, {bool on = false}) => GestureDetector(
        onTap: f,
        child: IntrinsicWidth(child: Container(
          height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: on ? AsfarPalette.accentText : AsfarPalette.text)),
        )),
      );

  Widget _round(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 32, height: 32, alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.card, shape: BoxShape.circle),
          child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
      );

  Future<void> _pickVersions() async {
    await _ensureCatalog();
    if (!mounted) return;
    final tmp = {...selected};
    versionFilter = '';
    final acc = Theme.of(context).colorScheme.primary;
    String err = '';
    final r = await showDialog<Set<String>>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final q = stripTashkeel(versionFilter).toLowerCase().trim();
        final groups = <String, List<CmpV>>{};
        for (final v in catalog) {
          if (q.isNotEmpty && !'${stripTashkeel(v.name)} ${v.shortName} ${v.api} ${v.group}'.toLowerCase().contains(q)) continue;
          (groups[v.group] ??= []).add(v);
        }
        final keys = groups.keys.toList()
          ..sort((a, b) {
            int ix(String x) => _groupOrder.contains(x) ? _groupOrder.indexOf(x) : 99;
            return ix(a).compareTo(ix(b));
          });
        final visible = [for (final k in keys) ...groups[k]!];
        return Dialog(
          backgroundColor: AsfarPalette.card,
          insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: AsfarPalette.border)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('اختر الترجمات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
              const SizedBox(height: 6),
              Text('الترجمات المحددة فقط تظهر في جدول المقارنة.', style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted)),
              const SizedBox(height: 10),
              Row(children: [
                _pickerBtn('تحديد الكل', AsfarPalette.inset, AsfarPalette.text, () => set(() => tmp.addAll(visible.map((v) => v.api)))),
                const SizedBox(width: 8),
                _pickerBtn('إلغاء التحديد', AsfarPalette.inset, AsfarPalette.text, () => set(() => tmp.removeAll(visible.map((v) => v.api)))),
                const SizedBox(width: 8),
                _pickerBtn('حفظ التحديد', AsfarPalette.inset, AsfarPalette.text, () => _saveSelection(c, tmp)),
              ]),
              const SizedBox(height: 8),
              TextField(
                style: TextStyle(color: AsfarPalette.text, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'ابحث عن ترجمة أو لغة…', hintStyle: TextStyle(color: AsfarPalette.muted, fontSize: 13), isDense: true, prefixIcon: const Icon(Icons.search, size: 18),
                  filled: true, fillColor: AsfarPalette.inset, contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
                ),
                onChanged: (t) => set(() => versionFilter = t),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  if (catalog.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
                  for (final g in keys) ...[
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => set(() => openGroups.contains(g) ? openGroups.remove(g) : openGroups.add(g)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          Text(g, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                            child: Text(arabicDigits(groups[g]!.length), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                          ),
                          // كبسولة «N مختارة» جنب اسم اللغة (قراره، دفعة ١ بند ٨).
                          if (groups[g]!.where((v) => tmp.contains(v.api)).isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .15), borderRadius: BorderRadius.circular(999)),
                              child: Text('${arabicDigits(groups[g]!.where((v) => tmp.contains(v.api)).length)} مختارة', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                            ),
                          ],
                          const Spacer(),
                          Icon(q.isNotEmpty || openGroups.contains(g) ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: AsfarPalette.muted),
                        ]),
                      ),
                    ),
                    if (q.isNotEmpty || openGroups.contains(g))
                      for (final v in groups[g]!)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => set(() { if (!tmp.add(v.api)) tmp.remove(v.api); err = ''; }),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: tmp.contains(v.api) ? acc : AsfarPalette.border)),
                            child: Row(children: [
                              Container(
                                width: 22, height: 22,
                                decoration: BoxDecoration(color: tmp.contains(v.api) ? acc : Colors.transparent, borderRadius: BorderRadius.circular(6), border: Border.all(color: tmp.contains(v.api) ? acc : AsfarPalette.muted)),
                                child: tmp.contains(v.api) ? Icon(Icons.check, size: 16, color: AsfarPalette.onAccent) : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(v.name, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                                child: Text(v.shortName, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                              ),
                              // «مرجع»: الضغط يعيّن الترجمة مرجع اختلافات للغتها (قراره، دفعة ١ بند ١).
                              if (tmp.contains(v.api)) ...[
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () {
                                    setState(() => refByLang[v.lang] = v.api);
                                    set(() {});
                                    SharedPreferences.getInstance().then((p) => p.setString('asfar_compare_ref_by_lang_v1', jsonEncode(refByLang)));
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: refByLang[v.lang] == v.api ? AsfarPalette.accent.withValues(alpha: .15) : AsfarPalette.inset,
                                      borderRadius: BorderRadius.circular(999),
                                      border: refByLang[v.lang] == v.api ? Border.all(color: AsfarPalette.accent) : null,
                                    ),
                                    child: Text('مرجع', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: refByLang[v.lang] == v.api ? AsfarPalette.accentText : AsfarPalette.muted)),
                                  ),
                                ),
                              ],
                            ]),
                          ),
                        ),
                  ],
                ]),
              ),
              if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(err, style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)))),
              Row(children: [
                _pickerBtn('متابعة', acc, AsfarPalette.onAccent, () {
                  if (tmp.isEmpty) { set(() => err = 'اختر ترجمة واحدة على الأقل'); return; }
                  Navigator.pop(c, tmp);
                }),
                const SizedBox(width: 8),
                _pickerBtn('إلغاء', AsfarPalette.inset, AsfarPalette.text, () => Navigator.pop(c)),
              ]),
            ]),
          ),
        );
      }),
    );
    if (r != null) {
      selected..clear()..addAll(r);
      // A new selection goes back to the picker order; manual reordering starts again from it.
      order = [];
      SharedPreferences.getInstance().then((p) => p.remove('asfar_compare_order_v1'));
      _load();
    }
  }

  static const _savedListsKey = 'asfar_compare_saved_lists_v1';

  Future<List<Map<String, dynamic>>> _savedLists() async {
    final p = await SharedPreferences.getInstance();
    try {
      return [for (final x in jsonDecode(p.getString(_savedListsKey) ?? '[]') as List) Map<String, dynamic>.from(x as Map)];
    } catch (_) {
      return [];
    }
  }

  Future<void> _putSavedLists(List<Map<String, dynamic>> l) async {
    (await SharedPreferences.getInstance()).setString(_savedListsKey, jsonEncode(l));
    Personal.bump();
    AccountSync.poke();
  }

  /// «حفظ التحديد» في منتقي الترجمات: يسمّي الترجمات المحددة حاليًا ويحفظها في المفضلة.
  Future<void> _saveSelection(BuildContext pickerCtx, Set<String> tmp) async {
    if (tmp.isEmpty) {
      ScaffoldMessenger.of(pickerCtx).showSnackBar(const SnackBar(content: Text('حدّد ترجمة واحدة على الأقل قبل الحفظ.'), duration: Duration(seconds: 2)));
      return;
    }
    final ctl = TextEditingController();
    final name = await showDialog<String>(
      context: pickerCtx,
      builder: (d) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text('حفظ قائمة الترجمات (${arabicDigits(tmp.length)})', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
          content: TextField(controller: ctl, autofocus: true, style: TextStyle(color: AsfarPalette.text), decoration: const InputDecoration(hintText: 'اسم القائمة')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: Text('إلغاء', style: TextStyle(color: AsfarPalette.muted))),
            TextButton(onPressed: () => Navigator.pop(d, ctl.text.trim()), child: Text('حفظ', style: TextStyle(color: AsfarPalette.accentText, fontWeight: FontWeight.w700))),
          ],
        ),
      ),
    );
    if (name == null || name.isEmpty) return;
    final all = await _savedLists();
    all.removeWhere((e) => e['name'] == name);
    all.add({'name': name, 'ids': tmp.toList()});
    await _putSavedLists(all);
    if (pickerCtx.mounted) {
      ScaffoldMessenger.of(pickerCtx).showSnackBar(SnackBar(content: Text('تم حفظ القائمة «$name» في المفضلة.'), duration: const Duration(seconds: 2)));
    }
  }

  /// زر المفضلة: قائمة خفيفة تنزل من الزر بالقوائم المحفوظة، واختيار واحدة يطبّقها على النص الحالي.
  Future<void> _openFavorites(BuildContext anchor) async {
    final all = await _savedLists();
    if (!anchor.mounted) return;
    if (all.isEmpty) {
      _toast('لا توجد قوائم محفوظة بعد. احفظ قائمة من «حفظ التحديد» في منتقي الترجمات.');
      return;
    }
    final v = await showLightMenu<String>(anchor, [
      for (var i = 0; i < all.length; i++) ('${all[i]['name']} (${arabicDigits((all[i]['ids'] as List).length)})', 'u$i'),
      ('حذف قائمة…', 'del'),
    ]);
    if (v == null || !mounted) return;
    if (v == 'del') {
      if (!anchor.mounted) return;
      final d = await showLightMenu<String>(anchor, [for (var i = 0; i < all.length; i++) ('حذف: ${all[i]['name']}', 'd$i')]);
      if (d == null) return;
      final di = int.tryParse(d.substring(1));
      if (di == null || di < 0 || di >= all.length) return;
      all.removeAt(di);
      await _putSavedLists(all);
      _toast('تم حذف القائمة.');
      return;
    }
    final vi = int.tryParse(v.substring(1));
    if (vi == null || vi < 0 || vi >= all.length) return;
    final item = all[vi];
    final known = {for (final c in catalog) c.api};
    final ids = [for (final x in item['ids'] as List) '$x'].where(known.contains).toList();
    if (ids.isEmpty) {
      _toast('ترجمات هذه القائمة غير متاحة الآن.');
      return;
    }
    setState(() {
      selected..clear()..addAll(ids);
      order = [];
    });
    SharedPreferences.getInstance().then((p) => p.remove('asfar_compare_order_v1'));
    _load();
    _toast('تم تطبيق القائمة «${item['name']}».');
  }

  Widget _pickerBtn(String t, Color bg, Color fg, VoidCallback f) => GestureDetector(
        onTap: f,
        child: IntrinsicWidth(child: Container(
          height: 38, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
        )),
      );

  Widget _versionCard(CmpV v, int n, {Key? key, int? dragIndex, List<int>? ns}) => Container(
        key: key,
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 9, 16, 8),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(v.name, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText))),
            if (dragIndex != null)
              ReorderableDragStartListener(
                index: dragIndex,
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: Icon(Icons.drag_handle, size: 20, color: AsfarPalette.muted)),
              ),
          ]),
          const SizedBox(height: 6),
          Directionality(
            textDirection: v.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: SizedBox(
                width: double.infinity,
                child: ns != null && ns.length > 1
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final x in ns)
                          if ((data[v.api] ?? {})[x] != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Padding(padding: const EdgeInsetsDirectional.only(end: 8, top: 2), child: Text(arabicDigits(x), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText))),
                                Expanded(child: _verseText(v, x)),
                              ]),
                            ),
                        if (!ns.any((x) => (data[v.api] ?? {})[x] != null) && versNA.containsKey(v.api))
                          Text(versNA[v.api]!, style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.muted))
                        else if (!ns.any((x) => (data[v.api] ?? {})[x] != null))
                          Text('تعذر التحميل (${versErrors[v.api]})', style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.muted)),
                      ])
                    : (data[v.api] ?? {})[n] != null
                    ? _verseText(v, n)
                    : versNA.containsKey(v.api)
                    ? Directionality(textDirection: TextDirection.rtl, child: Text(versNA[v.api]!, style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.muted)))
                    : Directionality(
                        textDirection: TextDirection.rtl,
                        child: Row(children: [
                          Expanded(child: Text('تعذر التحميل (${versErrors[v.api]})', style: TextStyle(fontSize: 13, height: 1.6, color: AsfarPalette.muted))),
                          GestureDetector(
                            onTap: () => _retryVersion(v),
                            child: Text('إعادة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accentText, decoration: TextDecoration.underline)),
                          ),
                        ]),
                      )),
          ),
        ]),
      );

  /// بطاقات الترجمات للفقرة؛ في وضع الترتيب تُسحب بقبضة السحب (ReorderableListView).
  List<Widget> _versionRows(List<int> ns) {
    final n = ns.first;
    final vs = [for (final v in _ordered) if (ns.any((x) => (data[v.api] ?? {})[x] != null) || versErrors.containsKey(v.api)) v];
    if (!reorderMode) return [for (final v in vs) _versionCard(v, n, ns: ns)];
    final ids = [for (final v in vs) v.api];
    return [
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorder: (a, b) => _reorder(ids, a, b),
        children: [for (var k = 0; k < vs.length; k++) _versionCard(vs[k], n, ns: ns, key: ValueKey('${vs[k].api}|${ns.join(',')}'), dragIndex: k)],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final book = books.isEmpty ? null : books[bookIdx];
    final maxVerse = data.values.fold<int>(0, (m, e) => e.keys.fold(m, (a, b) => b > a ? b : a));
    final nums = verse == -1
        ? (multiVerses.toList()..sort())
        : [for (var i = 1; i <= maxVerse; i++) if (verse == 0 || verse == i) i];
    return Stack(children: [
      ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      if (!focus) Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          GestureDetector(
            onTap: _pickVersions,
            child: Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                child: Text('الترجمات (${arabicDigits(selected.length)} مختارة · ${arabicDigits(selected.where((a) => downloaded.contains(a)).length)} منزّلة${loading ? '' : ' · ${arabicDigits(selected.where((a) => nums.any((n) => (data[a] ?? const {})[n] != null)).length)} معروضة'})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white))),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _sel(book?.name ?? '', key: _bookKey, () async {
              if (books.isEmpty) return;
              final i = await _menu<int>(_bookKey, [for (var k = 0; k < books.length; k++) (books[k].name, k)], bookIdx, maxWidth: 260);
              if (i != null) { bookIdx = i; chapter = 1; verse = 1; activeVerse = 1; _load(); }
            })),
            const SizedBox(width: 6),
            _sel('إصحاح ${arabicDigits(chapter)}', key: _chKey, () async {
              if (book == null) return;
              final c = await _menu<int>(_chKey, [for (var k = 1; k <= book.chapters; k++) ('إصحاح ${arabicDigits(k)}', k)], chapter, maxWidth: 120);
              if (c != null) { chapter = c; verse = 1; activeVerse = 1; _load(); }
            }, w: 94),
            const SizedBox(width: 6),
            _sel(verse == -1 ? 'متعدد (${arabicDigits(multiVerses.length)})' : verse == 0 ? 'كل الأعداد (${arabicDigits(maxVerse)})' : 'عدد ${arabicDigits(verse)}', key: _verseKey, () async {
              final v = await _menu<int>(_verseKey, [('كل الأعداد', 0), ('متعدد', -1), for (var k = 1; k <= maxVerse; k++) ('عدد ${arabicDigits(k)}', k)], verse, maxWidth: 140);
              if (v == null) return;
              if (v == -1) {
                await _pickMultiVerses(maxVerse);
              } else {
                setState(() { verse = v; if (v > 0) activeVerse = v; });
              }
            }, w: 130),
          ]),
          const SizedBox(height: 12),
          // صفّا أزرار يلائما العرض بلا تمرير أفقي (قراره، دفعة ١ بند ٥):
          // (الاختلافات، التشكيل، الترتيب) / (الفحص اللغوي، التمييز، −/+ بلا «حجم النص»، وضع التركيز).
          Align(alignment: AlignmentDirectional.centerStart, child: FittedBox(fit: BoxFit.scaleDown, child: Wrap(spacing: 8, runSpacing: 8, children: [
            _pill('الاختلافات', () => setState(() => showDifferences = !showDifferences), on: showDifferences),
            _pill('التشكيل', () => setState(() => hideTashkeel = !hideTashkeel), on: hideTashkeel),
            _pill('الترتيب', () => setState(() => reorderMode = !reorderMode), on: reorderMode),
            Builder(builder: (bc) => _pill('المفضلة', () => _openFavorites(bc))),
          ]))),
          const SizedBox(height: 8),
          Align(alignment: AlignmentDirectional.centerStart, child: FittedBox(fit: BoxFit.scaleDown, child: Wrap(spacing: 8, runSpacing: 8, children: [
            _pill('الفحص اللغوي', () {
              setState(() => inspectorMode = !inspectorMode);
              if (inspectorMode) _toast('انقر كلمة لفحصها. التمييز وتحديد الفقرات يتوقفان مؤقتًا حتى إيقاف الفحص.');
            }, on: inspectorMode),
            CompositedTransformTarget(
              link: _hlLink,
              // ألوان التمييز: نافذة منبثقة خفيفة من الزر لفوق، تقفل بضغطة ثانية (قراره، دفعة ١ بند ٢).
              child: _pill('التمييز', () => setState(() => highlightMode = !highlightMode), on: highlightMode),
            ),
            Container(
              height: 36, padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _round('−', () => _setFont(-1)),
                SizedBox(width: 26, child: Center(child: Text(arabicDigits(fontSize.round()), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)))),
                _round('＋', () => _setFont(1)),
              ]),
            ),
            Tooltip(message: 'وضع التركيز', child: GestureDetector(
              onTap: () => _setFocus(true),
              child: Container(width: 36, height: 36, alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: AsfarGlyph('focus', size: 20, stroke: 1.8)),
            )),
          ]))),
          // مرجع الاختلافات لكل لغة (يُحسب عليه فرق الكلمات).
          if (showDifferences)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final lang in {for (final v in _ordered) v.lang})
                  Builder(builder: (ctx) {
                    final opts = [for (final v in _ordered.where((x) => x.lang == lang)) (v.name, v.api)];
                    if (opts.length < 2) return const SizedBox.shrink();
                    final group = _ordered.firstWhere((x) => x.lang == lang, orElse: () => _ordered.first).group;
                    final cur = refByLang[lang];
                    final curName = cur == null ? 'بدون مرجع' : (_byId(cur)?.name ?? cur);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: GestureDetector(
                        onTap: () async {
                          final v = await _sheet<String>([('بدون مرجع', 'NONE'), ...opts]);
                          if (v != null) {
                            setState(() {
                              if (v == 'NONE') {
                                refByLang.remove(lang);
                              } else {
                                refByLang[lang] = v;
                              }
                            });
                            SharedPreferences.getInstance().then((p) => p.setString('asfar_compare_ref_by_lang_v1', jsonEncode(refByLang)));
                          }
                        },
                        child: Container(
                          height: 34, padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Text('مرجع $group: ', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                            Flexible(child: Text(curName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.accentText))),
                            Icon(Icons.keyboard_arrow_down, size: 16, color: AsfarPalette.muted),
                          ]),
                        ),
                      ),
                    );
                  }),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 20),
      if (loading) Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
      if (error != null)
        Row(children: [
          Expanded(child: Text(error!, style: TextStyle(color: AsfarPalette.muted))),
          GestureDetector(
            onTap: loading ? null : () => _load(),
            child: Text('إعادة المحاولة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accentText, decoration: TextDecoration.underline)),
          ),
        ]),
      if (!loading && selected.isEmpty)
        Padding(padding: EdgeInsets.all(24), child: Text('اختر ترجمة واحدة على الأقل لتظهر في المقارنة.', textAlign: TextAlign.center, style: TextStyle(color: AsfarPalette.muted))),
      if (!loading && error == null)
        for (final ns in (verse == -1 && nums.length > 1 ? [nums] : [for (final x in nums) [x]]))
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            // إطار برتقالي حوالين بطاقة العدد النشط (قراره، دفعة ١ بند ٩).
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: ns.contains(activeVerse) ? AsfarPalette.accent : AsfarPalette.border, width: ns.contains(activeVerse) ? 1.5 : 1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    GestureDetector(
                      onTap: () => setState(() => activeVerse = ns.first),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(50)),
                        child: Text('${book?.name ?? ''} ${arabicDigits(chapter)} : ${_vLabel(ns)}', style: TextStyle(fontSize: 11.52, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('المراجع حسب اللغة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  ]),
                  const Spacer(),
                  for (final a in [
                    (Icons.bookmark_border, 'حفظ في المحفوظات', () => _saveVerse(ns)),
                    (Icons.copy, 'نسخ نص الفقرة', () => _copyVerse(ns)),
                    (Icons.file_download_outlined, 'تصدير جدول المقارنة', () => _exportVerse(ns)),
                    (Icons.auto_awesome, 'تحليل الفقرة بالمساعد', () => _askAi(ns)),
                  ])
                    GestureDetector(
                      onTap: a.$3,
                      child: Container(
                        width: 44, height: 36, margin: const EdgeInsetsDirectional.only(start: 6), alignment: Alignment.center,
                        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                        child: Icon(a.$1, size: 16, color: AsfarPalette.text),
                      ),
                    ),
                ]),
              ),
              Container(height: 1, color: AsfarPalette.border, margin: const EdgeInsets.only(bottom: 10)),
              ..._versionRows(ns),
            ]),
          ),
    ]),
      // نافذة ألوان التمييز المنبثقة فوق زر «التمييز» (قراره: خفيفة من الزر لفوق).
      if (highlightMode)
        Positioned(
          left: 0, top: 0,
          child: CompositedTransformFollower(
            link: _hlLink,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topRight,
            followerAnchor: Alignment.bottomRight,
            offset: const Offset(0, -8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: AsfarPalette.inset,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AsfarPalette.border),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final c in hlColors.entries)
                  GestureDetector(
                    onTap: () {
                      setState(() => highlightColor = c.key);
                      SharedPreferences.getInstance().then((p) => p.setString('asfar_highlight_color', c.key));
                    },
                    child: Container(
                      width: 26, height: 26, margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: c.value,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: highlightColor == c.key ? AsfarPalette.accent : Colors.transparent, width: 2),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      // زر الخروج من وضع التركيز (أيقونة تحت شريط الحالة).
      if (focus)
        Positioned(left: 14, top: MediaQuery.paddingOf(context).top + 10, child: focusExitButton(context, () => _setFocus(false))),
    ]);
  }
}
