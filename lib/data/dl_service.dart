import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'bible_repo.dart';
import 'dl_catalog.dart';
import 'downloader.dart' show dlErrorText;

/// The page extends its static translation list at runtime from HelloAO's
/// available_translations.json (24h cache). This mirrors that merge: dedupe by
/// apiId/id, kind from HELLOAO_KINDS then dialect-language rule, group by language.
class DlCatalogService {
  DlCatalogService._();

  static const _dialectLangs = {'aeb', 'apc', 'ajp', 'ary', 'arq', 'aao', 'acm', 'acq', 'acx', 'arz'};

  static const _helloAoKinds = {
    'BSB': 'literal', 'GHT': 'literal', 'deu_btd': 'literal', 'deu_elbbk': 'literal', 'deu_elo': 'literal', 'deu_sch': 'literal', 'eng_cpb': 'literal', 'eng_dby': 'literal', 'eng_lsv': 'literal', 'eng_leb': 'literal', 'eng_msb': 'literal', 'eng_rv5': 'literal', 'eng_ulb': 'literal', 'eng_webc': 'literal', 'eng_webpb': 'literal', 'eng_webu': 'literal', 'eng_wmb': 'literal', 'eng_wmu': 'literal', 'eng_kja': 'literal', 'eng_jps': 'literal', 'eng_lee': 'literal', 'fra_jnd': 'literal', 'fra_ost': 'literal',
    'deu_l12': 'historic', 'eng_bre': 'historic', 'eng_boy': 'historic', 'eng_lxu': 'historic', 'eng_lxx': 'historic', 'eng_dra': 'historic', 'eng_gnv': 'historic', 'eng_tnt': 'historic', 'eng_w88': 'historic', 'eng_wbs': 'historic', 'eng_wyc2017': 'historic', 'eng_wyc2018': 'historic', 'eng_oke': 'historic', 'heb_scg': 'historic',
    'GHTG': 'critical', 'HBOMAS': 'critical', 'eng_abt': 'critical', 'eng_emtv': 'critical', 'eng_f35': 'critical', 'eng_tce': 'critical', 'grc_f35': 'critical', 'grc_sbl': 'critical', 'grc_sr': 'critical', 'grc_srg': 'critical', 'hbo_sr': 'critical',
    'deu_tkw': 'dynamic', 'eng_net': 'dynamic', 'eng_nmv': 'dynamic', 'eng_fbv': 'dynamic', 'eng_aoi': 'dynamic', 'eng_bar': 'dynamic', 'eng_e2t': 'dynamic', 'eng_nna': 'dynamic', 'fra_ncl': 'dynamic', 'heb_mod': 'dynamic', 'heb_lbm': 'dynamic',
    'eng_bbe': 'simplified', 'eng_glw': 'simplified',
    'AAB': 'paraphrase', 'eng_ojb': 'paraphrase', 'eng_t4t': 'paraphrase', 'eng_our': 'paraphrase',
    'aeb_ubs': 'dialect', 'aeb_wbt': 'dialect',
    'arb_vdv': 'fusha',
    'arb_tma': 'paraphrase', 'arb_gna': 'dynamic', 'grc_gtr': 'critical', 'grc_byz': 'critical', 'grc_mtk': 'critical', 'grc_tis': 'critical', 'grc_tcg': 'critical', 'grc_bre': 'historic', 'hbo_wlc': 'critical', 'lat_clv': 'historic',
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


  /// The page's normalizeCatalogText: lowercase, strip accents/combining marks, keep [a-z0-9] and Arabic.
  static String _normCat(String value) {
    final b = StringBuffer();
    for (final r in value.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      b.write(_accents[ch] ?? ch);
    }
    return b.toString().replaceAll(RegExp(r'[̀-ͯ]'), '').replaceAll(RegExp(r'[^a-z0-9؀-ۿ]+'), ' ').trim();
  }

  static const _accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', 'ă': 'a', 'ą': 'a',
    'ç': 'c', 'ć': 'c', 'č': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ě': 'e', 'ę': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i', 'ı': 'i', 'ñ': 'n', 'ň': 'n',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ů': 'u', 'ū': 'u',
    'ý': 'y', 'ÿ': 'y', 'ß': 'ss', 'æ': 'ae', 'œ': 'oe', 'š': 's', 'ś': 's', 'ş': 's', 'ș': 's',
    'ž': 'z', 'ź': 'z', 'ż': 'z', 'ğ': 'g', 'ł': 'l', 'ð': 'd', 'þ': 'th', 'ť': 't', 'ț': 't', 'ř': 'r', 'ď': 'd', 'đ': 'd',
  };

  /// The page's helloAoLanguageCode.
  static String _langCode(String group) => const {
        'العربية': 'ar', 'الإنجليزية': 'en', 'الفرنسية': 'fr', 'الألمانية': 'de',
        'اليونانية': 'el', 'العبرية': 'he', 'اللاتينية': 'la', 'السريانية': 'sy',
      }[group] ?? 'und';

  /// The page's helloAoEditionKey.
  static String _editionKey(Map t) {
    final lang = '${t['language'] ?? ''}'.toLowerCase();
    final short = _normCat('${t['shortName'] ?? ''}');
    final eng = _normCat('${t['englishName'] ?? t['name'] ?? ''}');
    final id = _normCat('${t['id'] ?? ''}');
    return '$lang|${short.isNotEmpty ? short : (eng.isNotEmpty ? eng : id)}';
  }

