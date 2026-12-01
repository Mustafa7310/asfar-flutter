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

class AsfarHeader extends StatelessWidget {
  const AsfarHeader({super.key});
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
          color: AsfarPalette.header,
          border: Border(bottom: BorderSide(color: AsfarPalette.border))),
      child: SafeArea(
        bottom: false,
        child: Column(children: [
          // Row 1 (56 px): logo + name at the start (right in RTL), menu button at the end.
          SizedBox(
            height: 56,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 24, end: 16),
              child: Row(children: [
                svgIcon('logo', AsfarPalette.accent, 26),
                const SizedBox(width: 10),
                const Text('أسفار',
                    style: TextStyle(
                        fontFamily: 'AsfarMessiri',
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: AsfarPalette.text)),
                const Spacer(),
                SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(
                        child:
                            svgIcon('settings_menu', AsfarPalette.text, 22))),
              ]),
            ),
          ),
          // Row 2 (58 px): search field + accent button.
          SizedBox(
            height: 58,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                  start: 19.5, end: 12, bottom: 8),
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
                      const Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 15),
                          child: ClipRect(
                            child: OverflowBox(
                              alignment: Alignment.centerRight,
                              minWidth: 0,
                              maxWidth: double.infinity,
                              child: Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text(
                                    'ابحث أو اكتب موضعًا: يو 3:16 · البقرة 255',
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                        fontSize: 15,
                                        color: AsfarPalette.muted)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                          width: 34,
                          height: 34,
                          child: Center(
                              child: svgIcon(
                                  'search_mode', AsfarPalette.muted, 16))),
                      const SizedBox(width: 6),
                      Container(
                        width: 100,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: AsfarPalette.inset,
                            borderRadius: BorderRadius.circular(10)),
                        child: const Text('بحث شامل',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AsfarPalette.text)),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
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
        const Text('مرحباً بك في أسفار',
            style: TextStyle(
                fontFamily: 'AsfarMessiri',
                fontSize: 26,
                fontWeight: FontWeight.w800,
                height: 36.4 / 26,
                color: AsfarPalette.text)),
        const SizedBox(height: 18),
        const Text(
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
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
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
              style: const TextStyle(
                  fontFamily: 'AsfarMessiri',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AsfarPalette.text)),
          const SizedBox(height: 4),
          Expanded(
            child: Text(t.sub,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 12.5,
                    height: 19.375 / 12.5,
                    color: AsfarPalette.muted)),
          ),
        ]),
      ),
    );
  }
}
