import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/account_sync.dart';
import '../core/bubbles.dart';
import '../core/personal.dart';
import '../core/theme.dart';
import '../core/update_check.dart';
import 'home.dart' show svgIcon;
import 'pc_widgets.dart' show PcField, pcSheet;
import '../data/analysis_store.dart';
import '../data/btafsir.g.dart';
import '../data/btafsir_repo.dart';
import '../data/church_store.dart';
import '../data/downloader.dart';
import '../data/hadith_store.dart';
import '../data/jewish_repo.dart';
import '../data/qtafsir.g.dart';
import '../data/qtafsir_repo.dart';
import '../data/quran_repo.dart' show arabicDigits;
import '../data/riwayat.g.dart';
import '../data/translation_store.dart';

class _Item {
  final String id, icon, label;
  final String? badge;
  const _Item(this.id, this.icon, this.label, [this.badge]);
}

/// Live count for the downloads badge. [DrawerCounts.refresh] computes the grand total
/// across ALL download categories (user edit, Part 3 item 6: the badge counted only
/// translations). The drawer recomputes every time it opens.
class DrawerCounts {
  DrawerCounts._();
  static final downloads = ValueNotifier<int?>(null);
  static void setDownloads(int n) => downloads.value = n;
  static bool _busy = false;

  /// Recompute the total in the background and push it to the badge.
  static Future<void> refresh() async {
    if (_busy) return;
    _busy = true;
    try {
      downloads.value = await totalCount();
    } catch (_) {}
    _busy = false;
  }

  /// عدد كل التنزيلات عبر الأقسام الثمانية: القراءات، السنة، تفاسير القرآن، الترجمات،
  /// التقليد الكنسي، تفاسير الكتاب، التقليد اليهودي، التحليل اللغوي.
  static Future<int> totalCount() async {
    var n = 0;
    try { n += (await TranslationStore.downloadedIds()).length; } catch (_) {}
    try {
      final dl = Downloader();
      for (final r in riwayat) { if (await dl.exists('riwaya_${r.key}.nested.json.gz')) n++; }
    } catch (_) {}
    try { for (final b in hadithBooks) { if (await HadithStore.has(b)) n++; } } catch (_) {}
    try {
      final q = QTafsirRepo();
      for (final t in qTafsirBooks) { if (await q.cachedSurahCount(t.$1) >= 114) n++; }
    } catch (_) {}
    try { n += (await ChurchStore.saved()).length; } catch (_) {}
    try { for (final b in btafsirBooks) { if (await BTafsirRepo.has(b.id)) n++; } } catch (_) {}
    try { n += (await JewishRepo.saved()).length; } catch (_) {}
    try { if (await AnalysisStore.hasFiles(originalPackFiles())) n++; } catch (_) {}
    return n;
  }

  static Future<int> manifestCount() => totalCount();
}

class AsfarDrawer extends StatefulWidget {
  final void Function(String id) onSelect;
  const AsfarDrawer({super.key, required this.onSelect});

  @override
  State<AsfarDrawer> createState() => _AsfarDrawerState();
}

class _AsfarDrawerState extends State<AsfarDrawer> {
  String _name = 'ضيف';
  int _notes = 0, _saved = 0, _dl = 0;
  Uint8List? _photo;
  String _updMsg = '';
  bool _checking = false;
  late final VoidCallback _reload;

  @override
  void initState() {
    super.initState();
    _reload = () => _load();
    Personal.changed.addListener(_reload);
    DrawerCounts.downloads.addListener(_reload);
    AccountSync.instance?.dataChanged.listen((_) => _load());
    _load();
  }

  @override
  void dispose() {
    Personal.changed.removeListener(_reload);
    DrawerCounts.downloads.removeListener(_reload);
    super.dispose();
  }

