import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/log.dart';
import 'library_store.dart';
import 'yt_captions.dart';

/// نصوص التفريغ (فيديو) والاقتباسات (صور): مصدر واحد معزول، وكاش محلي،
/// ودمج مع السجلات المحلية. تغيير المستودع أو الإصدار = تغيير [LibraryTexts.source]
/// وحده، ولا تُلمس الواجهة ولا البحث.
///
/// المفاتيح:
///   asfar_video_texts_v1  {items:[{videoId,url,title,lang,segments:[{t0,t1,text}],status,at}]}
///   asfar_quotes_v1       صور الاقتباسات؛ يُضاف لكل سجل اختياريًا: text, status
/// والكاش على القرص: <support>/packs/quotes-text.json و video-texts.json.

/// مقطع من التفريغ: من الثانية t0 إلى t1.
class VideoSegment {
  final double t0, t1;
  final String text;
  const VideoSegment(this.t0, this.t1, this.text);

  Map<String, dynamic> toJson() => {'t0': t0, 't1': t1, 'text': text};
  static VideoSegment? parse(dynamic j) {
    if (j is! Map) return null;
    final t = '${j['text'] ?? ''}'.trim();
    if (t.isEmpty) return null;
    double d(dynamic v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);
    return VideoSegment(d(j['t0']), d(j['t1']), t);
  }
}

/// تفريغ فيديو واحد، مفتاحه معرّف الفيديو المستخرج من اللينك (لا المعرّف الداخلي).
class VideoText {
  final String videoId, url, title, lang;
  final List<VideoSegment> segments;

  /// pending | done | failed | none | blocked
  final String status;

  /// manual | auto — من أي نوع ترجمة جاء النص.
  final String source;

  /// آخر محاولة جلب (مللي ثانية). بها يُمنع إعادة المحاولة قبل أسبوع.
  final int fetchedAt;
  final int at;

  const VideoText({
    required this.videoId,
    this.url = '',
    this.title = '',
    this.lang = 'ar',
    this.segments = const [],
    this.status = 'pending',
    this.source = '',
    this.fetchedAt = 0,
    this.at = 0,
  });

  String get plain => segments.map((s) => s.text).join(' ').trim();
  bool get hasTiming => segments.any((s) => s.t1 > s.t0);

  /// موضع الزمن لأول مقطع يحتوي الكلمة.
  double? timeOf(String needle) {
    final n = needle.trim();
    if (n.isEmpty) return null;
    for (final s in segments) {
      if (s.text.contains(n)) return s.t0;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'url': url,
        'title': title,
        'lang': lang,
        'segments': [for (final s in segments) s.toJson()],
        'status': status,
        'source': source,
        'fetchedAt': fetchedAt,
        'at': at,
      };

  static VideoText? parse(String videoId, dynamic j) {
    if (j is! Map) return null;
    final segs = <VideoSegment>[
      for (final s in (j['segments'] as List? ?? const []))
        if (VideoSegment.parse(s) != null) VideoSegment.parse(s)!,
    ];
    return VideoText(
      videoId: videoId,
      url: '${j['url'] ?? ''}',
      title: '${j['title'] ?? ''}',
      lang: '${j['lang'] ?? 'ar'}',
      segments: segs,
      status: '${j['status'] ?? (segs.isEmpty ? 'pending' : 'done')}',
      source: '${j['source'] ?? ''}',
      fetchedAt: j['fetchedAt'] is num ? (j['fetchedAt'] as num).toInt() : int.tryParse('${j['fetchedAt']}') ?? 0,
      at: j['at'] is num ? (j['at'] as num).toInt() : int.tryParse('${j['at']}') ?? 0,
    );
  }
}

/// نص اقتباس واحد (صورة) وحالته.
class QuoteText {
  final String imageId, text, status;
  const QuoteText({required this.imageId, this.text = '', this.status = 'pending'});
  bool get hasText => text.trim().isNotEmpty;
}

/// مصدر النصوص من السيرفر. المسار الوحيد الذي يُستبدل عند تحديد المستودع/الإصدار.
abstract class LibraryTextSource {
  Future<String?> quotesJson();
  Future<String?> videosJson();
}

/// يقرأ ملفين ثابتين من مستودع GitHub، بنفس طريقة packs/libraries.json.
/// المستودع والإصدار يُحدَّدان لاحقًا؛ التغيير هنا وحده.
class GitHubTextSource implements LibraryTextSource {
  static const repo = 'Mustafa7310/asfar-flutter';
  static const ref = 'packs'; // يُبدَّل إلى وسم الإصدار حين يُنشر فهرس النصوص
  static const quotesFile = 'quotes-text.json';
  static const videosFile = 'video-texts.json';

