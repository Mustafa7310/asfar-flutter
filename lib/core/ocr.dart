import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../data/waraqa.dart';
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

}
