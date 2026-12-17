import 'package:flutter/material.dart';

import '../core/theme.dart';

/// بطاقات المكتبة والكتاب في مكان واحد.
///
/// المستخدم طلب أن تكون مكتبة الكتالوج بنفس مكوّن مكتبة الجهاز تمامًا، لا نسخة
/// تشبهها: المكوّن هنا هو الوحيد الذي يرسم البطاقتين، والفرق الوحيد بين المصدرين
/// يصل من الخارج (غلاف محلي أو غلاف من الأصول، وفتح من الملف أو من الشبكة).

/// لون من نص hex مثل #RRGGBB.
Color hexColor(String hex) {
  var h = hex.trim().replaceFirst('#', '');
  if (h.length == 6) h = 'FF$h';
  return Color(int.tryParse(h, radix: 16) ?? 0xFF888888);
}

/// زر المكتبة المشترك (نفس الشكل في كل شاشات المكتبة).
Widget libBtn(String label, VoidCallback? onTap, {bool accent = false, Color? fg}) => GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: IntrinsicWidth(
          child: Container(
            height: accent ? 40 : 34,
            padding: EdgeInsets.symmetric(horizontal: accent ? 16 : 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: accent ? AsfarPalette.accent : AsfarPalette.inset,
                borderRadius: BorderRadius.circular(accent ? 14 : 10)),
            child: Text(label,
                style: TextStyle(
                    fontSize: 13.2,
                    fontWeight: FontWeight.w700,
                    color: accent ? AsfarPalette.onAccent : (fg ?? AsfarPalette.text))),
          ),
        ),
      ),
    );

/// إطار البطاقة المشترك: نفس نصف القطر ونفس الحدود في المكتبة والكتاب.
Widget libCard({required Widget child, String? colorHex, VoidCallback? onTap}) {
  final has = colorHex != null && colorHex.isNotEmpty;
  return GestureDetector(
    onTap: onTap,
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AsfarPalette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: has ? hexColor(colorHex) : AsfarPalette.border, width: has ? 2 : 1),
      ),
      child: child,
    ),
  );
}

/// بطاقة المكتبة: صورة/غلاف ٥٢، اسم ١٥ عريض، سطر العدد ١٢٫٥ باهت، ثم أزرار الشاشة.
/// تُستعمل لمكتبات الجهاز ومكتبات الكتالوج بلا فرق.
class LibraryCard extends StatelessWidget {
  const LibraryCard({
    super.key,
    required this.name,
    required this.meta,
    this.cover,
    this.tags = const [],
    this.colorHex,
    this.onTap,
    this.trailing = const [],
  });

  final String name;
  final String meta;
  final Widget? cover;
  final List<Widget> tags;
  final String? colorHex;
  final VoidCallback? onTap;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => libCard(
        colorHex: colorHex,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            if (cover != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 52, height: 52, child: cover)),
              ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('$name  ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                  ...tags,
                ]),
                Text(meta, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted)),
              ]),
            ),
            ...trailing,
          ]),
        ),
      );
}

/// بطاقة الكتاب: غلاف يملأ الأعلى، عنوان ١٣، سطر ١١٫٥، ثم زر «فتح» وأزرار الشاشة.
/// نفس المكوّن لمكتبة الجهاز ومكتبة الكتالوج؛ الفرق في الغلاف وفي فعل الفتح فقط.
class BookCard extends StatelessWidget {
  const BookCard({
    super.key,
    required this.title,
    required this.meta,
    required this.cover,
    this.onOpen,
    this.actions = const [],
  });

  final String title;
  final String meta;
  final Widget cover;
  final VoidCallback? onOpen;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => libCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: cover),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: AsfarPalette.text)),
              Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
            child: Row(children: [
              libBtn('فتح', onOpen),
              const Spacer(),
              ...actions,
            ]),
          ),
        ]),
      );
}
