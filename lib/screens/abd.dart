import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme.dart';

const _kCfg = 'asfar_abd_cfg_v1';
const _kChats = 'asfar_abd_chats_v1';

const _system = 'أنت "العبد العبراني"، مساعد لدراسة الكتاب المقدس والقرآن والنصوص العبرية واليونانية. '
    'أجب بالعربية بدقة. اكتب العبرية بالحروف العبرية فقط. عند المقارنة استخدم جدولاً (Markdown).';

class AbdConfig {
  String baseUrl, model, key;
  bool sources; // further-reading sources (experimental)
  String channels; // priority YouTube channels, one per line
  AbdConfig({this.baseUrl = 'https://api.openai.com/v1', this.model = '', this.key = '', this.sources = false, this.channels = ''});
  Map<String, dynamic> toJson() => {'u': baseUrl, 'm': model, 'k': key, 's': sources, 'c': channels};
  static AbdConfig from(Map<String, dynamic> j) => AbdConfig(
      baseUrl: j['u'] ?? 'https://api.openai.com/v1', model: j['m'] ?? '', key: j['k'] ?? '', sources: j['s'] ?? false, channels: j['c'] ?? '');
  bool get ready => key.isNotEmpty && model.isNotEmpty;
}

class AbdMsg {
  String role, text;
  AbdMsg(this.role, this.text);
}

/// Any OpenAI-compatible provider (assistant connection accepts any AI provider).
class AbdClient {
  static Future<String> chat(AbdConfig c, List<AbdMsg> msgs) async {
    final r = await http
        .post(Uri.parse('${c.baseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${c.key}'},
            body: jsonEncode({
              'model': c.model,
              'messages': [
                {'role': 'system', 'content': _system},
                for (final m in msgs) {'role': m.role, 'content': m.text},
              ],
            }))
        .timeout(const Duration(seconds: 90));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    return (j['choices'][0]['message']['content'] as String).trim();
  }
}

Widget _btn(String t, VoidCallback f, {bool accent = false, double h = 40, Color? color}) => GestureDetector(
      onTap: f,
      child: Container(
        height: h, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
        decoration: BoxDecoration(color: color ?? (accent ? AsfarPalette.accent : AsfarPalette.inset), borderRadius: BorderRadius.circular(14)),
        child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: accent || color != null ? Colors.white : AsfarPalette.text)),
      ),
    );

class AbdScreen extends StatefulWidget {
  final VoidCallback onBack;
  /// Optional card with the bubble switches, supplied by the bubbles piece so both menus share one setting.
  final Widget? bubbleSettings;
  const AbdScreen({super.key, required this.onBack, this.bubbleSettings});
  @override
  State<AbdScreen> createState() => _AbdScreenState();
}

class _AbdScreenState extends State<AbdScreen> {
  AbdConfig cfg = AbdConfig();
  final msgs = <AbdMsg>[];
  final input = TextEditingController();
  final scroll = ScrollController();
  bool busy = false, settings = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final c = p.getString(_kCfg);
    if (c != null) cfg = AbdConfig.from(jsonDecode(c));
    final h = p.getString(_kChats);
    if (h != null) {
      for (final m in jsonDecode(h) as List) {
        msgs.add(AbdMsg(m['r'], m['t']));
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kChats, jsonEncode([for (final m in msgs) {'r': m.role, 't': m.text}]));
  }

