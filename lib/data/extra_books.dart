import 'dart:convert';

import 'package:http/http.dart' as http;

import 'disk_cache.dart';
import '../core/num_safe.dart';

/// الأسفار الزائدة (القانون الثاني): طوبيا ويهوديت وأستير اليونانية والحكمة
/// ويشوع بن سيراخ وباروك والمكابيون وعزرا ورابع المكابيين وصلاة منسّى والمزمور ١٥١.
///
/// مصدرها الوحيد المجاني الذي فيه هذه الأسفار: World English Bible British
/// Edition with Deuterocanon، وهي ملكية عامة بإشعار الملف نفسه، ٨١ سفرًا.
/// لا ترجمة عربية مجانية تحملها، فلا تُعرض هذه الأسفار إلا مع ترجمة تحملها.
const extraBooks = <({String id, String name, int chapters})>[
  (id: 'TOB', name: 'طوبيا', chapters: 14),
  (id: 'JDT', name: 'يهوديت', chapters: 16),
  (id: 'ESG', name: 'أستير اليونانية (مع الإضافات)', chapters: 10),
  (id: 'WIS', name: 'الحكمة', chapters: 19),
  (id: 'SIR', name: 'يشوع بن سيراخ', chapters: 51),
  (id: 'BAR', name: 'باروك', chapters: 6),
  (id: '1MA', name: 'المكابيون الأول', chapters: 16),
  (id: '2MA', name: 'المكابيون الثاني', chapters: 15),
  (id: '1ES', name: 'عزرا الأول', chapters: 9),
  (id: 'MAN', name: 'صلاة منسّى', chapters: 1),
  (id: 'PS2', name: 'المزمور ١٥١', chapters: 1),
  (id: '3MA', name: 'المكابيون الثالث', chapters: 7),
  (id: '2ES', name: 'عزرا الثاني', chapters: 16),
  (id: '4MA', name: 'المكابيون الرابع', chapters: 18),
];

/// هل هذا السفر من الأسفار الزائدة؟
bool isExtraBook(String id) => extraBooks.any((b) => b.id == id);

/// أسماء الأسفار الزائدة بالعربية بحسب رمزها.
String extraBookName(String id) => extraBooks.where((b) => b.id == id).map((b) => b.name).firstOrNull ?? id;

/// نصوص الأسفار الزائدة من مصدرها المجاني، سفرًا سفرًا وإصحاحًا إصحاحًا،
/// مع تخزين على الجهاز فلا تُطلب مرتين.
class ExtraBooksRepo {
  ExtraBooksRepo._();
  static final ExtraBooksRepo instance = ExtraBooksRepo._();

  /// مسار الملفات في المستودع نفسه الذي يُقرأ منه الكتالوج.
  static const base = 'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/bible_webbe';

  List<({String id, String name, int chapters})>? _index;

  /// فهرس الترجة كاملًا (٨١ سفرًا: ٦٦ + الزائدة) بأسمائها الإنجليزية،
  /// لأن هذه الترجمة إنجليزية. يُقرأ مرة ويُحفظ في الذاكرة.
  Future<List<({String id, String name, int chapters})>> index() async {
    final hit = _index;
    if (hit != null) return hit;
    const key = 'asfar_extra_index';
    try {
      final cached = await DiskCache.read(key);
      if (cached != null) return _index = _readIndex(cached);
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('$base/index.json')).timeout(const Duration(seconds: 30));
      if (r.statusCode == 200) {
        final raw = utf8.decode(r.bodyBytes);
        await DiskCache.write(key, raw);
        return _index = _readIndex(raw);
      }
    } catch (_) {}
    return _index = const [];
  }

  List<({String id, String name, int chapters})> _readIndex(String raw) {
    final j = jsonDecode(raw);
    if (j is! Map) return const [];
    return [
      for (final b in (j['books'] as List? ?? const []))
        if (b is Map) (id: '${b['id']}', name: '${b['name'] ?? b['id']}', chapters: asInt(b['chapters']))
    ];
  }

  Future<Map<int, String>> chapter(String book, int ch) async {
    final key = 'asfar_extra_book_$book';
    try {
      final hit = await DiskCache.read(key);
      if (hit != null) return _parse(hit, ch);
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('$base/$book.json')).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) return const {};
      final raw = utf8.decode(r.bodyBytes);
      await DiskCache.write(key, raw);
      return _parse(raw, ch);
    } catch (_) {
      return const {};
    }
  }

  /// السفر كاملًا يُخزَّن مرة واحدة، ويُقرأ منه الإصحاح المطلوب.
  Map<int, String> _parse(String raw, int ch) {
    final j = jsonDecode(raw);
    if (j is! Map) return const {};
    final chapters = j['chapters'];
    if (chapters is! Map) return const {};
    final c = chapters['$ch'];
    if (c is! Map) return const {};
    return {for (final e in c.entries) asInt(e.key): '${e.value}'.trim()};
  }
}
