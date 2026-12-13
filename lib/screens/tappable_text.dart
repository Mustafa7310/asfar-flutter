import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../data/learn_srs.dart';
import '../data/words.dart';

/// نص قابل للنقر: كل كلمة تُفتح بمعناها، وتُضاف إلى المراجعة بأربع حالات.
class TappableText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const TappableText(this.text, {super.key, this.style});

  @override
  Widget build(BuildContext context) {
    final parts = text.split(RegExp(r'(\s+)'));
    return Wrap(
      runSpacing: 2,
      children: [
        for (final p in parts)
          if (p.trim().isEmpty)
            const SizedBox(width: 4)
          else
            GestureDetector(
              onTap: () => _open(context, p),
              child: Text(p, style: style ?? TextStyle(fontSize: 13.5, height: 1.9, color: AsfarPalette.text)),
            ),
      ],
    );
  }

  Future<void> _open(BuildContext context, String word) async {
    await Words.ensure();
    final clean = word.replaceAll(RegExp(r'[^\u0621-\u064A\u05D0-\u05EA]'), '');
    final g = Words.gloss(clean) ?? Words.gloss(word);
    if (!context.mounted) return;
    await showModalBottomSheet(
      context: context,
      backgroundColor: AsfarPalette.card,
      builder: (_) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(word, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
            const SizedBox(height: 6),
            Text(g ?? 'لا معنى مسجّل لهذه الكلمة في المعجم بعد. تستطيع إضافتها إلى المراجعة لتثبيتها، والمعجم يُزاد لاحقًا.',
                style: TextStyle(fontSize: 12.5, height: 1.75, color: g == null ? AsfarPalette.muted : AsfarPalette.text)),
            const SizedBox(height: 12),
            Text('أضفها إلى المراجعة بحالتها:', style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final (label, grade) in [
                ('لا أعرفها', Grade.again),
                ('أعرفها بصعوبة', Grade.hard),
                ('أعرفها', Grade.good),
                ('أعرفها جيدًا', Grade.easy),
              ])
                ActionChip(
                  label: Text(label, style: TextStyle(fontSize: 11.5, color: AsfarPalette.text)),
                  backgroundColor: AsfarPalette.inset,
                  onPressed: () async {
                    await LearnSrs.grade('word:$clean', grade);
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}
