import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/quotes_catalog.dart';
import '../data/refs.dart';
import 'personal.dart';
import 'quote_pickers.dart';
import 'theme.dart';
import '../screens/home.dart' show svgIcon;
import 'witness.dart';
import '../core/log.dart';

/// The site's quote28 «@» insertion: typing @ at a line start or after a space opens
/// the source menu; picking a source inserts a colored reference token into the text.
/// Token formats (shared with the page): [[WITNESS|..]], [[QURAN|..]], [[CHAT|id|title]],
/// [[ASFAI|id|title]], [[LINK29|uri-encoded json]], [[QUOTE28|uri-encoded json]].
class AtInsert {
  AtInsert._();

  // The page's source list (asfarQuotes28 sources), in order.
  static const sources = <(String, String, String)>[
    ('quran', '۞', 'القرآن الكريم'),
    ('bible', '▤', 'الكتاب المقدس'),
    ('jewish', '✡', 'التقليد اليهودي'),
    ('church', '☧', 'التقليد الكنسي'),
    ('sunna', '☪', 'السنة النبوية'),
    ('qtafsir', '۞', 'تفسير القرآن'),
    ('btafsir', '✎', 'تفسير الكتاب المقدس'),
    ('chat', '◌', 'المحادثات'),
    ('quotes', '❝', 'اقتباساتي'),
    ('link', '↗', 'إضافة رابط'),
  ];

  /// The page's token colors (light/dark), from the quote28 CSS.
  static Color tokenColor(String source) {
    final dark = ThemeController.instance.dark;
    switch (source) {
      case 'bible':
        return dark ? const Color(0xFFA5A7FF) : const Color(0xFF6366C9);
      case 'quran':
        return dark ? const Color(0xFF6DC69C) : const Color(0xFF24835D);
      case 'chat':
        return dark ? const Color(0xFFF3AC6E) : const Color(0xFFC36B21);
      case 'church':
        return dark ? const Color(0xFFD4A2D9) : const Color(0xFFA16BA7);
      case 'jewish':
        return dark ? const Color(0xFFF3929B) : const Color(0xFFC84952);
      default:
        return AsfarPalette.accent;
    }
  }

  static final _tokenRe = RegExp(r'\[\[(WITNESS|QURAN|CHAT|ASFAI|LINK29|QUOTE28)\|([^\]]*)\]\]');

  /// The label a token renders as (the page's renderNoteWithWitnesses + quote28 overrides).
  static (String, String) _label(String kind, String payload) {
    final d = ParallelsData.instance;
    final p = payload.split('|');
    switch (kind) {
      case 'WITNESS':
        if (p.length >= 5) {
          final b = int.tryParse(p[1]) ?? 0;
          final bn = (b >= 1 && b <= 66) ? d.bookNames[b - 1] : p[1];
          return ('$bn ${Personal.arNum(int.tryParse(p[2]) ?? 0)} : ${Personal.arNum(int.tryParse(p[3]) ?? 0)} ${p[4]}', 'bible');
        }
        return (payload, 'bible');
      case 'QURAN':
        if (p.length >= 3) return ('${p[2]} : ${Personal.arNum(int.tryParse(p[1]) ?? 0)}', 'quran');
        return (payload, 'quran');
      case 'CHAT':
      case 'ASFAI':
        return (p.length >= 2 ? p.sublist(1).join('|') : payload, 'chat');
      case 'LINK29':
        try {
          final j = jsonDecode(Uri.decodeComponent(payload));
          final url = _safeLink('${j['url'] ?? ''}');
          final label = '${j['label'] ?? ''}';
          if (url == null || label.trim().isEmpty || label.length > 1000) return ('[رابط غير صالح]', 'link');
          return (label, 'link');
        } catch (_) {
          return ('[رابط غير صالح]', 'link');
        }
      case 'QUOTE28':
        try {
          final j = jsonDecode(Uri.decodeComponent(payload));
          final source = '${j['source'] ?? ''}';
          if (!['jewish', 'church', 'sunna', 'qtafsir', 'btafsir', 'quotes'].contains(source)) return ('[اقتباس غير صالح]', 'quote');
          return ('${j['label'] ?? ''}', source);
        } catch (_) {
          return ('[اقتباس غير متاح]', 'quote');
        }
    }
    return (payload, 'quote');
  }