  Future<void> _saveCfg() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kCfg, jsonEncode(cfg.toJson()));
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });

  Future<void> _send([String? text]) async {
    final t = (text ?? input.text).trim();
    if (t.isEmpty || busy) return;
    if (!cfg.ready) {
      setState(() => settings = true);
      return;
    }
    if (text == null) input.clear();
    msgs.add(AbdMsg('user', t));
    await _ask();
  }

  Future<void> _ask() async {
    setState(() { busy = true; error = null; });
    _toBottom();
    try {
      final a = await AbdClient.chat(cfg, msgs);
      msgs.add(AbdMsg('assistant', a));
    } catch (e) {
      error = 'تعذر الحصول على رد. تحقق من الاتصال والإعدادات.';
    }
    await _persist();
    if (mounted) setState(() => busy = false);
    _toBottom();
  }

  void _retry() {
    if (busy) return;
    if (msgs.isNotEmpty && msgs.last.role == 'assistant') msgs.removeLast();
    _ask();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(children: [
        _header(),
        Expanded(child: settings ? _Settings(cfg: cfg, bubbleSettings: widget.bubbleSettings, onChanged: () { _saveCfg(); setState(() {}); }) : _chat()),
        if (!settings) _composer(),
      ]),
    );
  }

  Widget _header() => Container(
        height: 56, padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
        child: Row(children: [
          _icon(Icons.arrow_forward, settings ? () => setState(() => settings = false) : widget.onBack),
          const SizedBox(width: 8),
          Text(settings ? 'إعدادات العبد العبراني' : 'العبد العبراني',
              style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const Spacer(),
          if (!settings && msgs.isNotEmpty)
            _icon(Icons.add_comment_outlined, () async {
              setState(() { msgs.clear(); error = null; });
              await _persist();
            }),
          if (!settings) _icon(Icons.tune, () => setState(() => settings = true)),
        ]),
      );

  Widget _icon(IconData i, VoidCallback f) => GestureDetector(
      onTap: f, behavior: HitTestBehavior.opaque, child: SizedBox(width: 40, height: 40, child: Icon(i, size: 22, color: AsfarPalette.text)));

  Widget _chat() {
    if (msgs.isEmpty && !busy) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.auto_awesome, size: 40, color: AsfarPalette.accent),
            const SizedBox(height: 12),
            const Text('اسأل العبد العبراني عن النصوص والترجمات والمعاني',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: AsfarPalette.muted)),
            if (!cfg.ready) ...[
              const SizedBox(height: 16),
              _btn('ربط مزود الذكاء الاصطناعي', () => setState(() => settings = true), accent: true),
            ],
          ]),
        ),
      );
    }
    return ListView(
      controller: scroll, padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      children: [
        for (var i = 0; i < msgs.length; i++) _bubble(msgs[i], i == msgs.length - 1),
        if (busy) _thinking(),
        if (error != null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 13))),
      ],
    );
  }

  Widget _thinking() => const Padding(
      padding: EdgeInsets.symmetric(vertical: 8), child: Text('العبد يفكر', style: TextStyle(color: AsfarPalette.muted, fontSize: 14)));

  Widget _bubble(AbdMsg m, bool last) {
    final me = m.role == 'user';
    return Align(
      alignment: me ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * (me ? .82 : .94)),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: me ? AsfarPalette.accent.withValues(alpha: .16) : AsfarPalette.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: me ? AsfarPalette.accent.withValues(alpha: .4) : AsfarPalette.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Rich(m.text),
          if (!me) ...[
            const SizedBox(height: 8),
            Row(mainAxisSize: MainAxisSize.min, children: [
              _small(Icons.copy_rounded, () => Clipboard.setData(ClipboardData(text: m.text))),
              if (last) _small(Icons.refresh_rounded, _retry),
              if (cfg.sources) _small(Icons.menu_book_outlined, () => _sources(m)),
            ]),
          ],
        ]),
      ),
    );
  }

  Widget _small(IconData i, VoidCallback f) =>
      GestureDetector(onTap: f, behavior: HitTestBehavior.opaque, child: Padding(padding: const EdgeInsets.only(left: 14), child: Icon(i, size: 18, color: AsfarPalette.muted)));

  Future<void> _sources(AbdMsg m) async {
    final i = msgs.indexOf(m);
    if (i < 1 || busy) return;
    final ch = cfg.channels.trim().isEmpty ? '' : ' فضّل هذه القنوات على يوتيوب: ${cfg.channels.trim().split('\n').join('، ')}.';
    await _send('اقترح مصادر للاستزادة (كتب عربية ومقاطع يوتيوب ذات صلة) حول موضوع الرد السابق.$ch');
  }

  Widget _composer() => Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AsfarPalette.border))),
        child: SafeArea(
          top: false,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(22), border: Border.all(color: AsfarPalette.border)),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: TextField(
                  controller: input, minLines: 1, maxLines: 5,
                  style: const TextStyle(color: AsfarPalette.text, fontSize: 15),
                  decoration: const InputDecoration(border: InputBorder.none, hintText: 'اكتب سؤالك', hintStyle: TextStyle(color: AsfarPalette.muted)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _send,
              child: Container(
                width: 44, height: 44,
                decoration: const BoxDecoration(color: AsfarPalette.accent, shape: BoxShape.circle),
                child: const Icon(Icons.send_rounded, size: 20, color: Colors.white, textDirection: TextDirection.ltr),
              ),
            ),
          ]),
        ),
      );
}

