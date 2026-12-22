import 'notifications.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/theme.dart';
import '../core/hl_match.dart';
import '../data/dl_service.dart';
import '../data/refs.dart';
import '../data/search_engine.dart';
import '../data/translation_store.dart';
import 'home_tiles.g.dart';
import '../core/resume_card.dart';
import '../core/log.dart';

Widget svgIcon(String name, Color color, double size) => SvgPicture.asset(
      'assets/icons/$name.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );

/// يحدد إن كان فتح النتيجة التالية في قسم القراءة (true) أم المقارنة.
class HitOpen {
  static bool read = false;
}

class AsfarHeader extends StatefulWidget {
  /// Called with the typed text for scopes the local engine does not cover
  /// (jewish/church). bible/quran/all are searched by SearchEngine here.
  final void Function(String text, String scope, bool topic)? onSearch;

  /// Opens a search result at its place (wired by the coordinator to the app's
  /// sections). Without it a hit opens a viewer dialog with its full text.
  final void Function(SearchHit hit)? onOpenHit;
  final VoidCallback? onLogo;
  const AsfarHeader({super.key, this.onSearch, this.onOpenHit, this.onLogo});
  @override
  State<AsfarHeader> createState() => _AsfarHeaderState();
}

class _AsfarHeaderState extends State<AsfarHeader> {
  final _ctl = TextEditingController();
  final _link = LayerLink();
  OverlayEntry? _pop;
  int _mode = 0; // 0 بحث نصي (default)، 1 بحث موضوعي، 2 بحث بالمعنى
  String get _modeTitle => _mode == 2 ? 'نتائج البحث · بحث بالمعنى' : _mode == 1 ? 'نتائج البحث · بحث موضوعي' : 'نتائج البحث · بحث نصي';
  String _scope = 'bible';
  List<({String id, String name, String group, bool dl})> _svers = [];
  final _openG = <String>{};
  bool _scopeOpen = false;
  Set<String> _ssel = {};
  /// مقبض إعادة بناء لوحة الإعدادات من خارجها بعد وصول فهرس الترجمات.
  StateSetter? _popSet;
  bool _sAll = true;
  static const _scopes = {
    'bible': 'الكتاب المقدس',
    'quran': 'القرآن الكريم',
    'jewish': 'التقليد اليهودي',
    'church': 'التقليد الكنسي',
    'all': 'بحث شامل / الكل',
  };

  @override
  void dispose() {
    _pop?.remove();
    _ctl.dispose();
    _modeOpen.dispose();
    super.dispose();
  }

  final ValueNotifier<bool> _modeOpen = ValueNotifier(false);

  void _closePop() {
    _pop?.remove();
    _pop = null;
    _modeOpen.value = false;
  }

  void _execute([String? text]) {
    final t = (text ?? _ctl.text).trim();
    if (t.length < 2) {
      showDialog(
          context: context,
          builder: (c) => Directionality(
                textDirection: TextDirection.rtl,
                child: AlertDialog(
                  backgroundColor: AsfarPalette.card,
                  title: Text(_modeTitle,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  content:  Text('اكتب كلمتين أو حرفين على الأقل في شريط البحث.',
                      style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
                ),
              ));
      return;
    }
    if (_scope == 'all' || _scope == 'bible' || _scope == 'quran') {
      showSearchResults(context, query: t, scope: _scope, topical: _mode == 1, meaning: _mode == 2, onOpenHit: widget.onOpenHit);
      return;
    }
    // نطاقا التقليد اليهودي والكنسي: لمخازنهما الخاصة (يوصّلها المنسّق عبر onSearch).
    if (widget.onSearch != null) {
      widget.onSearch!.call(t, _scope, _mode == 1);
      return;
    }
    showDialog(
        context: context,
        builder: (c) => Directionality(
              textDirection: TextDirection.rtl,
              child: AlertDialog(
                backgroundColor: AsfarPalette.card,
                title: Text('نتائج البحث',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                content: Text('البحث في هذا النطاق غير متاح في التطبيق بعد؛ جرّب «بحث شامل / الكل».',
                    style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
              ),
            ));
  }

  void _openAll() {
    showSearchResults(context, query: _ctl.text.trim(), scope: 'all', topical: _mode == 1, meaning: _mode == 2, onOpenHit: widget.onOpenHit);
  }

  Future<void> _openMode() async {
    if (_pop != null) {
      _closePop();
      return;
    }
    // القائمة المحلية أولًا: اللوحة تُفتح بلا انتظار شبكة، ثم يُحدَّث الفهرس في الخلفية.
    await _loadLocalVersions();
    if (!mounted) return;
    _pop = OverlayEntry(builder: (ctx) {
      return StatefulBuilder(builder: (ctx, set) {
        _popSet = set;
        Widget tab(String t, bool on, VoidCallback f) => Expanded(
              child: GestureDetector(
                onTap: () {
                  f();
                  set(() {});
                  setState(() {});
                },
                child: Container(
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: on ? AsfarPalette.accent.withValues(alpha: .16) : AsfarPalette.inset,
                      borderRadius: BorderRadius.circular(14)),
                  child: Text(t,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: on ? AsfarPalette.accent : AsfarPalette.text)),
                ),
              ),
            );
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Stack(children: [
            Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _closePop)),
            Positioned(
              top: MediaQuery.of(ctx).padding.top + 56 + 58 - 2,
              left: 8,
              right: 8,
              child: Material(
                color: AsfarPalette.card,
                borderRadius: BorderRadius.circular(18),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height - MediaQuery.of(ctx).padding.top - 56 - 58 - 24),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      tab('بحث نصي', _mode == 0, () => _mode = 0),
                      const SizedBox(width: 8),
                      tab('بحث موضوعي', _mode == 1, () => _mode = 1),
                      const SizedBox(width: 8),
                      tab('بحث بالمعنى', _mode == 2, () => _mode = 2),
                    ]),
                    Divider(height: 24, color: AsfarPalette.border),
                     Padding(
                        padding: EdgeInsets.only(bottom: 8, right: 4),
                        child: Text('نطاق البحث', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
                    GestureDetector(
                      onTap: () { _scopeOpen = !_scopeOpen; set(() {}); },
                      child: Container(
                        height: 40,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                        child: Row(children: [
                          Expanded(child: Text(_scopes[_scope] ?? '', style: TextStyle(fontSize: 14, color: AsfarPalette.text))),
                          Icon(_scopeOpen ? Icons.expand_less : Icons.expand_more, color: AsfarPalette.muted),
                        ]),
                      ),
                    ),
                    if (_scopeOpen)
                      for (final e in _scopes.entries)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () { _scope = e.key; _scopeOpen = false; set(() {}); setState(() {}); },
                          child: Container(
                            height: 40, alignment: AlignmentDirectional.centerStart, padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(e.value, style: TextStyle(fontSize: 14, fontWeight: e.key == _scope ? FontWeight.w800 : FontWeight.w600, color: e.key == _scope ? AsfarPalette.accentText : AsfarPalette.text)),
                          ),
                        ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Text('الترجمات التي يشملها البحث', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
                        child: Text('${arNum(_sAll ? _svers.where((e) => e.dl).length : _ssel.length)} مختارة من ${arNum(_svers.length)}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            _sAll = true;
                            _ssel = {for (final v in _svers) if (v.dl) v.id};
                            SearchEngine.setSelectedTranslationIds(null);
                            set(() {});
                            setState(() {});
                          },
                          child: Container(height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)), child: Text('المنزّلة فقط', style: TextStyle(fontSize: 12, color: AsfarPalette.text))),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            _sAll = false;
                            _ssel = {};
                            SearchEngine.setSelectedTranslationIds({});
                            set(() {});
                            setState(() {});
                          },
                          child: Container(height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)), child: Text('إلغاء الكل', style: TextStyle(fontSize: 12, color: AsfarPalette.text))),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 240),
                      child: SingleChildScrollView(
                        child: Column(children: [
                          if (_svers.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text('جارٍ تحميل قائمة الترجمات…', style: TextStyle(fontSize: 12, color: AsfarPalette.muted))),
                          if (_svers.isNotEmpty && !_sAll && _ssel.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6, bottom: 2),
                              child: Text('لا ترجمة مختارة: البحث النصي لن يرجع نتيجة حتى تختار ترجمة واحدة على الأقل.',
                                  style: TextStyle(fontSize: 11.5, height: 1.5, color: AsfarPalette.muted)),
                            ),
                          for (final g in () {
                            const fo = ['العربية', 'اللهجات العربية', 'الإنجليزية', 'الفرنسية', 'الألمانية', 'اليونانية', 'العبرية', 'اللاتينية', 'السريانية', 'المخطوطات'];
                            final found = <String>[for (final x in _svers.map((e) => e.group).toSet()) x];
                            return [for (final g in fo) if (found.contains(g)) g, for (final g in found) if (!fo.contains(g)) g];
                          }())
                            ...[
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () { _openG.contains(g) ? _openG.remove(g) : _openG.add(g); set(() {}); },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                                  child: Row(children: [
                                    Expanded(child: Text('$g (${arNum(_svers.where((e) => e.group == g).length)})', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
                                    () {
                                      final n = _svers.where((e) => e.group == g && (_sAll ? e.dl : _ssel.contains(e.id))).length;
                                      if (n == 0) return const SizedBox.shrink();
                                      return Container(
                                        margin: const EdgeInsetsDirectional.only(end: 8),
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                        decoration: BoxDecoration(color: AsfarPalette.accent.withValues(alpha: .16), borderRadius: BorderRadius.circular(999)),
                                        child: Text('${arNum(n)} مختارة', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AsfarPalette.accent)),
                                      );
                                    }(),
                                    Icon(_openG.contains(g) ? Icons.expand_less : Icons.expand_more, size: 18, color: AsfarPalette.muted),
                                  ]),
                                ),
                              ),
                              if (_openG.contains(g))
                                for (final v in _svers.where((e) => e.group == g))
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      if (_sAll) {
                                        _ssel = {for (final x in _svers) if (x.dl) x.id};
                                        _sAll = false;
                                      }
                                      _ssel.contains(v.id) ? _ssel.remove(v.id) : _ssel.add(v.id);
                                      SearchEngine.setSelectedTranslationIds(_ssel);
                                      set(() {});
                                      setState(() {});
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                                      child: Row(children: [
                                        Icon((_sAll ? v.dl : _ssel.contains(v.id)) ? Icons.check_box : Icons.check_box_outline_blank, size: 18, color: AsfarPalette.accent),
                                        const SizedBox(width: 8),
                                        Expanded(child: Text(v.name, style: TextStyle(fontSize: 13, color: AsfarPalette.text))),
                                        if (!v.dl) Text('أونلاين', style: TextStyle(fontSize: 10.5, color: AsfarPalette.muted)),
                                      ]),
                                    ),
                                  ),
                            ],
                        ]),
                      ),
                    ),
                  ]),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        );
      });
    });
    Overlay.of(context).insert(_pop!);
    _modeOpen.value = true;
    unawaited(_loadCatalogVersions());
  }

  /// المنزَّل على الجهاز فقط: قراءة محلية سريعة، بها تُفتح اللوحة فورًا.
  Future<void> _loadLocalVersions() async {
    final dlIds = (await TranslationStore.downloadedIds()).toSet();
    final sel = await SearchEngine.selectedTranslationIds();
    final vers = <({String id, String name, String group, bool dl})>[];
    for (final id in dlIds) {
      final r = await TranslationStore.record(id);
      vers.add((id: id, name: (r?['name'] ?? SearchEngine.versionLabel(id)).toString(), group: 'المنزّلة', dl: true));
    }
    vers.sort((a, b) => a.name.compareTo(b.name));
    if (!mounted) return;
    _svers = vers;
    _sAll = sel == null;
    _ssel = sel ?? dlIds;
  }

  /// فهرس الترجمات الكامل من الشبكة، يصل بعد الفتح ولا يحجبه.
  Future<void> _loadCatalogVersions() async {
    try {
      final dlIds = (await TranslationStore.downloadedIds()).toSet();
      final vers = <({String id, String name, String group, bool dl})>[];
      final seen = <String>{};
      for (final d in await DlCatalogService.all()) {
        if (!seen.add(d.id)) continue;
        vers.add((id: d.id, name: d.name, group: d.group, dl: dlIds.contains(d.id)));
      }
      for (final id in dlIds) {
        if (!seen.add(id)) continue;
        final r = await TranslationStore.record(id);
        vers.add((id: id, name: (r?['name'] ?? SearchEngine.versionLabel(id)).toString(), group: 'أخرى', dl: true));
      }
      vers.sort((a, b) => a.name.compareTo(b.name));
      if (!mounted) return;
      setState(() => _svers = vers);
      _popSet?.call(() {});
    } catch (e) {
      quietCatch(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration:  BoxDecoration(
          color: AsfarPalette.header,
          border: Border(bottom: BorderSide(color: AsfarPalette.border))),
      child: SafeArea(
        bottom: false,
        child: Column(children: [
          // Row 1 (56 px): logo + name at the start (right in RTL), menu button at the end.
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 16),
              child: Row(children: [
                GestureDetector(
                  onTap: widget.onLogo,
                  behavior: HitTestBehavior.opaque,
                  child: Row(children: [
                    svgIcon('logo', AsfarPalette.text, 26),
                    const SizedBox(width: 10),
                     Text('أسفار',
                        style: TextStyle(
                            fontFamily: 'AsfarMessiri',
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: AsfarPalette.text)),
                  ]),
                ),
                const Spacer(),
                const NotifBell(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Scaffold.of(context).openEndDrawer(),
                  child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Center(
                          child: svgIcon('menu_list', AsfarPalette.text, 22))),
                ),
              ]),
            ),
          ),
          // Row 2 (58 px): search field + accent button.
          SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                  start: 12, end: 12, bottom: 8),
              child: Row(children: [
                Expanded(
                  child: Container(
                    height: 46,
                    padding: const EdgeInsets.only(right: 15, left: 7),
                    decoration: BoxDecoration(
                        color: AsfarPalette.inset,
                        borderRadius: BorderRadius.circular(999)),
                    child: Row(children: [
                      svgIcon('search', AsfarPalette.muted, 16),
                      const SizedBox(width: 8),
                      const SizedBox(width: 0),
                      Expanded(
                        child: TextField(
                          controller: _ctl,
                          textInputAction: TextInputAction.search,
                          onSubmitted: _execute,
                          maxLines: 1,
                          style: TextStyle(fontSize: 15, color: AsfarPalette.text),
                          decoration:  InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                            hintText: 'ابحث أو اكتب موضعًا: يو 3:16 · البقرة 255',
                            hintMaxLines: 1,
                            hintStyle: TextStyle(fontSize: 15, color: AsfarPalette.muted),
                          ),
                        ),
                      ),
                      CompositedTransformTarget(
                        link: _link,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _openMode,
                          child: SizedBox(
                              width: 34,
                              height: 34,
                              child: Center(
                                  child: ValueListenableBuilder<bool>(
                                      valueListenable: _modeOpen,
                                      builder: (_, open, __) => svgIcon('search_mode', open ? AsfarPalette.accent : AsfarPalette.muted, 16)))),
                        ),
                      ),
                      const SizedBox(width: 4),
                      GestureDetector(
                        onTap: _openAll,
                        child: Container(
                          width: 100,
                          height: 34,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              color: AsfarPalette.inset,
                              borderRadius: BorderRadius.circular(10)),
                          child:  Text('بحث شامل',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AsfarPalette.text)),
                        ),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(width: 3),
                GestureDetector(
                  onTap: _execute,
                  child: Container(
                    height: 38,
                    width: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: AsfarPalette.accent,
                        borderRadius: BorderRadius.circular(999)),
                    child: Text('بحث',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AsfarPalette.onAccent)),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class HomeScreen extends StatelessWidget {
  final void Function(String id) onOpen;
  const HomeScreen({super.key, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 20 + MediaQuery.of(context).padding.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 17),
         Text('مرحباً بك في أسفار',
            style: TextStyle(
                fontFamily: 'AsfarMessiri',
                fontSize: 26,
                fontWeight: FontWeight.w800,
                height: 36.4 / 26,
                color: AsfarPalette.text)),
        const SizedBox(height: 18),
         Text(
            'مساحة بحثية لقراءة النصوص الكتابية ومقارنة الترجمات وتنظيم الشواهد والملاحظات.',
            style: TextStyle(
                fontSize: 14.5,
                height: 22.4 / 14.5,
                color: AsfarPalette.muted)),
        const SizedBox(height: 34),
        FutureBuilder<(String, String)?>(
          future: ResumeCard.lastSectionInfo(),
          builder: (c, snap) => snap.data == null
              ? const SizedBox()
              : ResumeCard(loader: () async => snap.data, onTap: () => onOpen(ResumeCard.pageOf(snap.data!.$1))),
        ),
        LayoutBuilder(builder: (context, c) {
          final w = (c.maxWidth - 12) / 2;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final t in homeTiles)
              SizedBox(
                  width: w, height: 154, child: _Tile(t, () => onOpen(t.id))),
          ]);
        }),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  final HomeTile t;
  final VoidCallback onTap;
  const _Tile(this.t, this.onTap);
  @override
  Widget build(BuildContext context) {
    final deco = BoxDecoration(
      color: t.featured ? null : AsfarPalette.card,
      gradient: t.featured
          ? LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              stops: const [
                  0,
                  .55,
                  1
                ],
              colors: [
                  AsfarPalette.accent.withValues(alpha: .22),
                  AsfarPalette.accent.withValues(alpha: .12),
                  AsfarPalette.card,
                ])
          : null,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
          color: t.featured ? Colors.transparent : AsfarPalette.border),
    );
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: deco,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
                color: t.color.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(12)),
            child: Center(child: svgIcon('home_${t.id}', t.color, 22)),
          ),
          const SizedBox(height: 12),
          Text(t.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:  TextStyle(
                  fontFamily: 'AsfarMessiri',
                  fontSize: 15,
                  height: 23 / 15,
                  fontWeight: FontWeight.w700,
                  color: AsfarPalette.text)),
          const SizedBox(height: 4),
          Expanded(
            child: Text(t.sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:  TextStyle(
                    fontSize: 12.5,
                    height: 19.375 / 12.5,
                    color: AsfarPalette.muted)),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// قسم البحث: نافذة نتائج البحث (نفس بنية نافذة الموقع: ملاحظة النطاق، فلتر
// الأقسام، كل قسم بعنوان «القسم · العدد» وأول 100 نتيجة، وبطاقة النتيجة
// «الموضع» فوق النص المقتطع إلى 900 حرف).

void showSearchResults(BuildContext context,
    {required String query,
    required String scope,
    required bool topical,
    bool meaning = false,
    void Function(SearchHit hit)? onOpenHit}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AsfarPalette.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: FractionallySizedBox(
        heightFactor: 0.92,
        child: _SearchSheet(query: query, scope: scope, topical: topical, meaning: meaning, onOpenHit: onOpenHit),
      ),
    ),
  );
}

