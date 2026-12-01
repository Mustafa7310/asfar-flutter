import 'package:flutter/material.dart';
import '../core/neu.dart';
import '../core/theme.dart';

class _Tile {
  final String icon, title, sub, page;
  final bool featured;
  const _Tile(this.icon, this.title, this.sub, this.page, {this.featured = false});
}

const _tiles = [
  _Tile('⇄', 'مقارنة الترجمات', 'اعرض الفروق بين الترجمات جنباً إلى جنب.', 'compare'),
  _Tile('▤', 'القراءة', 'اقرأ السفر والإصحاح وحدد الفقرات.', 'read'),
  _Tile('✎', 'الملاحظات', 'راجع ملاحظاتك وصنّفها واربطها بالشواهد.', 'notes'),
  _Tile('★', 'المحفوظات', 'ارجع إلى المقارنات والقوائم المحفوظة.', 'saved'),
  _Tile('✧', 'العبد العبراني 2.2', 'مساعد بحثي في مقارنة الأديان والنصوص واللغات.', 'ai', featured: true),
];

class HomeScreen extends StatelessWidget {
  final void Function(String page) onOpen;
  const HomeScreen({super.key, required this.onOpen});
  @override
  Widget build(BuildContext context) {
    final p = AsfarTheme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('مرحباً بك في أسفار',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: p.textMain)),
        const SizedBox(height: 8),
        Text('مساحة بحثية لقراءة النصوص الكتابية ومقارنة الترجمات وتنظيم الشواهد والملاحظات.',
            style: TextStyle(fontSize: 14, color: p.textMuted)),
        const SizedBox(height: 20),
        for (final t in _tiles)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: NeuCard(
              onTap: () => onOpen(t.page),
              child: Row(children: [
                Text(t.icon, style: TextStyle(fontSize: 26, color: p.accent)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t.title,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800,
                            color: t.featured ? p.accent : p.textMain)),
                    const SizedBox(height: 4),
                    Text(t.sub, style: TextStyle(fontSize: 12, color: p.textMuted)),
                  ]),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}
