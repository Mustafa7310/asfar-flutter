import 'dart:convert';
import 'package:http/http.dart' as http;
import 'bolls_repo.dart';
import 'disk_cache.dart';
import 'translation_store.dart';
import 'beblia_repo.dart';
import 'extra_books.dart';
import '../core/num_safe.dart';

class BibleVersion {
  final String api, name, shortName;
  final bool rtl;
  final bool bolls; // bolls.life source (book ids 1..66) instead of HelloAO
  final String? beblia; // Beblia XML file name (Beblia source) instead of HelloAO
  /// ترجمة تحمل الأسفار الزائدة (القانون الثاني)، فتُعرض معها في القراءة والمقارنة.
  final bool extras;
  const BibleVersion(this.api, this.name, this.shortName, this.rtl, {this.bolls = false, this.beblia, this.extras = false});
}

class BibleBook {
  final String id, name;
  final int chapters;
  BibleBook(this.id, this.name, this.chapters);
}

/// Pinned HelloAO translations from the page (0.10.8). Chapters are fetched one at a time and cached.
const bibleVersions = [
  BibleVersion('SVD', 'فاندايك (SVD)', 'SVD', true, bolls: true),
  BibleVersion('BEBLIA_LA', 'ترجمة الحياة (Beblia LA)', 'Beblia LA', true, beblia: 'ArabicLABible.xml'),
  BibleVersion('BEBLIA_GNA', 'الأخبار السارة / المشتركة (Beblia GNA)', 'Beblia GNA', true, beblia: 'ArabicGNABible.xml'),
  BibleVersion('KJV', 'King James Version (KJV)', 'KJV', false, bolls: true),
  BibleVersion('arb_gna', 'الترجمة العربية المشتركة ٢٠٢٥ (GNA 2025)', 'GNA2025', true),
  BibleVersion('arb_tma', 'المعنى الصحيح لإنجيل المسيح (TMA)', 'TMA', true),
  BibleVersion('grc_gtr', 'النص المقبول اليوناني (TR، GTR)', 'GTR', false),
  BibleVersion('grc_byz', 'النص البيزنطي اليوناني (BYZ)', 'BYZ', false),
  BibleVersion('grc_mtk', 'نص الأغلبية اليوناني (MTK)', 'MTK', false),
  BibleVersion('grc_tis', 'العهد الجديد اليوناني، تيشندورف (TIS)', 'TIS', false),
  BibleVersion('grc_tcg', 'العهد الجديد اليوناني النقدي (TCG)', 'TCG', false),
  BibleVersion('grc_bre', 'السبعينية اليونانية (Brenton، BRE)', 'BRE', false),
  BibleVersion('hbo_wlc', 'العهد القديم العبري، مخطوطة لينينغراد (WLC)', 'WLC', true),
  BibleVersion('lat_clv', 'الفولجاتا اللاتينية الكليمنتية ١٥٩٨ (CLV)', 'CLV', false),
  // الوحيدة المجانية التي تحمل الأسفار الزائدة (ملكية عامة): ٨١ سفرًا.
  BibleVersion('WEB_BE', 'الإنجليزية مع الأسفار الزائدة (WEB)', 'WEB+', false, extras: true),
];

class BibleRepo {
  /// Verses of one chapter for a version, from the right source (HelloAO, bolls.life or Beblia XML).
  /// A fully or partially downloaded translation (Downloads tab) is read from the device first.
  Future<Map<int, String>> verses(BibleVersion v, int bookIdx, String osis, int ch) async {
    if (v.extras) return ExtraBooksRepo.instance.chapter(osis, ch);
    for (final id in [v.api, 'HELLOAO_${v.api}']) {
      final local = await TranslationStore.chapter(id, bookIdx + 1, ch);
      if (local != null && local.isNotEmpty) return local;
    }
    return v.beblia != null ? BebliaRepo().chapter(v.beblia!, bookIdx + 1, ch) : v.bolls ? BollsRepo().chapter(v.api, bookIdx + 1, ch) : chapter(v.api, osis, ch);
  }

  static const base = 'https://bible.helloao.org/api';

  Future<String> _get(String url, String cacheKey) async {
    final c = await DiskCache.read(cacheKey);
    if (c != null) return c;
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
    if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
    final raw = utf8.decode(r.bodyBytes);
    await DiskCache.write(cacheKey, raw);
    return raw;
  }

  Future<List<BibleBook>> books(String api, {bool extras = false}) async {
    final raw = await _get('$base/$api/books.json', 'asfar_bible_books_$api');
    final rows = jsonDecode(raw)['books'] as List;
    final out = [for (final b in rows) BibleBook(b['id'], (b['commonName'] ?? b['name']).toString(), asInt(b['numberOfChapters']))];
    if (extras) {
      // الأسفار الزائدة تُلحق بآخر القائمة بأسمائها العربية، فيصلها القارئ بعد العهد الجديد.
      out.addAll([for (final b in extraBooks) BibleBook(b.id, b.name, b.chapters)]);
    }
    return out;
  }

  /// قائمة أسفار ترجمة الأسفار الزائدة كاملة (٨١) بأسمائها من فهرسها.
  Future<List<BibleBook>> extraIndexBooks() async {
    final idx = await ExtraBooksRepo.instance.index();
    return [for (final b in idx) BibleBook(b.id, b.name, b.chapters)];
  }

  /// Verse number -> text, parsed like the page's parseChapterPayload.
  Future<Map<int, String>> chapter(String api, String book, int ch) async {
    final raw = await _get('$base/$api/$book/$ch.json', 'asfar_bible_${api}_${book}_$ch');
    final content = (jsonDecode(raw)['chapter']?['content'] as List?) ?? [];
    final out = <int, String>{};
    for (final row in content) {
      if (row is! Map || row['type'] != 'verse') continue;
      final n = asInt(row['number']);
      if (n <= 0) continue;
      var t = '';
      final c = row['content'];
      if (c is List) {
        t = c.map((x) => x is String ? x : (x is Map ? (x['text'] ?? '') : '')).join('');
      } else if (row['text'] is String) {
        t = row['text'];
      }
      t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (t.isNotEmpty) out[n] = t;
    }
    return out;
  }
}