  Future<void> _load() async {
    final name = await Personal.accountName();
    final notes = await Personal.notesCount();
    final saved = await Personal.savedCount();
    DrawerCounts.refresh(); // recompute the all-categories total on every drawer open
    final dl = DrawerCounts.downloads.value ?? await DrawerCounts.manifestCount();
    Uint8List? photo;
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString('asfar_profile_photo_v1');
      if (v != null && v.startsWith('data:image/') && v.contains(',')) photo = base64Decode(v.substring(v.indexOf(',') + 1));
    } catch (_) {}
    if (mounted) setState(() { _name = name; _notes = notes; _saved = saved; _dl = dl; _photo = photo; });
  }

  Future<void> _check() async {
    if (_checking) return;
    setState(() { _checking = true; _updMsg = 'جارٍ التحقق...'; });
    final t = await checkForUpdate(context, manual: true);
    if (mounted) setState(() { _checking = false; _updMsg = t; });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 320,
      decoration:  BoxDecoration(
        color: AsfarPalette.card,
        borderRadius: BorderRadius.horizontal(right: Radius.circular(24)),
      ),
      child: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 18, 14, 16), children: [
          SizedBox(
            height: 50,
            child: Row(children: [
              // الشعار أبيض على الداكن وأسود على الفاتح (لون النص)، لا برتقالي.
              svgIcon('logo', AsfarPalette.text, 20),
              const SizedBox(width: 8),
              Text('قائمة أسفار', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              const Spacer(),
              GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: SizedBox(width: 40, height: 40, child: Center(child: svgIcon('dr_btn_close_menu', AsfarPalette.text, 22))),
              ),
            ]),
          ),
          const SizedBox(height: 6),
          // 1) كتلة الملف الشخصي: صورة رمزية + اسم + زر تعديل
          GestureDetector(
            onTap: () => widget.onSelect('account'),
            child: Container(
              height: 124,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
              child: Stack(children: [
                Positioned(
                  left: 11, bottom: 11,
                  child: GestureDetector(
                    onTap: () => widget.onSelect('account'),
                    child: SizedBox(width: 40, height: 40, child: Center(child: svgIcon('dr_profile_menu_edit', AsfarPalette.text, 22))),
                  ),
                ),
                Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        width: 64, height: 64,
                        decoration: BoxDecoration(color: AsfarPalette.accent, shape: BoxShape.circle),
                        child: ClipOval(
                          child: _photo != null
                              ? Image.memory(_photo!, width: 64, height: 64, fit: BoxFit.cover, gaplessPlayback: true)
                              : Center(child: svgIcon('dr_profile_menu_avatar', AsfarPalette.onAccent, 32)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(_name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          // 2) الأقسام
          _GroupLabel('الأقسام'),
          _Group([
            _Row(_Item('notes', 'dr_notes', 'الملاحظات', Personal.arNum(_notes)), () => widget.onSelect('notes')),
            _Row(const _Item('notebook', 'dr_notebook42', 'النوتة'), () => widget.onSelect('notebook')),
            _Row(_Item('saved', 'dr_saved', 'المحفوظات', Personal.arNum(_saved)), () => widget.onSelect('saved')),
            _Row(_Item('downloads', 'dr_downloads', 'التنزيلات', Personal.arNum(_dl)), () => widget.onSelect('downloads')),
            _Row(const _Item('database', 'dr_database', 'قاعدة البيانات'), () => widget.onSelect('database')),
            _Row(const _Item('ai', 'dr_ai', 'العبد العبراني'), () => widget.onSelect('ai')),
          ]),
          const SizedBox(height: 12),
          // 3) المظهر والتفضيلات
          _GroupLabel('المظهر والتفضيلات'),
          // 3) كتلة المظهر: الوضع + الثيمات الجاهزة + حجم خط الواجهة
          AnimatedBuilder(
            animation: ThemeController.instance,
            builder: (_, __) {
              final t = ThemeController.instance;
              Widget modeBtn(String label, ThemeMode m) => Expanded(
                    child: GestureDetector(
                      onTap: () => t.setMode(m),
                      child: Container(
                        height: 34, alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.mode == m ? AsfarPalette.accent.withValues(alpha: .12) : AsfarPalette.inset,
                          borderRadius: BorderRadius.circular(999),
                          border: t.mode == m ? Border.all(color: AsfarPalette.accent) : null,
                        ),
                        child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: t.mode == m ? AsfarPalette.accent : AsfarPalette.text)),
                      ),
                    ),
                  );
              const swatches = {
                'p2': [0xFF1C1C1C, 0xFFF5B700, 0xFFFFF8E6],
                'p3': [0xFF060607, 0xFFFF5100, 0xFFFAFAFA],
                'p4': [0xFF000000, 0xFF6D011A, 0xFFFFFFFF],
                'p5': [0xFF02110C, 0xFF1A422F, 0xFFF3EBD6],
              };
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('تغيير الوضع', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const SizedBox(height: 8),
                  Row(children: [modeBtn('فاتح', ThemeMode.light), const SizedBox(width: 8), modeBtn('داكن', ThemeMode.dark), const SizedBox(width: 8), modeBtn('النظام', ThemeMode.system)]),
                  const SizedBox(height: 12),
                  Text('ثيمات جاهزة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final id in AsfarPalettes.order)
                      GestureDetector(
                        onTap: () { t.setPalette(id); Bubbles.sync(); },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AsfarPalette.card,
                            borderRadius: BorderRadius.circular(999),
                            border: t.palette == id ? Border.all(color: AsfarPalette.accent, width: 2) : Border.all(color: AsfarPalette.border),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(
                              width: 22, height: 22,
                              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AsfarPalette.border)),
                              child: ClipOval(
                                child: Row(children: [for (final c in swatches[id]!) Expanded(child: Container(color: Color(c)))]),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(AsfarPalettes.names[id]!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                          ]),
                        ),
                      ),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Text('حجم خط الواجهة', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                    const Spacer(),
                    _uiFontBtn('−', t.uiFontSize > 13 ? () => t.stepUiFont(-1) : null),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(arabicDigits(t.uiFontSize), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accent))),
                    _uiFontBtn('＋', t.uiFontSize < 21 ? () => t.stepUiFont(1) : null),
                  ]),
                ]),
              );
            },
          ),
          const SizedBox(height: 12),
          _Group([
            _Row(const _Item('ai-prefs', 'dr_ai_prefs', 'إعدادات العبد العبراني'), () => widget.onSelect('ai-prefs')),
            // إعدادات الصوت أُزيلت من القائمة الجانبية (طلب المستخدم، الجزء 3 بند 10)؛
            // المسار البرمجي محفوظ وقد يعود لموضع آخر لاحقًا.
            ValueListenableBuilder<bool>(
              valueListenable: Bubbles.notebookOn,
              builder: (_, on, __) => _Row(_Item('bubble', 'dr_bubble', 'فقاعة النوتة العائمة', on ? 'تشغيل' : 'إيقاف'), () => widget.onSelect('bubble'), accent: on),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: Bubbles.abdOn,
              builder: (_, on, __) => _Row(_Item('aibubble', 'dr_aibubble', 'فقاعة العبد العبراني العائمة', on ? 'تشغيل' : 'إيقاف'), () => widget.onSelect('aibubble'), accent: on),
            ),
          ]),
          const SizedBox(height: 12),
          // 4) المساعدة والمعلومات
          _GroupLabel('المساعدة والمعلومات'),
          _Group([
            _Row(const _Item('guide', 'dr_guide', 'دليل الاستخدام'), () => widget.onSelect('guide')),
            _Row(const _Item('sources', 'dr_sources', 'التراخيص والمصادر'), () => widget.onSelect('sources')),
          ]),
          const SizedBox(height: 14),
          // 7) سطر النسخة + زر التحقق من التحديث ورسالته
          Center(child: Text('أسفار $appVersion', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
          const SizedBox(height: 10),
          Center(
            child: GestureDetector(
              onTap: _checking ? null : _check,
              child: Opacity(
                opacity: _checking ? .5 : 1,
                child: Container(
                  height: 34, padding: const EdgeInsets.symmetric(horizontal: 16), alignment: Alignment.center,
                  decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                  child: Text('التحقق من وجود تحديث', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                ),
              ),
            ),
          ),
          if (_updMsg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(child: Text(_updMsg, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, height: 1.6, color: AsfarPalette.muted))),
            ),
        ]),
      ),
    );
  }
}