  const GitHubTextSource();

  String get base => 'https://raw.githubusercontent.com/$repo/$ref/packs/';

  Future<String?> _get(String name) async {
    try {
      final r = await http.get(Uri.parse('$base$name')).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      return utf8.decode(r.bodyBytes);
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  @override
  Future<String?> quotesJson() => _get(quotesFile);

  @override
  Future<String?> videosJson() => _get(videosFile);
}

class LibraryTexts {
  /// المسار الوحيد القابل للاستبدال.
  static LibraryTextSource source = const GitHubTextSource();

  static const videoKey = 'asfar_video_texts_v1';

  /// عتبة المطابقة بالشبكة (MSE على ٧٢ قيمة، مقياس ٠..٢٥٥ لكل قيمة).
  /// معايرة السيرفر على ٤٠ صورة حقيقية و٢٠٠٠ زوج: نفس الصورة بعد تصغير ١٦٠٠
  /// وإعادة ترميز q85 ← MSE أقصى ٠٫٢٥؛ صور مختلفة ← أقل قيمة ٦٫٤٧.
  /// **قيمة واحدة تُعدّل هنا** لو ظهرت مطابقات غلط على الجهاز.
  static const double quoteMatchMaxMse = 2;

  /// أنواع صور الاقتباسات كما يصنّفها السيرفر. النوع يؤثر في **البحث فقط**:
  /// كل الصور تظل ظاهرة في شاشة اقتباساتي.
  static const quoteKinds = {'page', 'cover', 'manuscript', 'blank', 'photo'};

  /// نوع الصورة من عنصر الملف المنشور: غير موجود أو غير معروف ← `page`
  /// (ملفات قديمة قبل التصنيف تُعامل كلها صفحات).
  static String quoteKindOf(dynamic v) {
    final k = '${v ?? ''}'.trim().toLowerCase();
    return quoteKinds.contains(k) ? k : 'page';
  }

  /// ملف نصوص الاقتباسات خارج SharedPreferences: النص بقى ٢٫٢٦ مليون حرف،
  /// وقراءة XML بخمسة ميجا مع بداية التطبيق تُبطئ الفتح. المفتاح يحمل
  /// الميتاداتا فقط (sha256/grid72/kind/matchMSE/status).
  /// <docs>/asfar_quote_texts.json = {"v":1,"at":…,"items":{"<imageId>":"النص"}}
  static const quoteTextsFileName = 'asfar_quote_texts.json';

  /// علامة الترحيل مرة واحدة: نصوص كانت في السجل ← الملف.
  static const _textsMovedKey = 'asfar_quote_texts_moved_v1';
  static Map<String, String>? _textsMem;
  static bool _textsChecked = false;

  /// أفضل مرشح يجب أن يكون أقل من (تاني أفضل مرشح ÷ ده) — يمنع الالتباس بين
  /// صفحات كتب متشابهة. النسبة ٢ = «أقل من النص».
  static const double quoteMatchRatio = 2;
  static const _stampKey = 'asfar_texts_synced_at_v1';

  static Future<Directory> _dir() async {
    final d = await getApplicationSupportDirectory();
    final dir = Directory('${d.path}/packs');
    await dir.create(recursive: true);
    return dir;
  }

  static Future<File> _cacheFile(String name) async => File('${(await _dir()).path}/$name');

  static Future<String?> _cached(String name) async {
    try {
      final f = await _cacheFile(name);
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  static Future<void> _putCache(String name, String raw) async {
    try {
      await (await _cacheFile(name)).writeAsString(raw, flush: true);
    } catch (e) {
      quietCatch(e);
    }
  }

  /// تحديث النصوص من المصدر: ينزل الملفين، يكتب الكاش، ويدمج فيديوهات في
  /// مفتاحها المحلي ويطبق نصوص الاقتباسات على سجلات الصور.
  /// [force] يتجاوز مهلة اليوم الواحد.
  static Future<bool> refresh({bool force = false}) async {
    final p = await SharedPreferences.getInstance();
    final last = p.getInt(_stampKey) ?? 0;
    if (!force && DateTime.now().millisecondsSinceEpoch - last < const Duration(hours: 24).inMilliseconds) return false;
    var got = false;
    final q = await source.quotesJson();
    if (q != null && q.trim().isNotEmpty) {
      await _putCache('quotes-text.json', q);
      got = true;
    }
    final v = await source.videosJson();
    if (v != null && v.trim().isNotEmpty) {
      await _putCache('video-texts.json', v);
      got = true;
    }
    if (got) {
      await mergeVideosFromServer();
      await applyQuoteTexts();
      await p.setInt(_stampKey, DateTime.now().millisecondsSinceEpoch);
    }
    return got;
  }

  /// خريطة videoId → VideoText من المفتاح المحلي (بعد آخر دمج).
  static Future<Map<String, VideoText>> videoTexts() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(videoKey);
    final out = <String, VideoText>{};
    if (raw == null) return out;
    try {
      final j = jsonDecode(raw);
      for (final it in (j is Map ? (j['items'] as List? ?? const []) : const [])) {
        if (it is! Map) continue;
        final id = '${it['videoId'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        final vt = VideoText.parse(id, it);
        if (vt != null) out[id] = vt;
      }
    } catch (e) {
      quietCatch(e);
    }
    return out;
  }

  static Future<void> saveVideoText(VideoText vt) async {
    final all = await videoTexts();
    all[vt.videoId] = vt;
    await _writeVideos(all);
  }

  static Future<void> _writeVideos(Map<String, VideoText> all) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(videoKey, jsonEncode({'items': [for (final v in all.values) v.toJson()]}));
  }

  /// دمج video-texts.json في المفتاح المحلي (الأحدث بـ at يفوز).
  static Future<void> mergeVideosFromServer() async {
    final raw = await _cached('video-texts.json');
    if (raw == null) return;
    Map<String, dynamic> doc;
    try {
      final j = jsonDecode(raw);
      doc = j is Map ? Map<String, dynamic>.from(j) : {};
    } catch (e) {
      quietCatch(e);
      return;
    }
    // الصيغة: {videoId: {…}} أو {items:[{videoId,…}]}
    final incoming = <String, VideoText>{};
    final items = doc['items'];
    if (items is List) {
      for (final it in items) {
        if (it is! Map) continue;
        final id = '${it['videoId'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        final vt = VideoText.parse(id, it);
        if (vt != null) incoming[id] = vt;
      }
    } else {
      doc.forEach((k, v) {
        final vt = VideoText.parse(k, v);
        if (vt != null) incoming[k] = vt;
      });
    }
    if (incoming.isEmpty) return;
    final local = await videoTexts();
    incoming.forEach((id, vt) {
      final old = local[id];
      if (old == null || vt.at >= old.at) local[id] = vt;
    });
    await _writeVideos(local);
  }

  /// يطبّق نصوص الاقتباسات على الصور المحلية:
  /// ١) **sha256** — تطابق تام فينتهي الأمر.
  /// ٢) **شبكة ٩×٨ (٧٢ قيمة) وMSE** — تُقارن شبكة الصورة المحلية بشبكات الملف
  ///    المنشور، وتُقبل المطابقة لو MSE تحت [maxMse] وبلا التباس (chooseMatchMse).
  /// مع النص يُخزَّن `kind` (نوع الصورة) ويؤثر في البحث وحده.
  ///
  /// **الذاكرة:** فك الصور يحتاج `dart:ui` فمكانه الخيط الرئيسي، ويجري على دفعات
  /// ([maxHashPerRun] صورة). أما الملف المنشور (خمسة ميجا) فقراءته وفكّه
  /// ومقارنة ٧٢ قيمة لكل صورة تجري كلها في isolate عامل، ولا يعود منه إلا قائمة
  /// صغيرة بالنتائج — فحجم الملف لا يزيد ذاكرة التطبيق المقيمة.
  static Future<int> applyQuoteTexts({int maxHashPerRun = 10, double maxMse = quoteMatchMaxMse}) async {
    await migrateQuoteTextsToFile();
    final q = await LibraryStore.readQuotes();
    final images = q['images'] as List;
    var changed = false, hashed = 0;

    // ١) الهاش والشبكة الناقصان.
    for (final img in images) {
      if (img is! Map) continue;
      final id = '${img['id'] ?? ''}';
      if (id.isEmpty) continue;
      final needSha = '${img['sha256'] ?? ''}'.trim().isEmpty;
      final needGrid = (img['grid72'] is! List) || (img['grid72'] as List).length < 72;
      if (!needSha && !needGrid) continue;
      if (hashed >= maxHashPerRun) break;
      if (needSha) {
        final h = await _hashBlob('img', id);
        img['sha256'] = h.isEmpty ? '-' : h; // '-' = حُسب وفشل، فلا يُعاد كل تحديث
        changed = true;
      }
      if (needGrid) {
        final g = await _grid72Blob('img', id);
        if (g.length == 72) {
          img['grid72'] = [for (final v in g) double.parse(v.toStringAsFixed(1))];
        } else {
          img['grid72'] = '-';
        }
        changed = true;
      }
      hashed++;
    }
    if (changed) await LibraryStore.writeQuotes(q);

    // ٢) المطابقة في isolate: لا يصل النص الخام ولا الشجرة المفكوكة إلى الواجهة.
    final probe = <Map<String, Object?>>[];
    for (var i = 0; i < images.length; i++) {
      final img = images[i];
      if (img is! Map) continue;
      final g = img['grid72'];
      probe.add({
        'i': i,
        'sha': '${img['sha256'] ?? ''}'.trim().toLowerCase(),
        'grid': g is List && g.length >= 72 ? [for (final v in g.take(72)) _num(v)] : const <double>[],
      });
    }
    if (probe.isEmpty) return 0;
    final cachePath = (await _cacheFile('quotes-text.json')).path;
    final hits = await Isolate.run(() => _matchQuotesFile(cachePath, probe, maxMse));
    if (hits.isEmpty) return 0;

    // ٣) الإسناد: الأقرب أولًا، وصورة محلية واحدة لكل صورة منشورة.
    // النص يذهب للملف، والسجل يحمل الميتاداتا فقط.
    final texts = await _loadTexts();
    var textsChanged = false;
    final usedKeys = <String>{}, usedImgs = <int>{};
    var applied = 0;
    for (final h in hits) {
      final key = '${h['key']}';
      final idx = h['i'] as int;
      if (usedKeys.contains(key) || usedImgs.contains(idx)) continue;
      usedKeys.add(key);
      usedImgs.add(idx);
      final img = images[idx];
      if (img is! Map) continue;
      final id = '${img['id'] ?? ''}';
      if (id.isEmpty) continue;
      final mse = _num(h['mse']);
      final text = '${h['text'] ?? ''}'.trim();
      final status = '${h['status'] ?? ''}'.trim().isEmpty
          ? (text.isEmpty ? 'pending' : 'done')
          : '${h['status']}'.trim();
      final kind = quoteKindOf(h['kind']);
      final old = texts[id] ?? '';
      final same = old == text &&
          '${img['status'] ?? ''}' == status &&
          '${img['kind'] ?? ''}' == kind &&
          _num(img['matchMSE'] ?? 0) == mse &&
          !img.containsKey('text');
      if (same) continue;
      if (text.isEmpty) {
        if (texts.remove(id) != null) textsChanged = true;
      } else if (old != text) {
        texts[id] = text;
        textsChanged = true;
      }
      img.remove('text'); // مكان النص الملف
      img['status'] = status;
      img['kind'] = kind; // page/cover/manuscript/blank/photo — للبحث فقط
      img['matchMSE'] = mse; // -1 = تطابق sha256 تام
      applied++;
      changed = true;
    }
    if (textsChanged) await _saveTexts(texts);
    if (changed) await LibraryStore.writeQuotes(q);
    return applied;
  }

  static Future<File> _textsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$quoteTextsFileName');
  }

  /// نصوص الاقتباسات: imageId → النص. تُقرأ من الملف عند أول حاجة فقط،
  /// ولا تُمسّ ذاكرة SharedPreferences.
  static Future<Map<String, String>> _loadTexts({bool reload = false}) async {
    if (!reload && _textsMem != null) return _textsMem!;
    final out = <String, String>{};
    try {
      final f = await _textsFile();
      if (await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        final items = j is Map ? (j['items'] ?? j) : null;
        if (items is Map) {
          items.forEach((k, v) {
            if (v is String && v.trim().isNotEmpty) out['$k'] = v;
          });
        }
      }
    } catch (e) {
      quietCatch(e);
    }
    _textsMem = out;
    return out;
  }

  /// كتابة الملف ذرّيًا: ملف مؤقت ثم إعادة تسمية، فلا يبقى ملف نصف مكتوب.
  static Future<void> _saveTexts(Map<String, String> items) async {
    _textsMem = Map<String, String>.of(items);
    try {
      final f = await _textsFile();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode({
        'v': 1,
        'at': DateTime.now().toUtc().toIso8601String(),
        'items': items,
      }), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      quietCatch(e);
    }
  }

  /// يُسقط كاش النصوص (بعد استرجاع نسخة احتياطية مثلًا).
  static void forgetQuoteTextsCache() {
    _textsMem = null;
    _textsChecked = false;
  }

  /// ترحيل مرة واحدة: أي نص داخل سجلات `asfar_quotes_v1` يُنقل للملف ويُحذف
  /// من السجل. الميتاداتا تبقى في مكانها، فالسجل يبقى صغيرًا.
  static Future<int> migrateQuoteTextsToFile() async {
    if (_textsChecked) return 0;
    _textsChecked = true;
    final p = await SharedPreferences.getInstance();
    if ((p.getInt(_textsMovedKey) ?? 0) >= 1) return 0;
    final q = await LibraryStore.readQuotes();
    final items = await _loadTexts();
    var moved = 0, touched = false;
    for (final img in (q['images'] as List)) {
      if (img is! Map) continue;
      if (!img.containsKey('text')) continue;
      final id = '${img['id'] ?? ''}';
      final t = '${img['text'] ?? ''}'.trim();
      if (id.isNotEmpty && t.isNotEmpty && (items[id] ?? '').isEmpty) {
        items[id] = t;
        moved++;
      }
      img.remove('text');
      touched = true;
    }
    if (moved > 0) await _saveTexts(items);
    if (touched) await LibraryStore.writeQuotes(q);
    await p.setInt(_textsMovedKey, 1);
    return moved;
  }

  /// يقرأ ملف الاقتباسات ويفكّه في isolate عامل (يُنادى من Isolate.run فقط).
  static dynamic _decodeQuotesFile(String path) {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final raw = f.readAsStringSync();
      if (raw.trim().isEmpty) return null;
      return jsonDecode(raw);
    } catch (e) {
      return null;
    }
  }

