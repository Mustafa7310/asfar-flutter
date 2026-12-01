import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/theme.dart';
import 'home_tiles.g.dart';

Widget svgIcon(String name, Color color, double size) => SvgPicture.asset(
      'assets/icons/$name.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );

class AsfarHeader extends StatefulWidget {
  /// Called with the typed text when the search button / keyboard action fires
  /// and the text is at least two characters. Wire this to the app's search.
  final void Function(String text, String scope, bool topic)? onSearch;
  final VoidCallback? onLogo;
  const AsfarHeader({super.key, this.onSearch, this.onLogo});
  @override
  State<AsfarHeader> createState() => _AsfarHeaderState();
}

class _AsfarHeaderState extends State<AsfarHeader> {
  final _ctl = TextEditingController();
  final _link = LayerLink();
  OverlayEntry? _pop;
  bool _topic = false; // بحث نصي (default) / بحث موضوعي
  String _scope = 'bible';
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
    super.dispose();
  }

  void _closePop() {
    _pop?.remove();
    _pop = null;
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
                  title: Text(_topic ? 'نتائج البحث · بحث موضوعي' : 'نتائج البحث · بحث نصي',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
                  content:  Text('اكتب كلمتين أو حرفين على الأقل في شريط البحث.',
                      style: TextStyle(fontSize: 14, color: AsfarPalette.muted)),
                ),
              ));
      return;
    }
    widget.onSearch?.call(t, _scope, _topic);
  }

  void _openAll() {
    final c = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AsfarPalette.card,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
               Text('البحث الشامل',
                  style: TextStyle(fontFamily: 'AsfarMessiri', fontSize: 16, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
            ]),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: c,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (v) {
                    Navigator.pop(ctx);
                    _scope = 'all';
                    _execute(v);
                  },
                  decoration: const InputDecoration(hintText: 'ابحث في جميع الأقسام'),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _scope = 'all';
                    _execute(c.text);
                  },
                  child: const Text('بحث')),
            ]),
          ]),
        ),
      ),
    );
  }

  void _openMode() {
    if (_pop != null) {
      _closePop();
      return;
    }
    _pop = OverlayEntry(builder: (ctx) {
      return StatefulBuilder(builder: (ctx, set) {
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
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      tab('بحث نصي', !_topic, () => _topic = false),
                      const SizedBox(width: 8),
                      tab('بحث موضوعي', _topic, () => _topic = true),
                    ]),
                    Divider(height: 24, color: AsfarPalette.border),
                     Padding(
                        padding: EdgeInsets.only(bottom: 8, right: 4),
                        child: Text('نطاق البحث', style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted))),
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: _scope,
                          dropdownColor: AsfarPalette.card,
                          items: [
                            for (final e in _scopes.entries)
                              DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 14)))
                          ],
                          onChanged: (v) {
                            _scope = v ?? _scope;
                            set(() {});
                            setState(() {});
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                     Text('الترجمات التي يشملها البحث',
                        style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
                  ]),
                ),
              ),
            ),
          ]),
        );
      });
    });
    Overlay.of(context).insert(_pop!);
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
                    svgIcon('logo', AsfarPalette.accent, 26),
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
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Scaffold.of(context).openEndDrawer(),
                  child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Center(
                          child: svgIcon('settings_menu', AsfarPalette.text, 22))),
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
                                  child: svgIcon(
                                      'search_mode', AsfarPalette.muted, 16))),
                        ),
                      ),
                      const SizedBox(width: 8),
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
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: _execute,
                  child: Container(
                    height: 46,
                    width: 66,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: AsfarPalette.accent,
                        borderRadius: BorderRadius.circular(999)),
                    child: const Text('بحث',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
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
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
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