Widget _uiFontBtn(String t, VoidCallback? f) => GestureDetector(
      onTap: f,
      child: Container(
        width: 30, height: 30, alignment: Alignment.center,
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: AsfarPalette.border)),
        child: Text(t, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: f == null ? AsfarPalette.muted : AsfarPalette.text)),
      ),
    );

class _GroupLabel extends StatelessWidget {
  final String t;
  const _GroupLabel(this.t);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
        child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AsfarPalette.muted)),
      );
}

class _Group extends StatelessWidget {
  final List<Widget> children;
  const _Group(this.children);
  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.all(4),
        child: Column(children: children),
      );
}

class _Row extends StatelessWidget {
  final _Item item;
  final VoidCallback onTap;
  final bool accent;
  const _Row(this.item, this.onTap, {this.accent = false});
  @override
  Widget build(BuildContext context) {
    final c = accent ? AsfarPalette.accent : AsfarPalette.text;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: AsfarPalette.border))),
        child: Row(children: [
          if (item.icon.isNotEmpty) ...[
            svgIcon(item.icon, AsfarPalette.muted, 20),
            const SizedBox(width: 12),
          ],
          Text(item.label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c)),
          const Spacer(),
          if (item.badge != null)
            Container(
              height: 24, constraints: const BoxConstraints(minWidth: 23),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
              child: Text(item.badge!, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AsfarPalette.muted)),
            ),
        ]),
      ),
    );
  }
}

/// إعدادات الصوت: same fields as the page (voice per language, speed, pitch, test).
/// Stored in the page's key asfar_tts_v1 as {"rate":1,"pitch":0.9,"voices":{"ar":"name",...}}.
/// Engine: the system TextToSpeech through the "asfar/tts" channel (TtsChannel.kt).
class TtsSettingsScreen extends StatefulWidget {
  const TtsSettingsScreen({super.key});
  @override
  State<TtsSettingsScreen> createState() => _TtsSettingsScreenState();
}