  /// مطابقة كاملة داخل isolate عامل: تقرأ الملف المنشور، تفكّه، وتطابق كل صورة
  /// محلية — sha256 أولًا ثم MSE على الشبكة. يعيد قائمة صغيرة فقط: لكل مطابقة
  /// رقم الصورة ومفتاح العنصر وMSE والنص والحالة والنوع.
  static List<Map<String, Object?>> _matchQuotesFile(
      String path, List<Map<String, Object?>> probe, double maxMse) {
    final out = <Map<String, Object?>>[];
    final j = _decodeQuotesFile(path);
    if (j is! Map) return out;
    Map items = j;
    final inner = j['items'];
    if (inner is Map) items = inner;
    final entries = <String, Map>{};
    for (final e in items.entries) {
      final k = '${e.key}'.trim().toLowerCase();
      if (e.value is Map && k.isNotEmpty) entries[k] = e.value as Map;
    }
    if (entries.isEmpty) return out;
    final cand = <({double mse, int i, String key})>[];
    for (final p in probe) {
      final i = p['i'] as int;
      final sha = '${p['sha'] ?? ''}';
      if (_isSha(sha) && entries.containsKey(sha)) {
        cand.add((mse: -1, i: i, key: sha));
        continue;
      }
      final g = p['grid'];
      if (g is! List || g.length < 72) continue;
      final near = <({double mse, String key})>[];
      for (final e in entries.entries) {
        final pg = e.value['grid72'] ?? e.value['grid'];
        if (pg is! List || pg.length < 72) continue;
        final m = mse72(g, pg);
        if (m.isFinite && m <= maxMse) near.add((mse: m, key: e.key));
      }
      final pick = chooseMatchMse(near, maxMse: maxMse);
      if (pick != null) cand.add((mse: pick.mse, i: i, key: pick.key));
    }
    cand.sort((a, b) => a.mse != b.mse ? a.mse.compareTo(b.mse) : a.i.compareTo(b.i));
    for (final c in cand) {
      final v = entries[c.key]!;
      out.add({
        'i': c.i,
        'key': c.key,
        'mse': c.mse,
        'text': '${v['text'] ?? ''}',
        'status': '${v['status'] ?? ''}',
        'kind': '${v['kind'] ?? ''}',
      });
    }
    return out;
  }

