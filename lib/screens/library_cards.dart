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
Widget libBtn(String label, VoidCallback? onTap, {bool accent = false, Color? fg, bool compact = false}) => GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: IntrinsicWidth(
          child: Container(
            height: compact ? 30 : (accent ? 40 : 34),
            padding: EdgeInsets.symmetric(horizontal: compact ? 8 : (accent ? 16 : 14)),
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: accent ? AsfarPalette.accent : AsfarPalette.inset,
                borderRadius: BorderRadius.circular(accent ? 14 : 10)),
            child: Text(label,
                style: TextStyle(
                    fontSize: compact ? 12 : 13.2,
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

/// حرفان من اسم العائلة: تُحذف «ال» التعريف ثم يُؤخذ أول حرفين، بدل صورة المؤلف الغائبة.
String libLetterOf(String name) {
  final w = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (w.isEmpty) return '؟';
  var last = w.last;
  if (last.length > 3 && last.startsWith('ال')) last = last.substring(2);
  return last.length >= 2 ? last.substring(0, 2) : last;
}

/// مربّع الحرف البديل: نفس مقاس الغلاف، وخلفية متدرّجة بلون التمييز.
Widget libLetterTile(String name, {double side = 52}) => Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AsfarPalette.accent.withValues(alpha: .35)),
        gradient: RadialGradient(
          center: const Alignment(0, -.25),
          radius: .95,
          colors: [AsfarPalette.accent.withValues(alpha: .05), AsfarPalette.card],
        ),
      ),
      padding: EdgeInsets.all(side * .16),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(libLetterOf(name),
            style: TextStyle(fontSize: side * .30, fontWeight: FontWeight.w800, color: AsfarPalette.accent, height: 1)),
      ),
    );

/// بطاقة المكتبة: صورة/غلاف ٥٢، اسم ١٥ عريض، سطر العدد ١٢٫٥ باهت، ثم أزرار الشاشة.
/// تُستعمل لمكتبات الجهاز ومكتبات الكتالوج بلا فرق.
class LibraryCard extends StatelessWidget {
  const LibraryCard({
    super.key,
    required this.name,
    required this.meta,
    this.cover,
    this.letter,
    this.tags = const [],
    this.colorHex,
    this.onTap,
    this.trailing = const [],
  });

  final String name;
  final String meta;
  final Widget? cover;

  /// اسم يُرسم حرفه البديل حين لا صورة (صورة المؤلف الغائبة).
  final String? letter;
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
            if (cover != null || letter != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(width: 52, height: 52, child: cover ?? libLetterTile(letter!, side: 52)),
                ),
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
    this.onLongPress,
    this.metaAction,
    this.actions = const [],
  });

  final String title;
  final String meta;
  final Widget cover;
  final VoidCallback? onOpen;
  /// الضغط المطوّل: إدارة الملف (تعديل، نقل، حذف) بدل أزرار ظاهرة على البطاقة.
  final VoidCallback? onLongPress;
  /// أيقونة في سطر الصيغة والحجم نفسه (التنزيل أو علامة «منزَّل»).
  final Widget? metaAction;
  /// أزرار قديمة تُهمَل: البطاقة بلا أزرار، والضغطة تفتح والطويلة تدير.
  final List<Widget> actions;

  /// الغلاف يملأ البطاقة كلها (أول صفحة من الملف نفسه)، والنص فوقه في شريط
  /// سفلي بتدرّج خفيف جدًا من الشفاف إلى لون البطاقة، فيبقى النص واضحًا على أي
  /// لون غلاف. لا أزرار، وأيقونة التنزيل في سطر الصيغة والحجم كما هي.
  @override
  Widget build(BuildContext context) => libCard(
        onTap: onOpen,
        child: GestureDetector(
          onLongPress: onLongPress,
          behavior: HitTestBehavior.opaque,
          child: Stack(fit: StackFit.expand, children: [
            Positioned.fill(child: cover),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AsfarPalette.card.withValues(alpha: 0), AsfarPalette.card.withValues(alpha: .82)],
                  ),
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                    width: double.infinity,
                    child: Text(title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: AsfarPalette.text, shadows: const [Shadow(color: Color(0x66000000), blurRadius: 3)])),
                  ),
                  Row(children: [
                    Expanded(
                      child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: AsfarPalette.muted)),
                    ),
                    if (metaAction != null) ...[const SizedBox(width: 4), metaAction!],
                  ]),
                ]),
              ),
            ),
          ]),
        ),
      );
}