class _TtsSettingsScreenState extends State<TtsSettingsScreen> {
  static const _ch = MethodChannel('asfar/tts');
  static const _key = 'asfar_tts_v1';
  static const _langs = [['ar', 'العربية'], ['he', 'العبرية الحديثة'], ['el', 'اليونانية الحديثة'], ['en', 'الإنجليزية']];
  double _rate = 1, _pitch = 0.9;
  final Map<String, String> _voice = {};
  final Map<String, List<String>> _avail = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _ch.invokeMethod('stop').catchError((_) {});
    super.dispose();
  }

  Future<void> _init() async {
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString(_key) ?? '{}');
      if (j is Map) {
        final r = j['rate'], pi = j['pitch'];
        if (r is num) _rate = r.toDouble().clamp(0.5, 1.5);
        if (pi is num) _pitch = pi.toDouble().clamp(0.5, 1.5);
        final v = j['voices'];
        if (v is Map) v.forEach((k, x) { if (x is String && x.isNotEmpty) _voice['$k'] = x; });
      }
    } catch (_) {}
    if (mounted) setState(() => _loaded = true);
    for (final l in _langs) {
      try {
        final r = await _ch.invokeMethod<List<dynamic>>('voices', {'lang': l[0]});
        _avail[l[0]] = (r ?? const []).map((e) => '$e').toList();
      } catch (_) {
        _avail[l[0]] = const [];
      }
      if (mounted) setState(() {});
    }
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode({'rate': double.parse(_rate.toStringAsFixed(1)), 'pitch': double.parse(_pitch.toStringAsFixed(1)), 'voices': _voice}));
  }

  Future<void> _test() async {
    try {
      await _ch.invokeMethod('stop');
      const samples = {
        'ar': 'بسم الله الرحمن الرحيم.',
        'he': 'בראשית ברא.',
        'el': 'Ἐν ἀρχῇ.',
        'en': 'In the beginning.',
      };
      for (final l in _langs) {
        await _ch.invokeMethod('speak', {'text': samples[l[0]], 'lang': l[0], 'rate': _rate, 'pitch': _pitch, 'voice': _voice[l[0]] ?? ''});
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    TextStyle b(double sz, {bool bold = false, bool muted = false}) =>
        TextStyle(fontSize: sz, height: 1.7, fontWeight: bold ? FontWeight.w700 : FontWeight.w500, color: muted ? AsfarPalette.muted : AsfarPalette.text);
    Widget slider(String label, double v, ValueChanged<double> on) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(label, style: b(14)),
            const SizedBox(width: 8),
            Text(v.toStringAsFixed(1).replaceAllMapped(RegExp(r'\d'), (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)]), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
          ]),
          Slider(
            value: v, min: 0.5, max: 1.5, divisions: 10,
            activeColor: AsfarPalette.accent, inactiveColor: AsfarPalette.inset,
            onChanged: (x) => setState(() => on((x * 10).round() / 10)),
            onChangeEnd: (_) => _save(),
          ),
        ]);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 18, 16, 28), children: [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('المحرك: أصوات النظام (Android)', style: b(15, bold: true)),
          const SizedBox(height: 6),
          Text('مجاني وبلا تنزيل من التطبيق. الأصوات والجودة حسب الجهاز، وتعمل بلا إنترنت إذا كانت أصوات اللغة منزّلة في الهاتف. العبرية التوراتية والإغريقية القديمة تُقرأ بالنطق الحديث. لا يوجد حقل للجنس: اختر صوتك بنفسك من القوائم أدناه، والتلقائي يفضّل الصوت الذي يختاره النظام.', style: b(12.5, muted: true)),
          for (final l in _langs) ...[
            const SizedBox(height: 14),
            Text('${l[1]}: ${(_avail[l[0]] ?? const []).isEmpty ? 'لا يوجد صوت منزّل لهذه اللغة في جهازك' : '${arabicDigits((_avail[l[0]]!).length)} صوت متاح'}', style: b(13.5)),
            const SizedBox(height: 6),
            PcField(_voice[l[0]] ?? 'تلقائي', () async {
              final names = _avail[l[0]] ?? const <String>[];
              final v = await pcSheet<String>(context, [('تلقائي', ''), for (final n in names) (n, n)]);
              if (v != null) { setState(() { if (v.isEmpty) { _voice.remove(l[0]); } else { _voice[l[0]] = v; } }); _save(); }
            }),
          ],
          const SizedBox(height: 14),
          slider('السرعة', _rate, (x) => _rate = x),
          slider('النبرة', _pitch, (x) => _pitch = x),
          const SizedBox(height: 8),
          GestureDetector(
            onTap: _test,
            child: Container(
              height: 44, alignment: Alignment.center,
              decoration: BoxDecoration(color: AsfarPalette.accent, borderRadius: BorderRadius.circular(14)),
              child: Text('تجربة', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.onAccent)),
            ),
          ),
        ]),
      ),
    ]);
  }
}
