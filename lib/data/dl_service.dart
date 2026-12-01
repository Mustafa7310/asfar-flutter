import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bible_repo.dart';
import 'dl_catalog.dart';

/// The page extends its static translation list at runtime from HelloAO's
/// available_translations.json (24h cache). This mirrors that merge: dedupe by
/// apiId/id, kind from HELLOAO_KINDS then dialect-language rule, group by language.
class DlCatalogService {
  DlCatalogService._();

  static const _dialectLangs = {'aeb', 'apc', 'ajp', 'ary', 'arq', 'aao', 'acm', 'acq', 'acx', 'arz'};

  static const _helloAoKinds = {
    'BSB': 'literal', 'GHT': 'literal', 'deu_btd': 'literal', 'deu_elbbk': 'literal', 'deu_elo': 'literal', 'deu_sch': 'literal', 'eng_cpb': 'literal', 'eng_dby': 'literal', 'eng_lsv': 'literal', 'eng_leb': 'literal', 'eng_msb': 'literal', 'eng_rv5': 'literal', 'eng_ulb': 'literal', 'eng_webc': 'literal', 'eng_webpb': 'literal', 'eng_webu': 'literal', 'eng_wmb': 'literal', 'eng_wmu': 'literal', 'eng_kja': 'literal', 'eng_jps': 'literal', 'eng_lee': 'literal', 'fra_jnd': 'literal', 'fra_ost': 'literal',
    'deu_l12': 'historic', 'eng_bre': 'historic', 'eng_boy': 'historic', 'eng_lxu': 'historic', 'eng_lxx': 'historic', 'eng_dra': 'historic', 'eng_gnv': 'historic', 'eng_tnt': 'historic', 'eng_w88': 'historic', 'eng_wbs': 'historic', 'eng_wyc2017': 'historic', 'eng_wyc2018': 'historic', 'eng_oke': 'historic', 'heb_scg': 'historic',
    'eng_abt': 'critical', 'eng_asvbt': 'critical', 'eng_rgt': 'critical', 'eng_sblg': 'critical', 'eng_tcg': 'critical', 'eng_ugr': 'critical', 'grc_byz': 'critical', 'grc_gtr': 'critical', 'grc_mtk': 'critical', 'grc_tcg': 'critical', 'grc_tis': 'critical',
    'eng_bsb': 'dynamic', 'eng_noy': 'dynamic', 'fra_bds': 'dynamic', 'fra_fc1': 'dynamic', 'hin_irv5': 'dynamic', 'HINIRV': 'dynamic', 'cmn_cuv': 'dynamic', 'ita_itl': 'dynamic', 'ita_ivr': 'dynamic', 'rus_rsz': 'dynamic', 'arb_gna': 'dynamic', 'arb_tma': 'dynamic', 'arb_kez': 'dynamic', 'eng_nna': 'dynamic', 'fra_ncl': 'dynamic', 'heb_mod': 'dynamic', 'heb_lbm': 'dynamic',
    'eng_bbe': 'simplified', 'eng_glw': 'simplified',
    'AAB': 'paraphrase', 'eng_ojb': 'paraphrase', 'eng_t4t': 'paraphrase', 'eng_our': 'paraphrase',
    'aeb_ubs': 'dialect', 'aeb_wbt': 'dialect',
    'arb_vdv': 'fusha',
  };

  /// The page's helloAoLanguageGroup: Arabic-family, en, fr, de, el/grc, he/hbo, la, sy; others skipped.
  static String? languageGroup(String lang) {
    final c = lang.toLowerCase().trim();
    bool any(List<String> xs) => xs.contains(c);
    if (any(['ara', 'arb', 'ar', 'acm', 'acq', 'aeb', 'apc', 'ajp', 'ary', 'arq', 'aao', 'acx', 'arz']) || c.startsWith('ar-')) return 'العربية';
    if (any(['eng', 'en']) || c.startsWith('en-')) return 'الإنجليزية';
    if (any(['fra', 'fre', 'fr']) || c.startsWith('fr-')) return 'الفرنسية';
    if (any(['deu', 'ger', 'de']) || c.startsWith('de-')) return 'الألمانية';
    if (any(['ell', 'gre', 'el', 'grc']) || c.startsWith('el-')) return 'اليونانية';
    if (any(['heb', 'he', 'hbo']) || c.startsWith('he-')) return 'العبرية';
    if (any(['lat', 'la']) || c.startsWith('la-')) return 'اللاتينية';
    if (any(['syr', 'syc', 'sy']) || c.startsWith('sy-')) return 'السريانية';
    return null;
  }

  static String _norm(String s) => s
      .replaceAll(RegExp(r'[ً-ٰٟ]'), '')
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'[^\w\sء-ي]'), '')
      .trim()
      .toLowerCase();

  static List<DlVersion>? _mem;

  /// Static catalog merged with live HelloAO editions (cached 24h in prefs).
  static Future<List<DlVersion>> all() async {
    if (_mem != null) return _mem!;
    final versions = [...dlVersions];
    final p = await SharedPreferences.getInstance();
    List<dynamic>? catalog;
    final cached = p.getString('asfar_helloao_catalog');
    final savedAt = p.getInt('asfar_helloao_catalog_at') ?? 0;
    if (cached != null && DateTime.now().millisecondsSinceEpoch - savedAt < 86400000) {
      try {
        catalog = jsonDecode(cached) as List;
      } catch (_) {}
    }
    if (catalog == null) {
      try {
        final r = await http.get(Uri.parse('${BibleRepo.base}/available_translations.json')).timeout(const Duration(seconds: 30));
        if (r.statusCode == 200) {
          final raw = utf8.decode(r.bodyBytes);
          catalog = (jsonDecode(raw)['translations'] as List?) ?? [];
          await p.setString('asfar_helloao_catalog', jsonEncode(catalog));
          await p.setInt('asfar_helloao_catalog_at', DateTime.now().millisecondsSinceEpoch);
        }
      } catch (_) {}
    }
    if (catalog != null) {
      final knownKeys = <String>{
        for (final v in versions) '${v.lang ?? ''}|${_norm(v.shortName ?? v.id)}',
      };
      final seenApi = <String>{for (final v in versions) v.apiId ?? v.id};
      for (final t in catalog) {
        if (t is! Map) continue;
        final apiId = '${t['id'] ?? ''}'.trim();
        if (apiId.isEmpty) continue;
        final lang = '${t['language'] ?? ''}';
        final group = languageGroup(lang);
        if (group == null) continue;
        if (seenApi.contains(apiId)) continue;
        final shortName = '${t['shortName'] ?? apiId}';
        final key = '$lang|${_norm(shortName)}';
        if (knownKeys.contains(key)) continue;
        seenApi.add(apiId);
        knownKeys.add(key);
        final kind = _helloAoKinds[apiId] ?? (_dialectLangs.contains(lang.toLowerCase()) ? 'dialect' : 'general');
        final rtl = '${t['textDirection'] ?? ''}'.toLowerCase() == 'rtl' ||
            (t['textDirection'] == null && (lang.toLowerCase() == 'ar' || lang.toLowerCase().startsWith('ar')));
        versions.add(DlVersion(
          'HELLOAO_$apiId',
          '${t['name'] ?? t['englishName'] ?? apiId} ($shortName)',
          kind == 'dialect' ? 'اللهجات العربية' : group,
          'helloao',
          kind,
          shortName: shortName,
          lang: lang,
          dir: rtl ? 'rtl' : 'ltr',
          apiId: apiId,
        ));
      }
    }
    return _mem = versions;
  }
}
