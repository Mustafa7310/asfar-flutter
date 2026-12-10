import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'reading_positions.dart';
import 'theme.dart';
import '../screens/home.dart' show svgIcon;
import '../core/log.dart';

/// آخر كتاب فُتح في المكتبة وصفحته (يُستعاد من بطاقة «كمّل من حيث وقفت»).
class LibraryLast {
  static const _k = 'asfar_library_last_v1';
  static Future<void> save(String id, String name, int page) async {
    try {
      (await SharedPreferences.getInstance()).setString(_k, '$id\u0001$name\u0001$page');
    } catch (e) { quietCatch(e); }
  }

  /// (id, name, page) أو null.
  static Future<(String, String, int)?> load() async {
    try {
      final v = (await SharedPreferences.getInstance()).getString(_k);
      if (v == null) return null;
      final p = v.split('\u0001');
      if (p.length < 3) return null;
      return (p[0], p[1], int.tryParse(p[2]) ?? 1);
    } catch (_) {
      return null;
    }
  }
}

/// بطاقة «كمّل من حيث وقفت»: العنوان + «القسم · التسمية»، وسهم يسار. [loader] يعيد (القسم، التسمية) أو null فتختفي البطاقة.
class ResumeCard extends StatelessWidget {
  final Future<(String, String)?> Function() loader;
  final VoidCallback onTap;
  const ResumeCard({super.key, required this.loader, required this.onTap});

  static const sectionNames = {
    'quran': 'القرآن الكريم', 'bible': 'الكتاب المقدس', 'sunna': 'السنة النبوية', 'qtafsir': 'تفاسير القرآن الكريم',
    'church': 'التقليد الكنسي', 'jewish': 'التقليد اليهودي', 'btafsir': 'تفاسير الكتاب المقدس', 'compare': 'مقارنة الترجمات',
  };

  /// تحويل مفتاح موضع القراءة إلى معرّف صفحة التنقل.
  static String pageOf(String section) => section == 'qtafsir' ? 'tafsir_quran' : section == 'btafsir' ? 'tafsir_bible' : section;

  static Future<(String, String)?> lastSectionInfo() async {
    final s = await ReadingPositions.lastSection();
    if (s == null || !sectionNames.containsKey(s)) return null;
    final r = await ReadingPositions.load(s);
    final label = (r?['label'] ?? '').toString();
    return (s, '${sectionNames[s]}${label.isEmpty ? '' : ' · $label'}');
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<(String, String)?>(
        future: loader(),
        builder: (c, snap) {
          final d = snap.data;
          if (d == null) return const SizedBox();
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GestureDetector(
              onTap: onTap,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: AsfarPalette.border)),
                child: Row(children: [
                  Container(
                    width: 52, height: 52, alignment: Alignment.center,
                    decoration: BoxDecoration(color: AsfarPalette.bg, borderRadius: BorderRadius.circular(14)),
                    child: svgIcon('home_read', AsfarPalette.accent, 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('كمّل من حيث وقفت', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
                      const SizedBox(height: 4),
                      Text(d.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
                    ]),
                  ),
                  Icon(Icons.arrow_back, size: 18, color: AsfarPalette.muted),
                ]),
              ),
            ),
          );
        },
      );
}
