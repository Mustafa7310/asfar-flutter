import 'package:flutter/material.dart';
import '../core/theme.dart';
import 'home.dart' show svgIcon;

class _Card {
  final String id, title;
  final Color color;
  const _Card(this.id, this.title, this.color);
}

const _cards = [
  _Card('quran', 'القرآن الكريم', Color(0xFF10B981)),
  _Card('sunna', 'السنة النبوية', Color(0xFF22C55E)),
  _Card('tafsir_quran', 'تفاسير القرآن الكريم', Color(0xFF0EA5E9)),
  _Card('bible', 'الكتاب المقدس', Color(0xFF6366F1)),
  _Card('church', 'التقليد الكنسي', Color(0xFFA855F7)),
  _Card('tafsir_bible', 'تفاسير الكتاب المقدس', Color(0xFFF43F5E)),
  _Card('jewish', 'التقليد اليهودي', Color(0xFFEF4444)),
];

class ReadHub extends StatelessWidget {
  final void Function(String id) onOpen;
  const ReadHub({super.key, required this.onOpen});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 43, 18, 0),
      child: LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 18) / 3;
        return Wrap(spacing: 9, runSpacing: 9, children: [
          for (final k in _cards)
            GestureDetector(
              onTap: () => onOpen(k.id),
              child: Container(
                width: w, height: 138,
                padding: const EdgeInsets.symmetric(horizontal: 17),
                decoration: BoxDecoration(
                  color: AsfarPalette.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AsfarPalette.border),
                ),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Container(
                    width: 48, height: 48,
                    decoration: BoxDecoration(color: k.color.withValues(alpha: .14), borderRadius: BorderRadius.circular(14)),
                    child: Center(child: svgIcon('rd_${k.id}', k.color, 24)),
                  ),
                  const SizedBox(height: 12),
                  Text(k.title, textAlign: TextAlign.center,
                      style: const TextStyle(fontFamily: 'AsfarMessiri', fontSize: 13.6, fontWeight: FontWeight.w700, height: 1.5, color: AsfarPalette.text)),
                ]),
              ),
            ),
        ]);
      }),
    );
  }
}