class _SearchSheet extends StatefulWidget {
  final String query, scope; // all | bible | quran
  final bool topical;
  final bool meaning;
  final void Function(SearchHit hit)? onOpenHit;
  const _SearchSheet({required this.query, required this.scope, required this.topical, this.meaning = false, this.onOpenHit});
  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  late final TextEditingController _input;
  SearchOutcome? _res;
  bool _loading = false;
  bool _tooShort = false;
  String _filter = 'all';
  int _transCount = -1;

  bool get _all => widget.scope == 'all';

  @override
  void initState() {
    super.initState();
    _input = TextEditingController(text: widget.query);
    if (widget.query.trim().length >= 2) _run(widget.query);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _run(String q) async {
    final t = q.trim();
    if (t.length < 2) {
      setState(() {
        _res = null;
        _loading = false;
        _tooShort = true;
      });
      return;
    }
    setState(() {
      _loading = true;
      _tooShort = false;
      _res = null;
      _filter = 'all';
    });
    final r = widget.meaning
        ? await SearchEngine.searchMeaning(t)
        : widget.scope == 'bible'
            ? await SearchEngine.searchBible(t, topical: widget.topical)
            : widget.scope == 'quran'
                ? await SearchEngine.searchQuran(t, topical: widget.topical)
                : await SearchEngine.searchAll(t, topical: widget.topical);
    final n = await SearchEngine.searchedTranslationCount();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _res = r;
      _transCount = n;
    });
  }

  void _openHit(SearchHit h, {bool read = false}) {
    HitOpen.read = read;
    final navContext = Navigator.of(context).context;
    Navigator.pop(context);
    final f = widget.onOpenHit;
    if (f != null) {
      f(h);
      return;
    }
    showDialog(
      context: navContext,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AsfarPalette.card,
          title: Text(h.where, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
          content: SingleChildScrollView(child: _rich(h.text, size: 15, height: 1.8)),
        ),
      ),
    );
  }

  String get _title {
    if (_all) return 'البحث الشامل';
    final r = _res;
    if (widget.scope == 'bible' && r != null) return 'نتائج البحث (${arNum(r.total)})';
    return widget.meaning ? 'نتائج البحث · بحث بالمعنى' : (widget.topical ? 'نتائج البحث · بحث موضوعي' : 'نتائج البحث · بحث نصي');
  }

  String get _loadingText => widget.scope == 'bible'
      ? 'جاري البحث في الترجمات المحددة...'
      : widget.scope == 'quran'
          ? 'جاري البحث في القرآن الكريم...'
          : widget.meaning
              ? 'جارٍ البحث بالمعنى في فاندايك الموسومة والنصوص الأصلية (أول مرة تستغرق وقتًا أطول)…'
              : 'جارٍ البحث في النصوص المحفوظة والمحمّلة…';

  /// يبرز لفظ البحث بلون الثيم المميز داخل النص.
  Widget _rich(String text, {double size = 14, double height = 1.7}) {
    final base = TextStyle(fontSize: size, height: height, color: AsfarPalette.text);
    final q = _input.text.trim();
    if (q.length < 2) return Text(text, style: base);
    final re = buildHighlightRegex(q) ?? RegExp(RegExp.escape(q), caseSensitive: false);
    final spans = <TextSpan>[];
    var i = 0;
    for (final m in re.allMatches(text)) {
      if (m.start > i) spans.add(TextSpan(text: text.substring(i, m.start)));
      spans.add(TextSpan(text: text.substring(m.start, m.end), style: TextStyle(color: AsfarPalette.accentText, fontWeight: FontWeight.w800)));
      i = m.end;
    }
    if (i == 0) return Text(text, style: base);
    if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
    return Text.rich(TextSpan(children: spans), style: base);
  }

  /// نص قصير يظهر كما هو؛ والطويل يُقتطع حول موضع كلمة البحث (نطاق قبلها وبعدها)
  /// بدل أن يبدأ من أول النص فتغيب الكلمة عن البطاقة.
  String _snippet(String text) {
    const full = 400, before = 140, after = 200;
    if (text.length <= full) return text;
    final q = _input.text.trim();
    RegExpMatch? m;
    if (q.length >= 2) {
      final re = buildHighlightRegex(q) ?? RegExp(RegExp.escape(q), caseSensitive: false);
      m = re.firstMatch(text);
    }
    if (m == null) return '${text.substring(0, full)}…';
    var a = (m.start - before).clamp(0, text.length);
    var b = (m.end + after).clamp(0, text.length);
    if (a > 0) {
      final sp = text.indexOf(RegExp(r'\s'), a);
      if (sp != -1 && sp < m.start) a = sp + 1;
    }
    if (b < text.length) {
      final sp = text.lastIndexOf(RegExp(r'\s'), b);
      if (sp > m.end) b = sp;
    }
    return '${a > 0 ? '…' : ''}${text.substring(a, b)}${b < text.length ? '…' : ''}';
  }

  Widget _hitTile(SearchHit h) {
    final withIcons = h.target != null && const {'bible', 'quran', 'hadith'}.contains(h.target!.kind);
    return SearchHitTile(
      where: h.where,
      snippet: _rich(_snippet(h.text)),
      withIcons: withIcons,
      onTap: () => _openHit(h),
      onRead: () => _openHit(h, read: true),
    );
  }

  Widget _muted(String s, {double pad = 8}) => Padding(
        padding: EdgeInsets.symmetric(vertical: pad),
        child: Text(s, style: TextStyle(fontSize: 12.5, height: 1.8, color: AsfarPalette.muted)),
      );

  List<Widget> _body() {
    final r = _res;
    if (_loading) {
      return [Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(_loadingText, style: TextStyle(fontSize: 14, color: AsfarPalette.muted))))];
    }
    if (_tooShort) {
      return [
        Center(
            child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(_all ? 'اكتب حرفين على الأقل.' : 'اكتب كلمتين أو حرفين على الأقل في شريط البحث.',
                    style: TextStyle(fontSize: 14, color: AsfarPalette.muted))))
      ];
    }
    if (r == null) return [const SizedBox.shrink()];

    if (_all) {
      const reading = ['القرآن الكريم', 'السنة النبوية', 'تفاسير القرآن الكريم', 'الكتاب المقدس', 'التقليد الكنسي', 'تفاسير الكتاب المقدس', 'التقليد اليهودي'];
      final groups = [...reading, for (final g in r.order) if (!reading.contains(g)) g];
      final children = <Widget>[
        _muted((r.quranWarning.isNotEmpty ? '${r.quranWarning}. ' : '') + SearchEngine.scopeNote, pad: 4),
        if (_transCount >= 0) _muted('المصادر التي شملها البحث: ${arNum(_transCount)} ترجمة محمّلة على الجهاز + القرآن الكريم والبيانات المحفوظة.', pad: 0),
        Container(
          height: 40,
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
          child: Builder(
            builder: (bc) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                final v = await showLightMenu<String>(
                  bc,
                  [('كل الأقسام', 'all'), for (final g in groups) ('$g (${arNum(r.counts[g] ?? 0)})', g)],
                  selected: _filter,
                  width: (bc.findRenderObject() as RenderBox).size.width,
                );
                if (v != null) setState(() => _filter = v);
              },
              child: Row(children: [
                Expanded(child: Text(_filter == 'all' ? 'كل الأقسام' : '$_filter (${arNum(r.counts[_filter] ?? 0)})', style: TextStyle(fontSize: 14, color: AsfarPalette.text))),
                Icon(Icons.expand_more, size: 20, color: AsfarPalette.muted),
              ]),
            ),
          ),
        ),
      ];
      if (r.empty) {
        children.add(_muted('لا توجد نتائج في البيانات المتاحة محليًا.', pad: 24));
        return children;
      }
      for (final g in groups) {
        if ((r.groups[g] ?? const <SearchHit>[]).isEmpty) continue;
        if (_filter != 'all' && _filter != g) continue;
        children.add(Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 6),
          child: Text('$g · ${arNum(r.counts[g] ?? 0)}',
              style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 15, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ));
        for (final h in r.groups[g] ?? const <SearchHit>[]) {
          children.add(_hitTile(h));
        }
      }
      return children;
    }

    // نطاق محدد (الكتاب المقدس / القرآن الكريم).
    if (widget.scope == 'quran' && r.error.isNotEmpty) return [_muted(r.error, pad: 24)];
    if (widget.scope == 'bible' && r.sourcesEmpty) {
      return [_muted('لا توجد ترجمات متاحة للبحث على الجهاز؛ نزّل ترجمة من التنزيلات أو اقرأ فصولًا أولًا.', pad: 24)];
    }
    final hits = r.groups.values.expand((x) => x).toList();
    final children = <Widget>[];
    if (widget.scope == 'quran' && r.quranWarning.isNotEmpty) children.add(_muted(r.quranWarning, pad: 4));
    if (widget.scope == 'bible' && _transCount >= 0) children.add(_muted('المصادر التي شملها البحث: ${arNum(_transCount)} ترجمة محمّلة على الجهاز.', pad: 4));
    if (widget.scope == 'bible' && widget.topical && hits.isNotEmpty) {
      final words = r.topicRawTerms.take(8).join('، ');
      children.add(_muted(
          'بحث موضوعي: ${r.topicNames.isNotEmpty ? 'الموضوع «${r.topicNames.join('، ')}» · ' : ''}النتائج مرتبة بعدد الكلمات المرتبطة بالموضوع (${words.isNotEmpty ? words : r.topicTokens.join('، ')})',
          pad: 4));
    }
    if (hits.isEmpty) {
      children.add(_muted(
          widget.scope == 'quran'
              ? 'لا توجد نتائج مطابقة.'
              : 'لا توجد نتائج في الترجمات المحددة. ملاحظة: بعض المصادر غير الداعمة للبحث المباشر تُفحص فيها الفصول التي سبق تحميلها فقط.',
          pad: 24));
      return children;
    }
    for (final h in hits) {
      children.add(_hitTile(h));
    }
    return children;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(_title, style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
          const Spacer(),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
        ]),
        if (_all)
          Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                textInputAction: TextInputAction.search,
                onSubmitted: _run,
                decoration: const InputDecoration(hintText: 'ابحث في جميع الأقسام'),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: () => _run(_input.text), child: const Text('بحث')),
          ]),
        const SizedBox(height: 8),
        Expanded(child: ListView(children: _body())),
      ]),
    );
  }
}


