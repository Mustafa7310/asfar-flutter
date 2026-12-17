import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../data/pack_schema.dart';
import '../data/waraqa.dart';
import '../data/packs.dart';
import '../screens/abd.dart';
import 'log.dart';

/// خطأ في قراءة نص صفحة ممسوحة، برسالة عربية جاهزة للعرض.
class OcrFailure implements Exception {
  final String message;
  const OcrFailure(this.message);
  @override
  String toString() => message;
}

/// نص الصفحات المستخرج بالـOCR لكل كتاب، في ملف مستقل بجانب علامات الكتاب،
/// فلا يُعاد الطلب مرة أخرى لنفس الصفحة، ويُقرأ بلا إنترنت بعدها.
class OcrStore {
  OcrStore(this.bookId);

  final String bookId;
  final pages = <int, String>{};
  File? _f;
  bool _loaded = false;

  Future<File> _file() async {
    if (_f != null) return _f!;
    final d = await getApplicationDocumentsDirectory();
    return _f = File('${d.path}/asfar_ocr_${bookId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')}.json');
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (!f.existsSync()) return;
      final j = jsonDecode(await f.readAsString());
      if (j is Map) {
        j.forEach((k, v) {
          final p = int.tryParse('$k');
          final t = '$v'.trim();
          if (p != null && t.isNotEmpty) pages[p] = t;
        });
      }
    } catch (e) { quietCatch(e); }
  }

  String? operator [](int page) {
    final t = pages[page];
    return (t == null || t.isEmpty) ? null : t;
  }

  Future<void> put(int page, String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    pages[page] = t;
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({for (final e in pages.entries) '${e.key}': e.value}));
    } catch (e) { quietCatch(e); }
  }

  Future<void> remove(int page) async {
    if (pages.remove(page) == null) return;
    try {
      final f = await _file();
      await f.writeAsString(jsonEncode({for (final e in pages.entries) '${e.key}': e.value}));
    } catch (e) { quietCatch(e); }
  }
}

/// محرّك قراءة الصفحات الممسوحة: يرسل صورة الصفحة إلى النموذج الذي اختاره
/// المستخدم في إعدادات العبد العبراني (لازم يقبل الصور)، بتعليمات حزمة OCR
/// المثبتة من الإضافات. الصفحة وحدها هي ما يخرج من الجهاز، والنص يرجع ويُحفظ محليًا.
class OcrEngine {
  /// هل محرك «ورقة» المحلي مثبت؟ إن كان فالنص يُقرأ على الجهاز بلا نموذج ولا مفتاح.
  static Future<bool> localReady() async {
    try {
      return await WaraqaInstall.isInstalled();
    } catch (_) {
      return false;
    }
  }

  /// نص الصفحة بمحرك ورقة المحلي (أوفلاين، بلا مفتاح ولا كوتا).
  static Future<String> pageLocal(Uint8List png) async {
    final engine = await WaraqaEngine.open();
    final text = engine.pageText(png).trim();
    if (text.isEmpty) throw const OcrFailure('لم يُقرأ نص في هذه الصفحة. جرّب صفحة أوضح أو صورة أكبر.');
    return text;
  }

  OcrEngine._();

  static const askText =
      'استخرج كل نص هذه الصفحة كما هو وبالترتيب، سطرًا بعد سطر، بلا شرح ولا تعليق ولا ترجمة. '
      'حافظ على علامات الترقيم والأرقام. وإن لم يكن في الصفحة نص فاكتب كلمة واحدة: لا نص.';

  /// هل المحرّك جاهز؟ (حزمة مثبتة + نموذج يقبل الصور)
  static Future<String?> ready() async {
    if (!PackStore.instance.hasOcr) return 'ثبّت «قارئ النصوص الممسوحة» من الإضافات أولًا.';
    final cfg = await AbdConfig.load();
    final err = AbdClient.configError(cfg);
    if (err != null) return 'افتح إعدادات العبد العبراني وأضف نموذجًا يقبل الصور (مثل Gemini بمفتاحه المجاني).';
    if (AbdClient.isFreeEndpoint(cfg.endpoint)) return '«العبد الافتراضي» المجاني لا يقبل الصور؛ أضف نموذجًا يقبل الصور من إعدادات العبد العبراني.';
    return null;
  }

  /// يقرأ نص صفحة من صورتها. يرمي [OcrFailure] برسالة عربية عند التعذر.
  static Future<String> page(Uint8List png, {required AbdPack pack}) async {
    final block = await ready();
    if (block != null) throw OcrFailure(block);
    final cfg = await AbdConfig.load();
    final String out;
    try {
      out = await AbdClient.complete(
        cfg,
        pack.instructions,
        [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': askText},
              {
                'type': 'image_url',
                'image_url': {'url': 'data:image/png;base64,${base64Encode(png)}'},
              },
            ],
          },
        ],
        temperature: 0,
        maxTokens: 6000,
      );
    } catch (e) {
      throw OcrFailure('تعذر الاتصال بالنموذج: $e');
    }
    final t = out.trim();
    if (t.isEmpty) throw const OcrFailure('النموذج رجع نصًا فاضيًا.');
    if (t.replaceAll(RegExp(r'[\s.،]'), '') == 'لانص') {
      throw const OcrFailure('لم يُعثر على نص في هذه الصفحة.');
    }
    return t;
  }
}