  /// Rich-text rendering of a note body: tokens become colored spans like the page.
  /// [onTokenTap] (اختياري) يجعل كل رمز قابلًا للضغط — مثل معاينة الرابط المدرج في الموقع.
  static InlineSpan noteSpans(String text, {TextStyle? base, void Function(String token)? onTokenTap}) {
    final spans = <InlineSpan>[];
    var i = 0;
    for (final m in _tokenRe.allMatches(text)) {
      if (m.start > i) spans.add(TextSpan(text: text.substring(i, m.start)));
      final (label, source) = _label(m[1]!, m[2]!);
      spans.add(TextSpan(
        text: label,
        style: TextStyle(color: tokenColor(source), decoration: source == 'link' ? TextDecoration.underline : null),
        recognizer: onTokenTap == null ? null : (TapGestureRecognizer()..onTap = () => onTokenTap(m[0]!)),
      ));
      i = m.end;
    }
    if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
    return TextSpan(style: base, children: spans);
  }

  /// كل وسوم الشواهد في نص، بترتيب ظهورها وبلا تكرار.
  static List<String> tokensIn(String text) {
    final out = <String>[];
    for (final m in _tokenRe.allMatches(text)) {
      if (!out.contains(m[0]!)) out.add(m[0]!);
    }
    return out;
  }

  /// النص نفسه بعد استبدال كل وسم بعنوانه المقروء، للعرض في نص متصل.
  static String plainWithLabels(String text) =>
      text.replaceAllMapped(_tokenRe, (m) => _label(m[1]!, m[2]!).$1);

  /// Arabic name of a token's source section (for attachment chips and witness labels).
  static String sourceName(String token) {
    final m = _tokenRe.firstMatch(token);
    if (m == null) return 'شاهد نصي';
    final kind = m[1]!;
    if (kind == 'WITNESS') return 'الكتاب المقدس';
    if (kind == 'QURAN') return 'القرآن الكريم';
    if (kind == 'CHAT' || kind == 'ASFAI') return 'محادثة';
    if (kind == 'LINK29') return 'رابط';
    final src = _label(kind, m[2]!).$2;
    return switch (src) {
      'sunna' => 'كتب السنة',
      'jewish' => 'التقليد اليهودي',
      'church' => 'التقليد الكنسي',
      'qtafsir' => 'تفاسير القرآن الكريم',
      'btafsir' => 'تفاسير الكتاب المقدس',
      'quotes' => 'اقتباساتي',
      _ => 'شاهد نصي',
    };
  }

  /// The display label of a token (e.g. «البقرة : 255»), for chips and titles.
  static String tokenLabel(String token) {
    final m = _tokenRe.firstMatch(token);
    if (m == null) return token;
    return _label(m[1]!, m[2]!).$1;
  }

  /// Parses a WITNESS/QURAN token into (kind, fields) for live content resolution; null if not a text token.
  static (String, List<String>)? parseTextToken(String token) {
    final m = RegExp(r'^\[\[(WITNESS|QURAN)\|([^\]]*)\]\]$').firstMatch(token.trim());
    if (m == null) return null;
    return (m[1]!, m[2]!.split('|'));
  }

  /// Plain-text view with tokens replaced by their labels (search, previews).
  static String displayText(String text) {
    return text.replaceAllMapped(_tokenRe, (m) => _label(m[1]!, m[2]!).$1);
  }

  // The page's safeLink: http(s) only, no credentials, no control/space chars.
  static String? _safeLink(String value) {
    if (value.length > 8192 || RegExp(r'[\u0000-\u0020\u007f]').hasMatch(value)) return null;
    final u = Uri.tryParse(value);
    if (u == null || !(u.isScheme('https') || u.isScheme('http'))) return null;
    if (u.host.isEmpty || u.userInfo.isNotEmpty) return null;
    return value;
  }

  static Future<void> _message(BuildContext context, String title, String body) {
    return showDialog(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text(title, style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
        content: Text(body, style: TextStyle(color: AsfarPalette.text, fontSize: 13, height: 1.7)),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
      ),
    );
  }

