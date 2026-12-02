import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/abd_inbound.dart';
import '../core/account_sync.dart';
import '../core/nav_target.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import '../data/bible_repo.dart';
import '../data/compare_export.dart';
import '../data/dl_service.dart';
import '../data/translation_store.dart';
import 'abd.dart' show AbdBridge;
import '../data/lexical.dart';
import '../data/original_lang.dart' show bookCodes;
import '../data/quran_repo.dart' show arabicDigits, stripTashkeel;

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
  const CompareScreen({super.key, this.onSendToAbd});
  @override
  State<CompareScreen> createState() => CompareScreenState();
}

class CompareScreenState extends State<CompareScreen> {
  final repo = BibleRepo();
  // The page's 0.11.0 defaults: SVD, Beblia LA, Beblia GNA, KJV.
  final selected = <String>{'SVD', 'BEBLIA_LA', 'BEBLIA_GNA', 'KJV'};
  // الفهرس الحي: 151 ترجمة (ثابتة + HelloAO) مجمعة بلغاتها، يتحدث بكاش 24 ساعة.
  final _cat = <String, CmpV>{};
  List<CmpV> catalog = [];
  Future<void>? _catFuture;
  final openGroups = <String>{};
  String versionFilter = '';
  static const _groupOrder = ['العربية', 'اللهجات العربية', 'الإنجليزية', 'الفرنسية', 'الألمانية', 'اليونانية', 'العبرية', 'اللاتينية', 'السريانية'];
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
        } catch (_) {}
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
  int verse = 0; // 0 = all
  bool hideTashkeel = false, loading = true;
  Set<String> downloaded = {}; // منزّلة count in the الترجمات button, like the page
  bool showDifferences = true; // the page's default (state.showDifferences)
  // The page's المرجع per language (referenceByLang). ar: SVD; other languages have no reference.
  final refByLang = const {'ar': 'SVD'};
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
  Widget _verseText(CmpV v, int n) {
    final raw = data[v.api]![n]!;
    final shown = hideTashkeel ? stripTashkeel(raw) : raw;
    final style = TextStyle(fontSize: fontSize, height: 1.75, color: AsfarPalette.text);
    final refId = refByLang[v.lang];
    final refText = (showDifferences && refId != null && refId != v.api && selected.contains(refId)) ? (data[refId] ?? const {})[n] : null;
    if (refText == null) {
      final hl = highlights['${v.api}|$bookIdx|$chapter|$n'] ?? const <int, String>{};
      final ws = shown.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      if (highlightMode || inspectorMode) {
        return Wrap(spacing: 4, runSpacing: 2, children: [
          for (var k = 0; k < ws.length; k++)
            GestureDetector(
              onTap: () => inspectorMode ? _inspect(v, n, ws[k]) : _toggleHl(v, n, k),
              child: Container(color: hlColors[hl[k]]?.withValues(alpha: .45), child: Text(ws[k], style: style)),
            ),
        ]);
      }
      if (hl.isEmpty) return Text(shown, style: style);
      return Text.rich(TextSpan(children: [
        for (var k = 0; k < ws.length; k++) ...[
          if (k > 0) TextSpan(text: ' ', style: style),
          TextSpan(text: ws[k], style: hlColors[hl[k]] != null ? style.copyWith(backgroundColor: hlColors[hl[k]]!.withValues(alpha: .45)) : style),
        ],
      ]));
    }
    final words = diffWords(hideTashkeel ? stripTashkeel(refText) : refText, shown, v.lang == 'ar');
    const diffBg = Color(0x2EFF6B00), diffFg = Color(0xFFFFB380);
    final hl = highlights['${v.api}|$bookIdx|$chapter|$n'] ?? const <int, String>{};
    Color? bg(int k) {
      final c = hlColors[hl[k]];
      return c != null ? c.withValues(alpha: .45) : null;
    }
    if (highlightMode || inspectorMode) {
      return Wrap(spacing: 4, runSpacing: 2, children: [
        for (var k = 0; k < words.length; k++)
          GestureDetector(
            onTap: () => inspectorMode ? _inspect(v, n, words[k].$1) : _toggleHl(v, n, k),
            child: Container(
              color: bg(k) ?? (words[k].$2 ? diffBg : null),
              child: Text(words[k].$1, style: style.copyWith(color: bg(k) == null && words[k].$2 ? diffFg : style.color)),
            ),
          ),
      ]);
    }
    return Text.rich(TextSpan(children: [
      for (var k = 0; k < words.length; k++) ...[
        if (k > 0) TextSpan(text: ' ', style: style),
        bg(k) != null
            ? TextSpan(text: words[k].$1, style: style.copyWith(backgroundColor: bg(k)))
            : words[k].$2
                ? TextSpan(text: words[k].$1, style: style.copyWith(backgroundColor: diffBg, color: diffFg))
                : TextSpan(text: words[k].$1, style: style),
      ],
    ]));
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
  static const hlColors = {'yellow': Color(0xFFFACC15), 'red': Color(0xFFEF4444), 'green': Color(0xFF22C55E), 'blue': Color(0xFF3B82F6)};
  static const hlNames = {'yellow': 'أصفر', 'red': 'أحمر', 'green': 'أخضر', 'blue': 'أزرق'};
  // فحص لغوي: tap a word for its lexical card (the page's asfar20 inspector)
  bool inspectorMode = false;
  // focus-shortcut39: hide chrome and keep only the comparison
  static final focusMode = ValueNotifier<bool>(false);
  bool focus = false;

  List<CmpV> get _selVers => [for (final id in selected) if (_byId(id) != null) _byId(id)!];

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

  /// فحص لغوي: البطاقة اللغوية لكلمة من بطاقة مقارنة.
  Future<void> _inspect(CmpV v, int n, String token) async {
    final word = RegExp(r"[\p{L}\p{M}]+(?:['’־-][\p{L}\p{M}]+)*", unicode: true).firstMatch(token)?.group(0) ?? token;
    final code = bookIdx < bookCodes.length ? bookCodes[bookIdx] : null;
    final e = await LexicalService.inspect(
      word: word,
      language: v.lang,
      label: '$_bookName ${arabicDigits(chapter)} : ${arabicDigits(n)} · ${v.name}',
      context: data[v.api]?[n] ?? '',
      bookCode: code,
      chapter: chapter,
      verse: n,
      versionApi: v.api,
    );
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .8),
          child: ListView(padding: const EdgeInsets.all(18), children: [
            Text('البطاقة اللغوية', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            const SizedBox(height: 12),
            for (final f in [
              ('الكلمة', e.word),
              ('اللغة', e.language),
              ('الموضع', e.label),
              ('الجذر والأصل', e.root.isEmpty ? 'غير متاح' : e.root),
              ('التحليل الصرفي والنحوي', e.morphology.isEmpty ? 'غير متاح' : e.morphology),
              ('المعاني', e.meaning.isEmpty ? 'غير متاحة' : e.meaning),
              ('المقابلات والإحالات', e.cognates.isEmpty ? 'غير متاحة' : e.cognates),
              ('المصدر', e.source.isEmpty ? 'لا يوجد مصدر معجمي محمّل' : e.source),
              if (e.localStatus.isNotEmpty) ('حالة المحاذاة', e.localStatus),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f.$1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
                  const SizedBox(height: 2),
                  Directionality(
                    textDirection: f.$1 == 'الكلمة' || f.$1 == 'المعاني' ? TextDirection.ltr : TextDirection.rtl,
                    child: SizedBox(width: double.infinity, child: Text(f.$2, style: TextStyle(fontSize: 14, height: 1.6, color: AsfarPalette.text))),
                  ),
                ]),
              ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _pill('نسخ البطاقة', () async {
                await Clipboard.setData(ClipboardData(text: e.text()));
                _toast('تم النسخ');
              }),
              _pill('إرسال إلى المساعد · تجريبي', () {
                Navigator.pop(c);
                AbdBridge.ask('حلّل هذه الكلمة في سياقها، وافصل الموثق عن الاحتمال واذكر المصادر دون اختلاف:\n${e.text()}\nالسياق: ${e.context}');
                widget.onSendToAbd?.call();
              }),
            ]),
          ]),
        ),
      ),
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

  @override
  void initState() {
    super.initState();
    final cb = NavTarget.compareBook;
    if (cb != null) {
      bookIdx = cb;
      chapter = NavTarget.compareChapter ?? 1;
      verse = NavTarget.compareVerse ?? 0;
      NavTarget.compareBook = NavTarget.compareChapter = NavTarget.compareVerse = null;
    }
    _load();
    Future(() async {
      try {
        final ids = await TranslationStore.downloadedIds();
        if (mounted) setState(() => downloaded = ids);
      } catch (_) {}
      try {
        final p = await SharedPreferences.getInstance();
        final o = jsonDecode(p.getString('asfar_compare_order_v1') ?? '[]');
        final h = jsonDecode(p.getString('asfar_compare_hl_v1') ?? '{}') as Map;
        final c = p.getString('asfar_highlight_color') ?? 'yellow';
        if (!mounted) return;
        setState(() {
          if (o is List) order = [for (final x in o) '$x'];
          highlightColor = hlColors.containsKey(c) ? c : 'yellow';
          fontSize = (p.getDouble('asfar_compare_font_size_v1') ?? 19).clamp(12, 32);
          highlights = {for (final e in h.entries) e.key as String: {for (final x in (e.value as Map).entries) int.tryParse(x.key as String) ?? -1: x.value as String}..remove(-1)};
        });
      } catch (_) {}
    });
  }

  Future<void> _load() async {
    setState(() { loading = true; error = null; });
    try {
      await _ensureCatalog();
      books = await repo.books('arb_gna');
      if (chapter > books[bookIdx].chapters) chapter = 1;
      data.clear();
      for (final v in selected) {
        try {
          final cv = _byId(v);
          if (cv?.bv != null) {
            data[v] = await repo.verses(cv!.bv!, bookIdx, books[bookIdx].id, chapter);
          } else if (cv?.helloId != null) {
            data[v] = await _helloVerses(cv!.helloId!, books[bookIdx].id, chapter);
          } else {
            data[v] = {};
          }
        } catch (_) {
          data[v] = {};
        }
      }
      if (!mounted) return;
      setState(() => loading = false);
    } catch (_) {
      if (!mounted) return;
      setState(() { loading = false; error = 'تعذر التحميل. تحقق من الاتصال.'; });
    }
  }

  String get _bookName => books.isEmpty ? '' : books[bookIdx].name;

  /// The verse table for one verse (or the whole chapter when [only] is null),
  /// same markdown shape the page hands to the assistant.
  String _table(int? only) {
    final vs = _ordered;
    final ns = <int>{for (final e in data.values) ...e.keys}.toList()..sort();
    final b = StringBuffer('| العدد | ${vs.map((v) => v.shortName).join(' | ')} |\n|---|${vs.map((_) => '---').join('|')}|\n');
    for (final n in ns) {
      if (only != null && n != only) continue;
      b.writeln('| $_bookName $chapter:$n | ${vs.map((v) => (data[v.api]?[n] ?? '').replaceAll('|', '/')).join(' | ')} |');
    }
    return b.toString();
  }

  void _toast(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 1)));
  }

  /// نسخ نص الفقرة: الاسم إصحاح : عدد ثم [الترجمة]: النص لكل ترجمة، مثل الصفحة.
  Future<void> _copyVerse(int n) async {
    final b = StringBuffer('$_bookName ${arabicDigits(chapter)} : ${arabicDigits(n)}');
    for (final v in _ordered) {
      final t = data[v.api]?[n];
      if (t != null) b.write('\n[${v.name}]: $t');
    }
    await Clipboard.setData(ClipboardData(text: b.toString()));
    _toast('تم النسخ');
  }

  /// حفظ الفقرة في المحفوظات بنفس شكل الصفحة (اختيار قائمة + ملاحظة).
  Future<void> _saveVerse(int n) async {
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
        title: Text('حفظ في المحفوظات — $_bookName ${arabicDigits(chapter)} : ${arabicDigits(n)}',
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
      'range': null,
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
  Future<void> _exportVerse(int n) async {
    var format = 'png', layout = 'single';
    final p = await SharedPreferences.getInstance();
    format = p.getString('asfar_compare_export_format_v1') ?? 'png';
    layout = p.getString('asfar_compare_export_layout_v1') ?? 'single';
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
                    Icon(cur == v ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: AsfarPalette.accent),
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
    final ref = '$_bookName ${arabicDigits(chapter)} : ${arabicDigits(n)}';
    final sec = ExportSection(ref, [
      for (final v in _ordered)
        if (data[v.api]?[n] != null) ExportBlock(v.name, hideTashkeel ? stripTashkeel(data[v.api]![n]!) : data[v.api]![n]!, v.rtl),
    ]);
    try {
      final two = layout == 'double';
      final base = 'asfar_compare_${chapter}_$n';
      if (format == 'png') {
        _toast('جاري إنشاء الصورة…');
        await CompareExport.shareBytes(await CompareExport.png([sec], twoCols: two), base, 'png', ref);
      } else if (format == 'pdf') {
        _toast('جاري إنشاء PDF…');
        await CompareExport.shareBytes([await CompareExport.pdf([sec], twoCols: two)], base, 'pdf', ref);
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
  void _askAi(int n) {
    if (selected.isEmpty || data.isEmpty) return;
    final vs = _ordered.where((v) => data[v.api]?[n] != null).toList();
    final html = StringBuffer('<table><thead><tr><th>${_esc('$_bookName $chapter:$n')}</th>');
    for (final v in vs) {
      html.write('<th>${_esc(v.name)}</th>');
    }
    html.write('</tr></thead><tbody><tr><td>$n</td>');
    for (final v in vs) {
      html.write('<td>${_esc(data[v.api]![n]!)}</td>');
    }
    html.write('</tr></tbody></table>');
    AbdInbound.enqueueComparison(html.toString());
    widget.onSendToAbd?.call();
  }

  @override
  void dispose() {
    focusMode.value = false;
    super.dispose();
  }

  Future<T?> _sheet<T>(List<(String, T)> items) => showModalBottomSheet<T>(
        context: context,
        backgroundColor: AsfarPalette.card,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .7),
            child: ListView(shrinkWrap: true, children: [
              for (final i in items) ListTile(title: Text(i.$1, style: TextStyle(color: AsfarPalette.text)), onTap: () => Navigator.pop(c, i.$2)),
            ]),
          ),
        ),
      );

  Widget _sel(String t, VoidCallback f, {double? w}) => GestureDetector(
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

  Widget _pill(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 36, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
        ),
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
    final r = await showModalBottomSheet<Set<String>>(
      context: context,
      backgroundColor: AsfarPalette.card,
      isScrollControlled: true,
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
        Widget btn(String t, VoidCallback f) => GestureDetector(
              onTap: f,
              child: Container(
                height: 34, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center,
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AsfarPalette.text)),
              ),
            );
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
            child: Padding(
              padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('قوائم الترجمات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                    const SizedBox(height: 2),
                    Text('اضغط على أي لغة لفتح أو طيّ الترجمات', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    const SizedBox(height: 8),
                    Row(children: [
                      btn('تحديد الكل', () => set(() => tmp.addAll(visible.map((v) => v.api)))),
                      const SizedBox(width: 8),
                      btn('إلغاء تحديد الكل', () => set(() => tmp.removeAll(visible.map((v) => v.api)))),
                    ]),
                    const SizedBox(height: 8),
                    TextField(
                      style: TextStyle(color: AsfarPalette.text, fontSize: 14),
                      decoration: const InputDecoration(hintText: 'تصفية سريعة', isDense: true, prefixIcon: Icon(Icons.search, size: 18)),
                      onChanged: (t) => set(() => versionFilter = t),
                    ),
                  ]),
                ),
                Flexible(
                  child: ListView(shrinkWrap: true, children: [
                    if (catalog.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
                    for (final g in keys) ...[
                      InkWell(
                        onTap: () => set(() => openGroups.contains(g) ? openGroups.remove(g) : openGroups.add(g)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(children: [
                            Expanded(child: Text('$g (${arabicDigits(groups[g]!.where((v) => tmp.contains(v.api)).length)}/${arabicDigits(groups[g]!.length)})', style: TextStyle(fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                            Icon(q.isNotEmpty || openGroups.contains(g) ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, color: AsfarPalette.muted),
                          ]),
                        ),
                      ),
                      if (q.isNotEmpty || openGroups.contains(g))
                        for (final v in groups[g]!)
                          CheckboxListTile(
                            dense: true,
                            value: tmp.contains(v.api),
                            activeColor: AsfarPalette.accent,
                            title: Text(v.name, style: TextStyle(color: AsfarPalette.text, fontSize: 14)),
                            onChanged: (x) => set(() { x == true ? tmp.add(v.api) : tmp.remove(v.api); }),
                          ),
                    ],
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: GestureDetector(
                    onTap: () => Navigator.pop(c, tmp),
                    child: Container(height: 42, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                        child: const Text('تم', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                  ),
                ),
              ]),
            ),
          ),
        );
      }),
    );
    if (r != null) { selected..clear()..addAll(r); _load(); }
  }

  Widget _versionCard(CmpV v, int n, {Key? key, int? dragIndex}) => Container(
        key: key,
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(16, 9, 16, 8),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(v.name, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.accent))),
            if (dragIndex != null)
              ReorderableDragStartListener(
                index: dragIndex,
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4), child: Icon(Icons.drag_handle, size: 20, color: AsfarPalette.muted)),
              ),
          ]),
          const SizedBox(height: 6),
          Directionality(
            textDirection: v.rtl ? TextDirection.rtl : TextDirection.ltr,
            child: SizedBox(width: double.infinity, child: _verseText(v, n)),
          ),
        ]),
      );

  /// بطاقات الترجمات للفقرة؛ في وضع الترتيب تُسحب بقبضة السحب (ReorderableListView).
  List<Widget> _versionRows(int n) {
    final vs = [for (final v in _ordered) if ((data[v.api] ?? {})[n] != null) v];
    if (!reorderMode) return [for (final v in vs) _versionCard(v, n)];
    final ids = [for (final v in vs) v.api];
    return [
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorder: (a, b) => _reorder(ids, a, b),
        children: [for (var k = 0; k < vs.length; k++) _versionCard(vs[k], n, key: ValueKey('${vs[k].api}|$n'), dragIndex: k)],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final book = books.isEmpty ? null : books[bookIdx];
    final maxVerse = data.values.fold<int>(0, (m, e) => e.keys.fold(m, (a, b) => b > a ? b : a));
    final nums = [for (var i = 1; i <= maxVerse; i++) if (verse == 0 || verse == i) i];
    return Stack(children: [
      ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      if (!focus) Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(children: [
          GestureDetector(
            onTap: _pickVersions,
            child: Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
                child: Text('الترجمات (${arabicDigits(selected.length)} مختارة · ${arabicDigits(selected.where((a) => downloaded.contains(a)).length)} منزّلة)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white))),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: _sel(book?.name ?? '', () async {
              if (books.isEmpty) return;
              final i = await _sheet<int>([for (var k = 0; k < books.length; k++) (books[k].name, k)]);
              if (i != null) { bookIdx = i; chapter = 1; verse = 0; _load(); }
            })),
            const SizedBox(width: 6),
            _sel('إصحاح ${arabicDigits(chapter)}', () async {
              if (book == null) return;
              final c = await _sheet<int>([for (var k = 1; k <= book.chapters; k++) ('إصحاح ${arabicDigits(k)}', k)]);
              if (c != null) { chapter = c; verse = 0; _load(); }
            }, w: 94),
            const SizedBox(width: 6),
            _sel(verse == 0 ? 'كل الأعداد (${arabicDigits(maxVerse)})' : 'عدد ${arabicDigits(verse)}', () async {
              final v = await _sheet<int>([('كل الأعداد', 0), for (var k = 1; k <= maxVerse; k++) ('عدد ${arabicDigits(k)}', k)]);
              if (v != null) setState(() => verse = v);
            }, w: 130),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _pill(hideTashkeel ? 'إظهار التشكيل' : 'إخفاء التشكيل', () => setState(() => hideTashkeel = !hideTashkeel)),
            _pill(showDifferences ? 'إخفاء الفروق' : 'إظهار الفروق', () => setState(() => showDifferences = !showDifferences)),
            _round('−', () => _setFont(-1)),
            Text(arabicDigits(fontSize.round()), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
            _round('＋', () => _setFont(1)),
            _pill('☷ ترتيب', () => setState(() => reorderMode = !reorderMode)),
            _pill('تمييز', () => setState(() => highlightMode = !highlightMode)),
            _pill(inspectorMode ? 'إيقاف الفحص' : 'فحص لغوي', () {
              setState(() => inspectorMode = !inspectorMode);
              if (inspectorMode) _toast('انقر كلمة لفحصها. التمييز وتحديد الفقرات يتوقفان مؤقتًا حتى إيقاف الفحص.');
            }),
          ]),
          if (highlightMode)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final c in hlColors.entries)
                  GestureDetector(
                    onTap: () {
                      setState(() => highlightColor = c.key);
                      SharedPreferences.getInstance().then((p) => p.setString('asfar_highlight_color', c.key));
                    },
                    child: Container(
                      width: 26, height: 26, margin: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: c.value,
                        shape: BoxShape.circle,
                        border: Border.all(color: highlightColor == c.key ? AsfarPalette.text : Colors.transparent, width: 2),
                      ),
                    ),
                  ),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 20),
      if (loading) Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AsfarPalette.accent))),
      if (error != null) Text(error!, style: TextStyle(color: AsfarPalette.muted)),
      if (!loading && selected.isEmpty)
        Padding(padding: EdgeInsets.all(24), child: Text('اختر ترجمة واحدة على الأقل لتظهر في المقارنة.', textAlign: TextAlign.center, style: TextStyle(color: AsfarPalette.muted))),
      if (!loading && error == null)
        for (final n in nums)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(50)),
                      child: Text('${book?.name ?? ''} ${arabicDigits(chapter)} : ${arabicDigits(n)}', style: TextStyle(fontSize: 11.52, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
                    ),
                    const SizedBox(height: 4),
                    Text('المراجع حسب اللغة', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                  ]),
                  const Spacer(),
                  for (final a in [
                    (Icons.bookmark_border, 'حفظ في المحفوظات', () => _saveVerse(n)),
                    (Icons.copy, 'نسخ نص الفقرة', () => _copyVerse(n)),
                    (Icons.file_download_outlined, 'تصدير جدول المقارنة', () => _exportVerse(n)),
                    (Icons.auto_awesome, 'تحليل الفقرة بالمساعد', () => _askAi(n)),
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
              ..._versionRows(n),
            ]),
          ),
    ]),
      // focus-shortcut39: ثابت أسفل اليسار، يخفي كل شيء عدا المقارنة
      Positioned(
        left: 14, bottom: 34,
        child: GestureDetector(
          onTap: () => _setFocus(!focus),
          child: Container(
            width: 38, height: 38, alignment: Alignment.center,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
            child: Icon(focus ? Icons.fullscreen_exit : Icons.fullscreen, size: 18, color: AsfarPalette.text),
          ),
        ),
      ),
    ]);
  }
}