  /// شبكة ٩×٨ (٧٢ قيمة) لأبعاد الصورة: متوسط المساحة بعد تحويل رمادي.
  /// هي أساس المطابقة الآن: تُقارن بـMSE بدل بصمة بتات، فلا يوجد أي اتفاق على
  /// ترتيب بتات. القيم تُقرّب لرقم عشري واحد عند التخزين.
  static Future<List<double>> _grid72Blob(String store, String id) async {
    try {
      final f = await LibraryStore.blobFile(store, id);
      if (!await f.exists()) return const [];
      final bytes = await f.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width, h = img.height;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      codec.dispose();
      if (data == null || w == 0 || h == 0) return const [];
      final px = data.buffer.asUint8List();
      double lum(int i) => 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];
      final out = List<double>.filled(72, 0);
      for (var gy = 0; gy < 8; gy++) {
        final y0 = gy * h / 8, y1 = (gy + 1) * h / 8;
        for (var gx = 0; gx < 9; gx++) {
          final x0 = gx * w / 9, x1 = (gx + 1) * w / 9;
          var sum = 0.0, area = 0.0;
          for (var y = y0.floor(); y < y1.ceil() && y < h; y++) {
            final wy = (y1 < y + 1 ? y1 : y + 1) - (y0 > y ? y0 : y);
            if (wy <= 0) continue;
            for (var x = x0.floor(); x < x1.ceil() && x < w; x++) {
              final wx = (x1 < x + 1 ? x1 : x + 1) - (x0 > x ? x0 : x);
              if (wx <= 0) continue;
              final a = wx * wy;
              sum += lum((y * w + x) * 4) * a;
              area += a;
            }
          }
          out[gy * 9 + gx] = area > 0 ? sum / area : 0;
        }
      }
      return out;
    } catch (e) {
      quietCatch(e);
      return const [];
    }
  }

