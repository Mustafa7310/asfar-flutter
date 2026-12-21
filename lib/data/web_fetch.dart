import 'dart:convert';
import 'dart:isolate';

import 'package:http/http.dart' as http;

/// مصدر جُلبت صفحته فعلاً الآن. لا يدخل هذا الصنف شيء لم نقرأه بأنفسنا.
class WebSource {
  final String title, url, text;
  const WebSource({required this.title, required this.url, required this.text});

  Map<String, dynamic> toMap() => {'title': title, 'url': url};
}

/// جلب من الويب بلا مفتاح ولا حساب: بحث DuckDuckGo (HTML) وواجهة ويكيبيديا،
/// ثم قراءة الصفحة نفسها. كل ما يعود هنا مقروء الآن، ويُوسم كذلك في الطلب.
class WebFetch {
  WebFetch._();

  static const _ua = 'Mozilla/5.0 (Linux; Android 13) Asfar/1.0';
  static const _maxPageChars = 2400;

  static final _tag = RegExp(r'<script[\s\S]*?</script>|<style[\s\S]*?</style>', caseSensitive: false);
  static final _anyTag = RegExp(r'<[^>]+>');

  /// نص الصفحة: فقراتها أولاً (لا قوائم التنقل)، وإن لم تكن فيها فقرات فالنص كله.
  static String body(String html) {
    final cleaned = html.replaceAll(_tag, ' ');
    final blocks = RegExp(r'<(p|h1|h2|h3|li)[^>]*>([\s\S]*?)</\1>', caseSensitive: false)
        .allMatches(cleaned)
        .map((m) => plain(m.group(2)!))
        .where((t) => t.length > 40)
        .toList();
    final joined = blocks.join(' ').trim();
    return joined.length >= 400 ? joined : plain(html);
  }

  /// نص الصفحة مقروءاً بلا وسوم.
  static String plain(String html) {
    var t = html.replaceAll(_tag, ' ');
    t = t.replaceAll(_anyTag, ' ');
    t = t.replaceAll('&nbsp;', ' ').replaceAll('&amp;', '&').replaceAll('&quot;', '"').replaceAll('&#39;', "'").replaceAll('&lt;', '<').replaceAll('&gt;', '>');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t;
  }