/// Replies: paragraphs, **bold**, and real tables from Markdown pipes.
class _Rich extends StatelessWidget {
  final String text;
  const _Rich(this.text);

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    final out = <Widget>[];
    var i = 0;
    while (i < lines.length) {
      if (_isRow(lines[i]) && i + 1 < lines.length && RegExp(r'^\s*\|?[\s:\-|]+\|[\s:\-|]*$').hasMatch(lines[i + 1])) {
        final rows = <List<String>>[_cells(lines[i])];
        i += 2;
        while (i < lines.length && _isRow(lines[i])) {
          rows.add(_cells(lines[i]));
          i++;
        }
        out.add(_table(rows));
      } else {
        out.add(Padding(padding: const EdgeInsets.only(bottom: 4), child: _spans(lines[i])));
        i++;
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }

  bool _isRow(String l) => l.contains('|') && l.trim().isNotEmpty;
  List<String> _cells(String l) {
    var s = l.trim();
    if (s.startsWith('|')) s = s.substring(1);
    if (s.endsWith('|')) s = s.substring(0, s.length - 1);
    return s.split('|').map((e) => e.trim()).toList();
  }

  Widget _spans(String l) {
    final parts = <InlineSpan>[];
    final re = RegExp(r'\*\*(.+?)\*\*');
    var at = 0;
    for (final m in re.allMatches(l)) {
      if (m.start > at) parts.add(TextSpan(text: l.substring(at, m.start)));
      parts.add(TextSpan(text: m.group(1), style: const TextStyle(fontWeight: FontWeight.w800)));
      at = m.end;
    }
    if (at < l.length) parts.add(TextSpan(text: l.substring(at)));
    return SelectableText.rich(TextSpan(children: parts, style: const TextStyle(fontSize: 15, height: 1.7, color: AsfarPalette.text)));
  }

  Widget _table(List<List<String>> rows) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(border: Border.all(color: AsfarPalette.border), borderRadius: BorderRadius.circular(10)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(),
            border: const TableBorder(horizontalInside: BorderSide(color: AsfarPalette.border), verticalInside: BorderSide(color: AsfarPalette.border)),
            children: [
              for (var r = 0; r < rows.length; r++)
                TableRow(
                  decoration: BoxDecoration(color: r == 0 ? AsfarPalette.accent.withValues(alpha: .14) : null),
                  children: [
                    for (final c in rows[r])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Text(c.replaceAll('**', ''), style: TextStyle(fontSize: 14, fontWeight: r == 0 ? FontWeight.w800 : FontWeight.w500, color: AsfarPalette.text)),
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
}

class _Settings extends StatefulWidget {
  final AbdConfig cfg;
  final VoidCallback onChanged;
  final Widget? bubbleSettings;
  const _Settings({required this.cfg, required this.onChanged, this.bubbleSettings});
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late final url = TextEditingController(text: widget.cfg.baseUrl);
  late final model = TextEditingController(text: widget.cfg.model);
  late final key = TextEditingController(text: widget.cfg.key);
  late final chans = TextEditingController(text: widget.cfg.channels);
  bool? ok;
  String? detail;
  Timer? t;

  void _apply() {
    widget.cfg
      ..baseUrl = url.text.trim()
      ..model = model.text.trim()
      ..key = key.text.trim()
      ..channels = chans.text;
    widget.onChanged();
  }

  Future<void> _test() async {
    _apply();
    setState(() { ok = null; detail = null; });
    try {
      await AbdClient.chat(widget.cfg, [AbdMsg('user', 'ping')]);
      ok = true;
    } catch (e) {
      ok = false;
      detail = e.toString().replaceFirst('Exception: ', '');
    }
    if (!mounted) return;
    setState(() {});
    t?.cancel();
    t = Timer(const Duration(seconds: 2), () { if (mounted) setState(() => ok = null); });
  }

  @override
  void dispose() {
    t?.cancel();
    super.dispose();
  }

  Widget _field(String label, TextEditingController c, {bool secret = false, int lines = 1, String? hint}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 13, color: AsfarPalette.muted)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
            child: TextField(
              controller: c, obscureText: secret, maxLines: lines, onChanged: (_) => _apply(),
              textDirection: lines == 1 ? TextDirection.ltr : null,
              style: const TextStyle(color: AsfarPalette.text, fontSize: 14),
              decoration: InputDecoration(border: InputBorder.none, hintText: hint, hintStyle: const TextStyle(color: AsfarPalette.muted)),
            ),
          ),
        ]),
      );

  Widget _card(String title, List<Widget> kids) => Container(
        margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const SizedBox(height: 12),
          ...kids,
        ]),
      );

  Widget _row(String label, Widget trailing) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 14, color: AsfarPalette.text))),
          trailing,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(14), children: [
      _card('الاتصال بمزود الذكاء الاصطناعي', [
        _field('عنوان الواجهة (متوافق مع OpenAI)', url),
        _field('النموذج', model, hint: 'اسم النموذج'),
        _field('المفتاح', key, secret: true),
        _btn(ok == true ? 'نجح الاتصال' : ok == false ? 'فشل الاتصال' : 'اختبار الاتصال', _test,
            accent: ok == null, color: ok == true ? const Color(0xFF22A55B) : ok == false ? const Color(0xFFD64545) : null),
        if (detail != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(detail!, style: const TextStyle(fontSize: 12, color: AsfarPalette.muted))),
      ]),
      if (widget.bubbleSettings != null) widget.bubbleSettings!,
      _card('مصادر للاستزادة (تجريبي)', [
        _row('عرض زر المصادر تحت كل رد', _SourcesSwitch(cfg: widget.cfg, onChanged: () { widget.onChanged(); setState(() {}); })),
        if (widget.cfg.sources) _field('قنوات يوتيوب ذات أولوية (قناة في كل سطر)', chans, lines: 3),
      ]),
    ]);
  }
}

class _SourcesSwitch extends StatelessWidget {
  final AbdConfig cfg;
  final VoidCallback onChanged;
  const _SourcesSwitch({required this.cfg, required this.onChanged});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () { cfg.sources = !cfg.sources; onChanged(); },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150), width: 46, height: 26, padding: const EdgeInsets.all(3),
          alignment: cfg.sources ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          decoration: BoxDecoration(color: cfg.sources ? AsfarPalette.accent : AsfarPalette.inset, borderRadius: BorderRadius.circular(13), border: Border.all(color: AsfarPalette.border)),
          child: Container(width: 20, height: 20, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
        ),
      );
}