  /// Opens the source menu for the field [ctl]; [pos] is the index of the typed '@'.
  /// Returns the chosen token (already excluding the '@') or null.
  static Future<String?> pick(BuildContext context) async {
    final source = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        backgroundColor: AsfarPalette.card,
        title: Text('مصدر الاقتباس', style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
        children: [
          for (final s in sources)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(d, s.$1),
              child: Row(children: [
                Builder(builder: (_) {
                  // نفس أيقونات وألوان بطاقات أقسام القراءة.
                  const icons = {'quran': 'rd_quran', 'bible': 'rd_bible', 'jewish': 'rd_jewish', 'church': 'rd_church', 'sunna': 'rd_sunna', 'qtafsir': 'rd_tafsir_quran', 'btafsir': 'rd_tafsir_bible', 'chat': 'at_chat', 'quotes': 'dr_saved', 'link': 'at_link'};
                  final cols = {'quran': const Color(0xFF10B981), 'sunna': const Color(0xFF22C55E), 'qtafsir': const Color(0xFF0EA5E9), 'bible': const Color(0xFF6366F1), 'church': const Color(0xFFA855F7), 'btafsir': const Color(0xFFF43F5E), 'jewish': const Color(0xFFEF4444), 'chat': AsfarPalette.accent, 'quotes': AsfarPalette.accent, 'link': AsfarPalette.muted};
                  final c = cols[s.$1] ?? AsfarPalette.text;
                  return Container(
                    width: 34, height: 34,
                    decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
                    child: Center(child: svgIcon(icons[s.$1] ?? 'rd_bible', c, 20)),
                  );
                }),
                const SizedBox(width: 12),
                Text(s.$3, style: TextStyle(fontSize: 14, color: AsfarPalette.text)),
              ]),
            ),
        ],
      ),
    );
    if (source == null || !context.mounted) return null;
    switch (source) {
      case 'bible':
      case 'quran':
        return WitnessPicker.show(context, initial: source);
      case 'chat':
        return _chatPick(context);
      case 'link':
        return _linkForm(context);
      case 'sunna':
        return QuotePickers.sunna(context);
      case 'jewish':
        return QuotePickers.jewish(context);
      case 'church':
        return QuotePickers.church(context);
      case 'qtafsir':
        return QuotePickers.qtafsir(context);
      case 'btafsir':
        return QuotePickers.btafsir(context);
      case 'quotes':
        return _quotesPick(context);
    }
    return null;
  }

  /// Replaces the '@' at [pos] in [ctl] with [token] and moves the caret after it.
  static void commit(TextEditingController ctl, int pos, String token) {
    if (ctl is RichNoteController) { ctl.commitToken(pos, token); return; }
    final v = ctl.text;
    if (pos < 0 || pos > v.length) return;
    final del = (pos < v.length && v[pos] == '@') ? 1 : 0;
    ctl.value = TextEditingValue(
      text: v.substring(0, pos) + token + v.substring(pos + del),
      selection: TextSelection.collapsed(offset: pos + token.length),
    );
  }

  /// «اقتباساتي»: شجرة مجلدات الاقتباسات المحفوظة، ببحث في الأسماء والمسارات.
  /// تُدرج شاهدًا QUOTE28 مصدره quotes فيظهر بوسم المجلد والاسم، ويفتح الصورة من رابطها.
  static Future<String?> _quotesPick(BuildContext context) async {
    QuotesCatalog cat;
    try {
      cat = await QuotesCatalog.load();
    } catch (e) {
      quietCatch(e);
      if (context.mounted) {
        await _message(context, 'إدراج من اقتباساتي',
            'تعذّر تحميل فهرس الاقتباسات. افتح «اقتباساتي» مرة واحدة (يحتاج إنترنت أول مرة) ثم أعد المحاولة.');
      }
      return null;
    }
    if (!context.mounted) return null;
    if (cat.images.isEmpty) {
      await _message(context, 'إدراج من اقتباساتي', 'لا توجد اقتباسات محفوظة بعد. نزّل مجلد اقتباسات من المكتبة أولًا.');
      return null;
    }
    final folderName = {for (final f in cat.folders) f.id: f.name};
    var q = '';
    final ctl = TextEditingController();
    String sub(QuoteImage i) {
      final f = folderName[i.folder] ?? '';
      final pth = i.path.trim();
      return [f, pth].where((x) => x.trim().isNotEmpty).join(' · ');
    }

    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        final l = q.toLowerCase();
        final items = q.isEmpty
            ? cat.images
            : [
                for (final i in cat.images)
                  if (i.name.toLowerCase().contains(l) || i.path.toLowerCase().contains(l) || (folderName[i.folder] ?? '').toLowerCase().contains(l)) i
              ];
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('إدراج من اقتباساتي', style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
          content: SizedBox(
            width: double.maxFinite,
            height: 340,
            child: Column(children: [
              TextField(
                controller: ctl,
                onChanged: (v) => ss(() => q = v.trim()),
                style: TextStyle(color: AsfarPalette.text, fontSize: 13),
                decoration: const InputDecoration(hintText: 'بحث في المجلدات والاقتباسات'),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: items.isEmpty
                    ? Center(child: Text('لا نتائج', style: TextStyle(color: AsfarPalette.muted, fontSize: 12.5)))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (_, k) {
                          final i = items[k];
                          return ListTile(
                            dense: true,
                            title: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AsfarPalette.text, fontSize: 13)),
                            subtitle: Text(sub(i), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AsfarPalette.muted, fontSize: 11)),
                            onTap: () {
                              final label = [folderName[i.folder] ?? '', i.name]
                                  .where((x) => x.trim().isNotEmpty)
                                  .join(' · ')
                                  .replaceAll(RegExp(r'[|\[\]]'), ' ')
                                  .trim();
                              final payload = jsonEncode({'source': 'quotes', 'label': label, 'text': '', 'url': i.url, 'license': ''});
                              Navigator.pop(d, '[[QUOTE28|${Uri.encodeComponent(payload)}]]');
                            },
                          );
                        },
                      ),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  static Future<String?> _chatPick(BuildContext context) async {
    List<dynamic> chats = [];
    try {
      final raw = (await SharedPreferences.getInstance()).getString('asfar_ai_history_v1');
      if (raw != null) chats = jsonDecode(raw) as List;
    } catch (e) { quietCatch(e); }
    if (!context.mounted) return null;
    if (chats.isEmpty) {
      await _message(context, 'إدراج محادثة من السجل', 'لا توجد محادثات محفوظة في السجل بعد.');
      return null;
    }
    var q = '';
    final ctl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        List<Map<String, dynamic>> items() {
          final all = [for (final c in chats) if (c is Map) Map<String, dynamic>.from(c)];
          all.sort((a, b) {
            final dp = ((b['pinned'] == true) ? 1 : 0) - ((a['pinned'] == true) ? 1 : 0);
            return dp != 0 ? dp : '${b['updated'] ?? ''}'.compareTo('${a['updated'] ?? ''}');
          });
          if (q.isEmpty) return all;
          final l = q.toLowerCase();
          return [for (final c in all) if ('${c['title'] ?? ''}'.toLowerCase().contains(l) || jsonEncode(c['messages'] ?? []).toLowerCase().contains(l)) c];
        }

        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('إدراج محادثة من السجل', style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
          content: SizedBox(
            width: double.maxFinite, height: 320,
            child: Column(children: [
              TextField(
                controller: ctl,
                onChanged: (v) => ss(() => q = v.trim()),
                style: TextStyle(color: AsfarPalette.text, fontSize: 13),
                decoration: const InputDecoration(hintText: 'بحث في المحادثات'),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(shrinkWrap: true, children: [
                  for (final c in items())
                    ListTile(
                      dense: true,
                      title: Text('${c['title'] ?? 'محادثة'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AsfarPalette.text, fontSize: 13)),
                      subtitle: Text('${Personal.arNum((c['messages'] is List) ? (c['messages'] as List).length : 0)} رسالة', style: TextStyle(color: AsfarPalette.muted, fontSize: 11)),
                      onTap: () {
                        final title = '${c['title'] ?? 'محادثة'}'.replaceAll(RegExp(r'[|\[\]]'), ' ').trim();
                        Navigator.pop(d, '[[ASFAI|${c['id']}|${title.isEmpty ? 'محادثة' : title}]]');
                      },
                    ),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
        );
      }),
    );
  }

  static Future<String?> _linkForm(BuildContext context) async {
    final url = TextEditingController(), label = TextEditingController();
    String? err;
    final r = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, ss) {
        return AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text('إضافة رابط', style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: url, keyboardType: TextInputType.url, style: TextStyle(color: AsfarPalette.text, fontSize: 13), decoration: const InputDecoration(hintText: 'https://example.org', labelText: 'الرابط')),
            const SizedBox(height: 8),
            TextField(controller: label, maxLength: 1000, style: TextStyle(color: AsfarPalette.text, fontSize: 13), decoration: const InputDecoration(hintText: 'النص الظاهر في الملاحظة')),
            Text('أدخل رابطًا كاملًا يبدأ بـ https:// أو http://. يفتح في نافذة أو تبويب جديد.', style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(err!, style: const TextStyle(fontSize: 12, color: Colors.redAccent))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('إلغاء')),
            TextButton(
              onPressed: () {
                final href = _safeLink(url.text.trim());
                if (href == null) {
                  ss(() => err = 'اكتب رابط ويب صالحًا يبدأ بـ https:// أو http://، بدون بيانات تسجيل دخول.');
                  return;
                }
                if (label.text.trim().isEmpty) {
                  ss(() => err = 'اكتب النص الذي سيظهر للرابط.');
                  return;
                }
                Navigator.pop(d, true);
              },
              child: const Text('إدراج الرابط'),
            ),
          ],
        );
      }),
    );
    if (r != true) return null;
    return '[[LINK29|${Uri.encodeComponent(jsonEncode({'url': _safeLink(url.text.trim()), 'label': label.text.trim()}))}]]';
  }

  /// فك كيانات HTML الشائعة — الموقع يعرض النص الخام (&#39;)، والتطبيق يعرض نصًا نظيفًا.
  static String decodeEntities(String s) {
    return s
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) => String.fromCharCode((int.tryParse(m[1]!, radix: 16) ?? 0)))
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) => String.fromCharCode((int.tryParse(m[1]!) ?? 0)))
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
  }

  /// معاينة الرابط المدرج (بند 8): الضغط على الشاهد يفتح نافذة فيها إغلاق + عنوان المصدر +
  /// النص + الترخيص، لكل المصادر ما عدا المحادثات والروابط.
  static Future<void> preview(BuildContext context, String token) async {
    final m = RegExp(r'^\[\[(WITNESS|QURAN|CHAT|ASFAI|LINK29|QUOTE28)\|([^\]]*)\]\]$').firstMatch(token.trim());
    if (m == null) return;
    final kind = m[1]!;
    if (kind == 'CHAT' || kind == 'ASFAI' || kind == 'LINK29') return;
    final (label, source) = _label(kind, m[2]!);
    var text = '';
    if (kind == 'QUOTE28') {
      try {
        final j = jsonDecode(Uri.decodeComponent(m[2]!));
        text = decodeEntities('${j['text'] ?? ''}');
      } catch (e) { quietCatch(e); }
    } else {
      try {
        text = await WitnessPicker.resolveTokenText(token);
      } catch (e) { quietCatch(e); }
    }
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: AsfarPalette.card,
        title: Text(label, style: TextStyle(color: AsfarPalette.text, fontSize: 15)),
        content: SizedBox(
          width: double.maxFinite,
          height: 340,
          child: ListView(shrinkWrap: true, children: [
            Text(sourceName(token), style: TextStyle(color: AsfarPalette.accentText, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(text.isEmpty ? 'تعذر جلب النص الآن؛ تحقق من الاتصال بالإنترنت.' : text, style: TextStyle(color: AsfarPalette.text, fontSize: 13.5, height: 1.9)),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('إغلاق'))],
      ),
    );
  }

}