/// بطاقة نتيجة البحث: العنوان في سطر، ونص النتيجة يمتد بعرض البطاقة كاملًا.
/// أيقونتا المقارنة والقراءة في سطر العنوان فقط (لا تحجزان عمودًا للنص)، فكل
/// أسطر النص — حتى الجزء الذي تحت الأيقونات — تستخدم عرض المربع كله.
class SearchHitTile extends StatelessWidget {
  final String where;
  final Widget snippet;
  final bool withIcons;
  final VoidCallback? onTap;
  final VoidCallback? onRead;
  const SearchHitTile({super.key, required this.where, required this.snippet, this.withIcons = false, this.onTap, this.onRead});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AsfarPalette.inset,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(top: 8),
                    child: Text(where, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.accentText)),
                  ),
                ),
                if (withIcons)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    // أيقونتا الفتح في المقارنة والقراءة: الرسمة بنصف الحجم (١١ بدل ٢٢)
                    // مع إبقاء مساحة لمس ٣٦×٣٦ حتى تبقى الضغطة سهلة.
                    GestureDetector(
                      onTap: onTap,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(width: 36, height: 36, child: Center(child: svgIcon('home_compare', AsfarPalette.accent, 11))),
                    ),
                    GestureDetector(
                      onTap: onRead,
                      behavior: HitTestBehavior.opaque,
                      child: SizedBox(width: 36, height: 36, child: Center(child: svgIcon('home_read', AsfarPalette.accent, 11))),
                    ),
                  ]),
              ]),
              const SizedBox(height: 2),
              snippet,
            ]),
          ),
        ),
      ),
    );
  }
}