  static bool _isSha(String s) => RegExp(r'^[0-9a-f]{64}$').hasMatch(s);

  /// sha256 لملف صورة محلي: في isolate منفصل (القراءة والهاش لا يحتاجان dart:ui).
  static Future<String> _hashBlob(String store, String id) async {
    try {
      final f = await LibraryStore.blobFile(store, id);
      if (!await f.exists()) return '';
      final bytes = await f.readAsBytes();
      return await Isolate.run(() => sha256.convert(bytes).toString());
    } catch (e) {
      quietCatch(e);
      return '';
    }
  }

  /// متوسط مربع الفرق بين شبكتين (٧٢ قيمة).
  static double mse72(List a, List b) {
    if (a.length < 72 || b.length < 72) return double.infinity;
    var s = 0.0;
    for (var i = 0; i < 72; i++) {
      final d = _num(a[i]) - _num(b[i]);
      s += d * d;
    }
    return s / 72;
  }

  static double _num(dynamic v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);

  /// قرار المطابقة بالشبكة (دالة نقية): أقل MSE، بشرط أن تكون تحت العتبة،
  /// وأن تكون أقل من نص تاني أفضل مرشح (وإلا لا ربط).
  static ({String key, double mse})? chooseMatchMse(List<({double mse, String key})> cands,
      {double maxMse = quoteMatchMaxMse, double ratio = quoteMatchRatio}) {
    if (cands.isEmpty) return null;
    final c = [...cands]..sort((a, b) => a.mse.compareTo(b.mse));
    final best = c.first.mse;
    if (best > maxMse) return null;
    // أفضل مرشح لازم يكون أقل من نص تاني أفضل مرشح، وإلا يبقى ملتبسًا.
    if (c.length > 1 && best >= c[1].mse / ratio) return null;
    return (key: c.first.key, mse: best);
  }