/// A text field with the site's @ trigger: typing @ at a line start or after a space
/// opens the source menu; the picked source's token replaces the '@'.
class AtInsertField extends StatefulWidget {
  final TextEditingController controller;
  final InputDecoration? decoration;
  final int? minLines, maxLines;
  final TextStyle? style;
  final ValueChanged<String>? onChanged;
  const AtInsertField({super.key, required this.controller, this.decoration, this.minLines, this.maxLines, this.style, this.onChanged});

  @override
  State<AtInsertField> createState() => _AtInsertFieldState();
}

class _AtInsertFieldState extends State<AtInsertField> {
  bool _open = false;

  Future<void> _check(String v) async {
    widget.onChanged?.call(widget.controller is RichNoteController ? widget.controller.text : v);
    if (_open) return;
    final sel = widget.controller.selection;
    final caret = sel.isValid ? sel.baseOffset : v.length;
    if (caret < 0 || caret > v.length) return;
    if (!RegExp(r'(?:^|\s)@$').hasMatch(v.substring(0, caret))) return;
    _open = true;
    final pos = caret - 1;
    try {
      final token = await AtInsert.pick(context);
      if (token != null) {
        AtInsert.commit(widget.controller, pos, token);
        widget.onChanged?.call(widget.controller.text);
      }
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      style: widget.style,
      decoration: widget.decoration,
      onChanged: _check,
    );
  }
}


