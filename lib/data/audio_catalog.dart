import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/num_safe.dart';

/// كتالوج تسجيلات الكتاب المقدس المرخّصة من Open.Bible.
/// لا يُستضاف منه شيء: التطبيق ينزّل من المصدر مباشرة برخصة كل لغة وإسنادها.
class AudioArtifact {
  final String id, file;
  final int bytes;
  const AudioArtifact({required this.id, required this.file, required this.bytes});
}

class AudioBible {
  final String slug, language, languageCode, country, scope, provider;
  final List<String> licenses;
  final List<AudioArtifact> artifacts;
  const AudioBible({
    required this.slug, required this.language, required this.languageCode, required this.country,
    required this.scope, required this.provider, required this.licenses, required this.artifacts,
  });

  int get bytes => artifacts.fold(0, (a, b) => a + b.bytes);
  String get sizeLabel => bytes >= 1073741824
      ? '${(bytes / 1073741824).toStringAsFixed(2)} جيجابايت'
      : '${(bytes / 1048576).round()} ميجابايت';

  /// الرخصة تسمح بإعادة النشر والتعديل: CC BY، CC BY-SA، أو ملكية عامة.
  /// ما كان NC أو ND أو بلا رخصة معلنة لا يُعرض كمتاح.
  bool get usable => licenses.any((l) => l == 'CC-BY' || l == 'CC-BY-SA' || l == 'PD');

  String get licenseLabel {
    if (licenses.isEmpty) return 'لا رخصة معلنة';
    return licenses.map((l) => switch (l) {
          'CC-BY-SA' => 'CC BY-SA',
          'CC-BY' => 'CC BY',
          'PD' => 'ملكية عامة',
          _ => l,
        }).join(' · ');
  }

  String get attribution =>
      'التسجيل: ${provider.isEmpty ? 'غير مذكور' : provider} — ${language.isEmpty ? slug : language} — ${licenseLabel} — المصدر open.bible';
}

class AudioCatalog {
  final List<AudioBible> entries;
  final String origin; // cache | remote | none
  const AudioCatalog(this.entries, {this.origin = 'none'});

  static const remoteUrl = 'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/audio_catalog.json';

  static Future<File> _cacheFile() async {
    final dir = await getApplicationSupportDirectory();
    final d = Directory('${dir.path}/packs');
    await d.create(recursive: true);
    return File('${d.path}/audio_catalog.json');
  }

  static AudioCatalog parse(String raw, {String origin = 'cache'}) {
    final doc = jsonDecode(raw) as Map<String, dynamic>;
    final list = <AudioBible>[];
    for (final e in (doc['entries'] as List? ?? const [])) {
      if (e is! Map) continue;
      final arts = <AudioArtifact>[];
      for (final a in (e['artifacts'] as List? ?? const [])) {
        if (a is! Map) continue;
        final id = '${a['id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        arts.add(AudioArtifact(id: id, file: '${a['file'] ?? ''}', bytes: asInt(a['bytes'])));
      }
      if (arts.isEmpty) continue;
      // لا يُدخل الكتالوج إلا ما له مزوّد معلن ورخصة تسمح بالاستعمال:
      // CC BY أو CC BY-SA أو ملكية عامة. ما عدا ذلك يُسقط عند القراءة لا عند العرض.
      final prov = '${e['provider'] ?? ''}'.trim();
      final lics = [for (final l in (e['licenses'] as List? ?? const [])) '$l'];
      if (prov.isEmpty) continue;
      if (!lics.any((l) => l == 'CC-BY' || l == 'CC-BY-SA' || l == 'PD')) continue;
      list.add(AudioBible(
        slug: '${e['slug'] ?? ''}',
        language: '${e['language'] ?? ''}',
        languageCode: '${e['languageCode'] ?? ''}',
        country: '${e['country'] ?? ''}',
        scope: '${e['scope'] ?? ''}',
        provider: '${e['provider'] ?? ''}',
        licenses: [for (final l in (e['licenses'] as List? ?? const [])) '$l'],
        artifacts: arts,
      ));
    }
    return AudioCatalog(list, origin: origin);
  }

  /// المخزّن أولًا (يعمل بلا اتصال)، ثم الأحدث من المستودع إن جاء.
  static Future<AudioCatalog> load({http.Client? client}) async {
    AudioCatalog? cached;
    try {
      final f = await _cacheFile();
      if (await f.exists()) cached = parse(await f.readAsString(), origin: 'cache');
    } catch (_) {}
    try {
      final c = client ?? http.Client();
      final r = await c.get(Uri.parse(remoteUrl)).timeout(const Duration(seconds: 10));
      if (client == null) c.close();
      if (r.statusCode == 200) {
        final remote = parse(utf8.decode(r.bodyBytes), origin: 'remote');
        if (remote.entries.isNotEmpty) {
          try {
            await (await _cacheFile()).writeAsString(utf8.decode(r.bodyBytes));
          } catch (_) {}
          return remote;
        }
      }
    } catch (_) {}
    return cached ?? const AudioCatalog([]);
  }

  List<AudioBible> get usable => [for (final e in entries) if (e.usable) e];

  /// عنوان أصل واحد: نقطة ثابتة في المصدر، وهي التي تعيد تحويلًا موقّعًا قصير الأجل.
  static String artifactUrl(String id) => 'https://api.open.bible/artifactContent/$id';
}