  static const _exactAliases = {
    'SVD': ['SVD', 'ARASVD'], 'KJV': ['KJV', 'ENGKJV'], 'ASV': ['ASV', 'ENGASV'], 'WEB': ['WEB', 'ENGWEB', 'ENGWEBP'],
    'NAV': ['NAV'], 'GNT': ['GNT', 'GNB'], 'NRSV': ['NRSV'], 'LSG': ['LSG', 'FRELSG'], 'LUT': ['LUT', 'GERLUT'],
    'ELB': ['ELB', 'GERELB'], 'SBLGNT': ['SBLGNT'], 'TR': ['TR', 'TR1550'], 'WLC': ['WLC'],
  };
  static const _langExpected = {
    'SVD': ['ara', 'arb', 'ar'], 'NAV': ['ara', 'arb', 'ar'], 'GNT': ['eng', 'en'], 'NRSV': ['eng', 'en'],
    'KJV': ['eng', 'en'], 'ASV': ['eng', 'en'], 'WEB': ['eng', 'en'], 'LSG': ['fra', 'fre', 'fr'],
    'LUT': ['deu', 'ger', 'de'], 'ELB': ['deu', 'ger', 'de'], 'SBLGNT': ['ell', 'gre', 'el', 'grc'],
    'TR': ['ell', 'gre', 'el', 'grc'], 'WLC': ['heb', 'he'],
  };

  /// The page's isAlreadyRepresentedByStaticEdition.
  static bool _representedByStatic(Map t, List<DlVersion> versions) {
    final lang = '${t['language'] ?? ''}'.toLowerCase();
    final tokens = [t['id'], t['shortName']].map((x) => '${x ?? ''}'.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '')).toList();
    for (final e in _exactAliases.entries) {
      if (!tokens.any((tk) => e.value.contains(tk))) continue;
      if (!(_langExpected[e.key] ?? []).contains(lang)) continue;
      if (versions.any((v) => v.id == e.key)) return true;
    }
    final title = _normCat('${t['englishName'] ?? t['name'] ?? ''}');
    if (title.isNotEmpty) {
      final g = languageGroup(lang);
      final code = g == 'العربية' ? 'ar' : g == 'الإنجليزية' ? 'en' : g == 'الفرنسية' ? 'fr' : g == 'الألمانية' ? 'de' : g == 'اليونانية' ? 'el' : 'he';
      for (final v in versions) {
        if ((v.lang ?? '') != code) continue;
        if (_normCat(v.name) == title) return true;
        final sn = v.shortName;
        if (sn != null && _normCat(sn) == _normCat('${t['shortName'] ?? '!'}')) return true;
      }
    }
    return false;
  }

  static List<DlVersion>? _mem;

  /// Reason the live HelloAO list could not be fetched (null when it loaded or came from cache).
  static String? liveError;

  /// Stable public contract for other screens (read only): same list as [all].
  static Future<List<DlVersion>> mergedVersions() => all();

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
      } catch (e) {
        liveError = 'تعذر قراءة الفهرس المخزن: $e';
      }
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
        if (r.statusCode != 200) liveError = 'تعذر جلب قائمة HelloAO: HTTP ${r.statusCode}';
      } catch (e) {
        liveError = 'تعذر جلب قائمة HelloAO: ${dlErrorText(e)}';
      }
    }
    if (catalog != null) {
      final knownKeys = <String>{
        for (final v in versions) '${v.lang ?? ''}|${_normCat(v.shortName ?? v.id)}',
      };
      // Faithful port of the page's loadHelloAoCatalog dedupe (0.11.0).
      final seenCatalogKeys = <String>{};
      for (final t in catalog) {
        if (t is! Map) continue;
        final group = languageGroup('${t['language'] ?? ''}');
        if (group == null) continue;
        final apiId = '${t['id'] ?? ''}'.trim();
        if (apiId.isEmpty) continue;
        final key = _editionKey(t);
        final lang = _langCode(group);
        final id = 'HELLOAO_$apiId';
        if (versions.any((v) => v.id == id)) continue; // pinned static edition
        if (seenCatalogKeys.contains(key) || _representedByStatic(t, versions)) continue;
        seenCatalogKeys.add(key);
        final shortName = '${t['shortName'] ?? apiId}';
        if (knownKeys.contains('$lang|${_normCat(shortName)}')) continue;
        final kind = _helloAoKinds[apiId] ?? (_dialectLangs.contains('${t['language'] ?? ''}'.toLowerCase()) ? 'dialect' : 'general');
        final rtl = '${t['textDirection'] ?? ''}'.toLowerCase() == 'rtl' ||
            (t['textDirection'] == null && (lang == 'ar' || lang == 'he'));
        versions.add(DlVersion(
          id,
          '${t['name'] ?? t['englishName'] ?? apiId} ($shortName)',
          kind == 'dialect' ? 'اللهجات العربية' : group,
          'helloao',
          kind,
          shortName: shortName,
          lang: lang,
          dir: rtl ? 'rtl' : 'ltr',
          apiId: apiId,
        ));
        knownKeys.add('$lang|${_normCat(shortName)}');
      }
    }
    if (catalog == null) return versions; // not cached: the next call retries the live list
    liveError = null;
    return _mem = versions;
  }
}