/// حقل ملاحظة تظهر فيه رموز الاقتباس كهايبر لينك ملوّن (كما في وضع المعاينة) بدل النص الخام.
/// داخليًا كل رمز حرف واحد (منطقة الاستخدام الخاص)، فيُحذف بزر الحذف مرة واحدة، و[text] يعيد
/// دائمًا النص الخام الأصلي بالرموز كاملة فلا يتغير الحفظ ولا النسخ ولا السجل.
class RichNoteController extends TextEditingController {
  final Map<String, String> _tok = {}; // placeholder char -> raw token
  final Map<String, String> _rev = {}; // raw token -> placeholder char

  RichNoteController({String raw = ''}) {
    text = raw;
  }

  String _toPh(String raw) => raw.replaceAllMapped(AtInsert._tokenRe, (m) {
        final t = m[0]!;
        return _rev.putIfAbsent(t, () {
          final c = String.fromCharCode(0xE000 + _tok.length);
          _tok[c] = t;
          return c;
        });
      });

  String _toRaw(String ph) {
    if (_tok.isEmpty) return ph;
    final b = StringBuffer();
    for (final r in ph.runes) {
      final c = String.fromCharCode(r);
      b.write(_tok[c] ?? c);
    }
    return b.toString();
  }

  @override
  String get text => _toRaw(value.text);

