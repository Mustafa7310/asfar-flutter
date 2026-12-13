import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/log.dart';
import '../core/update_check.dart';
import 'pack_schema.dart';

export 'pack_schema.dart';

/// الإضافات = حزم تعليمات: ملف JSON واحد لكل حزمة، فيه عنوان ونص تعليمات يُضاف
/// لتعليمات العبد بعد شخصيته. لا كود ولا صلاحيات ولا تنزيل برامج: نص فقط،
/// فيبقى كل شيء داخل التطبيق ومجانًا، والتعليمات الطويلة تستهلك من حدّ الخدمة المجانية.
/// المنطق النقي (التحقق والحقن) في pack_schema.dart ليُختبر بلا Flutter.

/// عنوان كَاتَالُوج الإضافات: ملف يُنشر في مستودع التطبيق العام (asfar-flutter) في المسار
/// packs/catalog.json على الفرع main، والتطبيق يقرأه فقط ولا يكتب فيه.
/// تغيير الفرع أو المسار هنا وبس لو تغيّر مكان النشر.
const kPacksCatalogUrl = 'https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/main/packs/catalog.json';

/// حزمة مخزَّنة في الجهاز + حالتها.
class PackStore {
  PackStore._();
  static final instance = PackStore._();
  static const _key = 'asfar_packs_v1';

  final packs = <AbdPack>[];
  bool loaded = false;

  /// يُزاد عند أي تغيير لتُعيد الواجهات بناء نفسها.
  final version = ValueNotifier<int>(0);

  List<AbdPack> get enabled => [for (final p in packs) if (p.enabled) p];

  /// حزمة قارئ النصوص الممسوحة إن كانت مثبتة ومفعّلة (تُظهر زر «نص» في قارئ PDF).
  AbdPack? get ocrPack {
    for (final p in packs) {
      if (p.kind == 'ocr' && p.enabled) return p;
    }
    return null;
  }

  bool get hasOcr => ocrPack != null;

  /// حزمة فهرس المخطوطات (msdata) إن كانت مثبتة ومفعّلة.
  AbdPack? get msPack {
    for (final p in packs) {
      if (p.kind == 'msdata' && p.enabled) return p;
    }
    return null;
  }

  bool get hasMs => msPack != null;

  /// الإضافات المثبتة والمفعّلة (وظيفة واحدة لكل واحدة، ولها محادثتها).
  List<AbdPack> get addons => [for (final p in packs) if (p.kind == 'addon' && p.enabled) p];

  AbdPack? addonById(String id) {
    for (final p in packs) {
      if (p.id == id) return p;
    }
    return null;
  }
  int get enabledCount => enabled.length;

  Future<void> ensureLoaded() async {
    if (loaded) return;
    try {
      final sp = await SharedPreferences.getInstance();
      final j = jsonDecode(sp.getString(_key) ?? 'null');
      if (j is Map && j['packs'] is List) {
        for (final e in j['packs'] as List) {
          final r = parsePack(e, source: '${(e is Map ? e['source'] : null) ?? 'import'}', appVersion: appVersion);
          if (r.pack != null) {
            r.pack!.addedAt = '${(e is Map ? e['addedAt'] : null) ?? ''}';
            packs.add(r.pack!);
          }
        }
      }
    } catch (e) {
      quietCatch(e);
    }
    loaded = true;
    version.value++;
  }

  Future<void> _save() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_key, jsonEncode({'v': 1, 'packs': [for (final p in packs) p.toJson()]}));
    } catch (e) {
      quietCatch(e);
    }
    version.value++;
  }

  /// يثبّت حزمة أو يحدّثها إن كان المعرف موجودًا. يرجع رسالة خطأ أو null.
  Future<String?> install(AbdPack p) async {
    await ensureLoaded();
    if (p.addedAt.isEmpty) p.addedAt = DateTime.now().toIso8601String();
    final i = packs.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      p.enabled = packs[i].enabled;
      packs[i] = p;
    } else {
      packs.add(p);
    }
    await _save();
    return null;
  }

  Future<void> remove(String id) async {
    await ensureLoaded();
    packs.removeWhere((p) => p.id == id);
    await _save();
  }

  Future<void> setEnabled(String id, bool on) async {
    await ensureLoaded();
    for (final p in packs) {
      if (p.id == id) p.enabled = on;
    }
    await _save();
  }

  /// نص يوصف به حال الإضافات في شاشة النماذج.
  String summaryLine() {
    final n = enabledCount;
    if (n == 0) return 'الإضافات: مفيش حزمة مفعّلة. الحزم تعليمات إضافية للعبد من تبويب «الإضافات» في التنزيلات.';
    return 'الإضافات: $n ${n == 1 ? 'حزمة مفعّلة' : 'حزم مفعّلة'} تُضاف لتعليمات العبد بعد شخصيته، وتستهلك من حدّ اليوم المجاني لأنها تطوّل الطلب.';
  }

  /// يضيف تعليمات الحزم المفعّلة إلى تعليمات العبد. الحزمة بلا مسارات تعمل في كل المسارات.
  String injectPrompt(String system, {required String track}) => buildPackPrompt(system, packs, track: track);
}