  static String _title(String html) {
    final m = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false).firstMatch(html);
    return m == null ? '' : plain(m.group(1)!);
  }

  /// روابط نتائج البحث: DuckDuckGo أولاً، وويكيبيديا إن لم يُرجع شيئاً.
  static Future<List<({String title, String url})>> search(String query, {int limit = 3}) async {
    final out = <({String title, String url})>[];
    try {
      final r = await http.get(
        Uri.parse('https://html.duckduckgo.com/html/?q=${Uri.encodeQueryComponent(query)}'),
        headers: {'User-Agent': _ua, 'Accept-Language': 'ar,en'},
      ).timeout(const Duration(seconds: 15));
      if (r.statusCode == 200) {
        final body = utf8.decode(r.bodyBytes, allowMalformed: true);
        for (final m in RegExp(r'<a[^>]+class="result__a"[^>]+href="([^"]+)"[^>]*>([\s\S]*?)</a>', caseSensitive: false).allMatches(body)) {
          var url = m.group(1)!;
          final u = Uri.tryParse(url);
          final target = u?.queryParameters['uddg'];
          if (target != null) url = target;
          if (url.startsWith('//')) url = 'https:$url';
          if (!url.startsWith('http')) continue;
          final title = plain(m.group(2)!);
          if (title.isEmpty) continue;
          if (out.any((e) => e.url == url)) continue;
          out.add((title: title, url: url));
          if (out.length >= limit) break;
        }
      }
    } catch (_) {
      // لا شبكة أو حجب: نكمل بويكيبيديا، وإن فشل الاثنان فالنتيجة فارغة بصدق.
    }
    if (out.isEmpty) out.addAll(await wikipedia(query, limit: limit));
    return out;
  }

  /// نتائج ويكيبيديا العربية (بلا مفتاح): عنوان ومقتطف ورابط الصفحة.
  static Future<List<({String title, String url})>> wikipedia(String query, {int limit = 2}) async {
    try {
      final api = Uri.parse('https://ar.wikipedia.org/w/api.php?action=query&list=search&srlimit=$limit'
          '&srsearch=${Uri.encodeQueryComponent(query)}&format=json&utf8=1');
      final r = await http.get(api, headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return const [];
      final d = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
      final hits = ((d['query']?['search'] as List?) ?? const []).whereType<Map>();
      return [
        for (final h in hits)
          (title: '${h['title']}', url: 'https://ar.wikipedia.org/wiki/${Uri.encodeComponent('${h['title']}'.replaceAll(' ', '_'))}')
      ];
    } catch (_) {
      return const [];
    }
  }

  /// يقرأ صفحة ويعيد نصها، أو null إن فشل الجلب أو كان النص بلا قيمة.
  static Future<WebSource?> page(String url, {String? fallbackTitle}) async {
    try {
      final r = await http.get(Uri.parse(url), headers: {'User-Agent': _ua, 'Accept-Language': 'ar,en'})
          .timeout(const Duration(seconds: 20));
      if (r.statusCode < 200 || r.statusCode >= 300) return null;
      final body0 = utf8.decode(r.bodyBytes, allowMalformed: true);
      var text = body(body0);
      final t = _title(body0);
      if (text.length < 200) return null;
      if (text.length > _maxPageChars) text = '${text.substring(0, _maxPageChars)}…';
      return WebSource(title: (t.isEmpty ? (fallbackTitle ?? url) : t), url: url, text: text);
    } catch (_) {
      return null;
    }
  }

  /// بحث ثم قراءة أفضل صفحتين فعلاً. يعيد ما قُرئ فقط.
  ///
  /// الجلب والتنقية يجريان في عزلة مستقلة (Isolate)، فلا يتجمّد خيط الواجهة
  /// أثناء سؤال: البحث وقراءة صفحتين يستغرقان ثواني، ولا يصح أن يتوقف معها
  /// الرسم أو الكتابة في المحادثة.
  static Future<List<WebSource>> research(String query, {int pages = 2}) async {
    try {
      final maps = await Isolate.run(() => _researchSync(query, pages));
      return [for (final m in maps) WebSource(title: m['t'] ?? '', url: m['u'] ?? '', text: m['x'] ?? '')];
    } catch (_) {
      // إن تعذّرت العزلة (بيئة لا تدعمها) نعود للتنفيذ المباشر بدل الفشل.
      return _researchDirect(query, pages);
    }
  }

  static Future<List<WebSource>> _researchDirect(String query, int pages) async {
    final hits = await search(query, limit: pages + 1);
    final out = <WebSource>[];
    for (final h in hits) {
      final p = await page(h.url, fallbackTitle: h.title);
      if (p != null) out.add(p);
      if (out.length >= pages) break;
    }
    return out;
  }

  /// كتلة سياق تُوضع قبل كلام النموذج: ما جُلب الآن، بعنوانه ورابطه.
  static String contextBlock(List<WebSource> sources) {
    if (sources.isEmpty) return '';
    final b = StringBuffer()
      ..writeln('[مصادر جُلبت من الويب في هذه اللحظة — اقرأها واحتجّ بها]')
      ..writeln('هذه نصوص قرأها التطبيق الآن من صفحاتها. ما ورد فيها معلومة مجلوبة؛ وما لم يرد فيها ولم تجلبه أنت يبقى من معرفتك، فقل ذلك صريحاً.');
    for (final s in sources) {
      b..writeln()..writeln('— ${s.title}')..writeln('الرابط: ${s.url}')..writeln(s.text);
    }
    b..writeln()..writeln('قاعدة العرض: استشهد فقط بمصادر هذا القسم بروابطها. أي رابط من معرفتك يُذكر كنص عادي بلا رابط.');
    return b.toString();
  }
}

/// نسخة العزلة: تعيد خرائط نصية قابلة للنقل بين العزل.
Future<List<Map<String, String>>> _researchSync(String query, int pages) async {
  final hits = await WebFetch.search(query, limit: pages + 1);
  final out = <Map<String, String>>[];
  for (final h in hits) {
    final p = await WebFetch.page(h.url, fallbackTitle: h.title);
    if (p != null) out.add({'t': p.title, 'u': p.url, 'x': p.text});
    if (out.length >= pages) break;
  }
  return out;
}