  @override
  set text(String raw) {
    value = TextEditingValue(text: _toPh(raw), selection: const TextSelection.collapsed(offset: -1));
  }

  /// يدرج [raw] (قد يحوي رموزًا) مكان التحديد الحالي.
  void insertRaw(String raw) {
    final v = value;
    final s = v.selection.isValid ? v.selection.start : v.text.length;
    final e = v.selection.isValid ? v.selection.end : v.text.length;
    final ph = _toPh(raw);
    value = TextEditingValue(text: v.text.replaceRange(s, e, ph), selection: TextSelection.collapsed(offset: s + ph.length));
  }

  void commitToken(int pos, String token) {
    final v = value.text;
    if (pos < 0 || pos > v.length) return;
    final del = (pos < v.length && v[pos] == '@') ? 1 : 0;
    final ph = _toPh(token);
    value = TextEditingValue(text: v.substring(0, pos) + ph + v.substring(pos + del), selection: TextSelection.collapsed(offset: pos + ph.length));
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (_tok.isEmpty) return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    final spans = <InlineSpan>[];
    final buf = StringBuffer();
    void flush() {
      if (buf.isNotEmpty) { spans.add(TextSpan(text: buf.toString())); buf.clear(); }
    }
    for (final r in value.text.runes) {
      final c = String.fromCharCode(r);
      final raw = _tok[c];
      final m = raw == null ? null : AtInsert._tokenRe.firstMatch(raw);
      if (m == null) { buf.write(c); continue; }
      flush();
      final (label, source) = AtInsert._label(m[1]!, m[2]!);
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: GestureDetector(
          onTap: () => AtInsert.preview(context, raw!),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 230),
            child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: (style ?? const TextStyle()).copyWith(color: AtInsert.tokenColor(source), decoration: source == 'link' ? TextDecoration.underline : null)),
          ),
        ),
      ));
    }
    flush();
    return TextSpan(style: style, children: spans);
  }
}