/// سطر في كَاتَالُوج الموقع. حقول العرض (author/icon/featured/curated/rank)
/// هي ما يجعل الشاشة تعمل كمتجر: التصنيفات والترتيب والناشر.
class PackCatalogEntry {
  final String id, title, summary, version, minApp, url, author, icon;
  final String kind, category, iconName;
  final List<String> tracks;
  final bool featured, curated;
  final int rank;
  const PackCatalogEntry({
    required this.id,
    required this.title,
    this.summary = '',
    this.version = '',
    this.minApp = '',
    required this.url,
    this.tracks = const [],
    this.author = '',
    this.icon = '',
    this.featured = false,
    this.curated = false,
    this.rank = 9999,
    this.kind = 'instructions',
    this.category = '',
    this.iconName = '',
  });

  /// ينسخ بيانات المتجر إلى الحزمة عند التثبيت.
  AbdPack merge(AbdPack p) {
    if (author.isNotEmpty) p.author = author;
    if (iconName.isNotEmpty) p.iconName = iconName;
    if (icon.isNotEmpty) p.icon = icon;
    p.featured = featured;
    p.curated = curated;
    p.rank = rank;
    if (summary.isNotEmpty && p.summary.isEmpty) p.summary = summary;
    return p;
  }
}

class CatalogResult {
  final List<PackCatalogEntry> entries;
  final String? error;
  const CatalogResult(this.entries, this.error);
}

final _idRe = RegExp(r'^[a-z0-9][a-z0-9_-]{2,39}$');

/// يقرأ كَاتَالُوج الموقع. يرجع رسالة عربية واضحة عند الفشل.
Future<CatalogResult> fetchPackCatalog({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final r = await c.get(Uri.parse(kPacksCatalogUrl)).timeout(const Duration(seconds: 15));
    if (r.statusCode == 404) return const CatalogResult([], 'كَاتَالُوج الإضافات لسه مش منشور على الموقع.');
    if (r.statusCode != 200) return CatalogResult(const [], 'تعذر قراءة الكَاتَالُوج (رمز ${r.statusCode}).');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is! Map || j['packs'] is! List) return const CatalogResult([], 'صيغة الكَاتَالُوج غير معروفة.');
    final out = <PackCatalogEntry>[];
    for (final e in j['packs'] as List) {
      if (e is! Map) continue;
      final id = '${e['id'] ?? ''}'.trim();
      final title = '${e['title'] ?? ''}'.trim();
      final url = '${e['url'] ?? ''}'.trim();
      if (!_idRe.hasMatch(id) || title.isEmpty || !(url.startsWith('https://') || url.startsWith('http://'))) continue;
      final rankRaw = e['rank'];
      out.add(PackCatalogEntry(
        id: id,
        title: title,
        summary: '${e['summary'] ?? ''}'.trim(),
        version: '${e['version'] ?? ''}'.trim(),
        minApp: '${e['minApp'] ?? ''}'.trim(),
        url: url,
        tracks: [for (final t in (e['tracks'] is List ? e['tracks'] as List : const [])) if (kPackTracks.contains('$t')) '$t'],
        author: '${e['author'] ?? ''}'.trim(),
        icon: '${e['icon'] ?? ''}'.trim(),
        featured: e['featured'] == true,
        curated: e['curated'] == true,
        rank: rankRaw is num ? rankRaw.toInt() : (int.tryParse('${rankRaw ?? ''}') ?? 9999),
        kind: kPackKinds.contains('${e['kind'] ?? ''}') ? '${e['kind']}' : 'instructions',
        category: '${e['category'] ?? ''}'.trim(),
        iconName: '${e['iconName'] ?? ''}'.trim(),
      ));
    }
    return CatalogResult(out, null);
  } catch (e) {
    quietCatch(e);
    return const CatalogResult([], 'تعذر الوصول لكَاتَالُوج الإضافات. تأكد من الاتصال بالإنترنت.');
  } finally {
    if (client == null) c.close();
  }
}

/// ينزّل حزمة من رابط ويتحقق منها. يرجع الحزمة أو رسالة خطأ.
Future<(AbdPack?, String?)> fetchPackFromUrl(String url, {http.Client? client}) async {
  final u = Uri.tryParse(url.trim());
  if (u == null || !(u.scheme == 'https' || u.scheme == 'http')) return (null, 'الرابط غير صالح');
  final c = client ?? http.Client();
  try {
    final r = await c.get(u).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) return (null, 'تعذر تنزيل الحزمة (رمز ${r.statusCode})');
    final parsed = parsePack(utf8.decode(r.bodyBytes), source: 'catalog', appVersion: appVersion);
    return (parsed.pack, parsed.error);
  } catch (e) {
    quietCatch(e);
    return (null, 'تعذر تنزيل الحزمة. تأكد من الاتصال.');
  } finally {
    if (client == null) c.close();
  }
}