  /// شبكة صورة محلية واحدة (للتشخيص أو لبناء الملف من الجهاز).
  static Future<List<double>> quoteGrid72(String imageId) => _grid72Blob('img', imageId);

  /// dHash ٦٤ بت مطابق لحساب السيرفر: تصغير **بمتوسط المساحة** (box/area average)
  /// إلى ٩×٨ رمادي، ثم بت لكل زوج بكسلات متجاورين في الصف (يسار→يمين، أعلى→أسفل)،
  /// والبت الأقل دلالة أولًا. متوسط المساحة مهم: تصغير Skia الافتراضي يعطي بصمة
  /// مختلفة على الصور ذات الحواف الحادة.
  static Future<String> _dHashBlob(String store, String id) async {
    try {
      final f = await LibraryStore.blobFile(store, id);
      if (!await f.exists()) return '';
      final bytes = await f.readAsBytes();
      // نفكّ بالأبعاد الطبيعية (البصمة تُحسب من بكسلات الأصل كما في السيرفر)،
      // ونسقّط فقط الصور الضخمة جدًا (>١٢ ميجابكسل) حماية للذاكرة.
      final probe = await ui.instantiateImageCodec(bytes);
      final pf = await probe.getNextFrame();
      final w0 = pf.image.width, h0 = pf.image.height;
      pf.image.dispose();
      probe.dispose();
      final px0 = w0 * h0;
      final cap = px0 > 12000000 ? 12000000 / px0 : 1.0;
      final codec = cap < 1.0
          ? await ui.instantiateImageCodec(bytes, targetWidth: (w0 * cap).round(), targetHeight: (h0 * cap).round())
          : await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final img = frame.image;
      final w = img.width, h = img.height;
      final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      img.dispose();
      codec.dispose();
      if (data == null || w == 0 || h == 0) return '';
      final px = data.buffer.asUint8List();
      double lum(int i) => 0.299 * px[i] + 0.587 * px[i + 1] + 0.114 * px[i + 2];

      // متوسط المساحة: كل خلية ٩×٨ تغطي جزءًا من الصورة بأوزان كسرية عند الحدود.
      final grid = List<double>.filled(9 * 8, 0);
      for (var gy = 0; gy < 8; gy++) {
        final y0 = gy * h / 8, y1 = (gy + 1) * h / 8;
        for (var gx = 0; gx < 9; gx++) {
          final x0 = gx * w / 9, x1 = (gx + 1) * w / 9;
          var sum = 0.0, area = 0.0;
          for (var y = y0.floor(); y < y1.ceil() && y < h; y++) {
            final wy = (y1 < y + 1 ? y1 : y + 1) - (y0 > y ? y0 : y);
            if (wy <= 0) continue;
            for (var x = x0.floor(); x < x1.ceil() && x < w; x++) {
              final wx = (x1 < x + 1 ? x1 : x + 1) - (x0 > x ? x0 : x);
              if (wx <= 0) continue;
              final a = wx * wy;
              sum += lum((y * w + x) * 4) * a;
              area += a;
            }
          }
          grid[gy * 9 + gx] = area > 0 ? sum / area : 0;
        }
      }
      var bits = 0, n = 0;
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 8; x++) {
          if (grid[y * 9 + x] > grid[y * 9 + x + 1]) bits |= 1 << n;
          n++;
        }
      }
      // Dart int موقّع ٦٤ بت، فالبت الأعلى يجعل الرقم سالبًا؛ نطبع نصفين منفصلين.
      final hi = (bits >> 32) & 0xFFFFFFFF;
      final lo = bits & 0xFFFFFFFF;
      return hi.toRadixString(16).padLeft(8, '0') + lo.toRadixString(16).padLeft(8, '0');
    } catch (e) {
      quietCatch(e);
      return '';
    }
  }

  /// dHash صورة محلية واحدة (للتشخيص أو لبناء الملف من الجهاز).
  static Future<String> quoteDHash(String imageId) => _dHashBlob('img', imageId);

  /// هاش صورة واحدة (للتشخيص أو لبناء ملف السيرفر من الجهاز).
  static Future<String> quoteSha256(String imageId) => _hashBlob('img', imageId);

  /// تشخيص للمقارنة السريعة مع الهاشات المنشورة: هاش أول [n] صور محلية مع
  /// أسمائها وأحجامها. لا واجهة جديدة — تُنادى من شاشة التشخيص/النسخة.
  static Future<List<({String id, String name, int bytes, String sha256, List<double> grid72})>> diagnosticQuoteHashes({int n = 3}) async {
    final q = await LibraryStore.readQuotes();
    final out = <({String id, String name, int bytes, String sha256, List<double> grid72})>[];
    for (final img in (q['images'] as List)) {
      if (out.length >= n) break;
      if (img is! Map) continue;
      final id = '${img['id'] ?? ''}';
      if (id.isEmpty) continue;
      final f = await LibraryStore.blobFile('img', id);
      if (!await f.exists()) continue;
      final bytes = await f.length();
      out.add((id: id, name: '${img['name'] ?? ''}', bytes: bytes, sha256: await _hashBlob('img', id), grid72: await _grid72Blob('img', id)));
    }
    return out;
  }

  /// كتابة نص اقتباس محليًا (اختياري: للصورة التي وُلد لها نص على الجهاز أو من ردّ الخدمة).
  static Future<void> setQuoteText(String imageId, String text, {String status = 'done'}) async {
    await migrateQuoteTextsToFile();
    final texts = await _loadTexts();
    final t = text.trim();
    if (t.isEmpty) {
      texts.remove(imageId);
    } else {
      texts[imageId] = t;
    }
    await _saveTexts(texts);
    final q = await LibraryStore.readQuotes();
    for (final img in (q['images'] as List)) {
      if (img is! Map || '${img['id'] ?? ''}' != imageId) continue;
      img.remove('text');
      img['status'] = status;
      await LibraryStore.writeQuotes(q);
      return;
    }
  }

  /// جلب ترجمة فيديو واحد الآن (لينك أضافه المستخدم للتوّ). لا يعطّل الواجهة.
  static Future<String> fetchVideoTextNow(String url, {http.Client? client}) async {
    final vid = LibraryStore.ytId(url);
    if (vid.isEmpty) return 'skip';
    final r = await YtCaptions.fetch(vid, c: client);
    await _storeCaption(vid, url, r);
    return r.status;
  }

  static bool _fetchingVideos = false;

  /// دفعة صغيرة في الخلفية للفيديوهات القديمة التي لا نص لها: حتى [batch]
  /// فيديو في التشغيل، ولا إعادة محاولة قبل [retryAfter]، ومهلة بين الطلبات.
  static Future<int> fetchVideoTexts({
    int batch = 3,
    Duration retryAfter = const Duration(days: 7),
    http.Client? client,
    Duration gap = const Duration(milliseconds: 600),
  }) async {
    if (_fetchingVideos) return 0;
    _fetchingVideos = true;
    try {
      final vids = await LibraryStore.readVideos();
      final texts = await videoTexts();
      final now = DateTime.now().millisecondsSinceEpoch;
      final todo = <({String id, String url})>[];
      for (final it in (vids['items'] as List)) {
        if (it is! Map) continue;
        final url = '${it['url'] ?? ''}';
        final vid = LibraryStore.ytId(url);
        if (vid.isEmpty) continue;
        final t = texts[vid];
        if (t != null) {
          if (t.status == YtCaptions.stDone && t.plain.isNotEmpty) continue;
          if (t.fetchedAt > 0 && now - t.fetchedAt < retryAfter.inMilliseconds) continue;
        }
        if (todo.any((x) => x.id == vid)) continue;
        todo.add((id: vid, url: url));
      }
      var n = 0;
      for (final v in todo.take(batch)) {
        final r = await YtCaptions.fetch(v.id, c: client);
        await _storeCaption(v.id, v.url, r);
        n++;
        if (n < batch && gap > Duration.zero) await Future<void>.delayed(gap);
      }
      return n;
    } finally {
      _fetchingVideos = false;
    }
  }

  /// يخزّن نتيجة محاولة: النص عند النجاح، والحالة ووقت المحاولة دائمًا.
  static Future<void> _storeCaption(String videoId, String url, YtResult r) async {
    final all = await videoTexts();
    final old = all[videoId];
    final now = DateTime.now().millisecondsSinceEpoch;
    all[videoId] = VideoText(
      videoId: videoId,
      url: url.isNotEmpty ? url : (old?.url ?? ''),
      title: old?.title ?? '',
      lang: r.lang.isNotEmpty ? r.lang : (old?.lang ?? 'ar'),
      segments: r.segments.isNotEmpty ? r.segments : (old?.segments ?? const []),
      status: r.status,
      source: r.source.isNotEmpty ? r.source : (old?.source ?? ''),
      fetchedAt: now,
      at: now,
    );
    await _writeVideos(all);
  }

  /// إحصاء نصوص الفيديوهات.
  static Future<({int done, int none, int blocked, int failed, int pending})> videoTextStats() async {
    final texts = await videoTexts();
    var done = 0, none = 0, blocked = 0, failed = 0, pending = 0;
    for (final t in texts.values) {
      switch (t.status) {
        case YtCaptions.stDone:
          done++;
        case YtCaptions.stNone:
          none++;
        case YtCaptions.stBlocked:
          blocked++;
        case YtCaptions.stFailed:
          failed++;
        default:
          pending++;
      }
    }
    return (done: done, none: none, blocked: blocked, failed: failed, pending: pending);
  }

  /// خريطة imageId → QuoteText: النص من الملف، والحالة من السجل.
  static Future<Map<String, QuoteText>> quoteTexts() async {
    await migrateQuoteTextsToFile();
    final q = await LibraryStore.readQuotes();
    final texts = await _loadTexts();
    final out = <String, QuoteText>{};
    for (final img in (q['images'] as List)) {
      if (img is! Map) continue;
      final id = '${img['id'] ?? ''}';
      if (id.isEmpty) continue;
      final text = (texts[id] ?? '').trim();
      final status = '${img['status'] ?? ''}'.trim();
      if (text.isEmpty && status.isEmpty) continue;
      out[id] = QuoteText(imageId: id, text: text, status: status.isEmpty ? (text.isEmpty ? 'pending' : 'done') : status);
    }
    return out;
  }
}
