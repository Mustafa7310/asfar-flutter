import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/material.dart' show TextStyle;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/waraqa.dart';
import 'log.dart';

/// نمط قراءة النص المستخرج بالـOCR: خط نسخ عربي واضح بلا زخرفة، وحجم وتباعد
/// أسطر مريحان للعين. الخط هو Noto Naskh Arabic المضمَّن في الحزمة
/// (assets/fonts/NotoNaskhArabic.ttf، عائلة AsfarNaskh) فلا يختلف الشكل بين
/// الأجهزة، ولا يُستخدم خط التطبيق الزخرفي (المسيري) لنصّ مقروء.
const ocrReadStyle = TextStyle(fontFamily: 'AsfarNaskh', fontSize: 17, height: 2.05, letterSpacing: 0, wordSpacing: 0.4);

/// يشارك سجل محرك القراءة كملف نصّي عبر شيت المشاركة، فيرسله المستخدم
/// بضغطة واحدة بدل أن يبحث عن الملف في مجلدات التطبيق.
Future<void> shareOcrLog() async {
  final f = await WaraqaLog.file();
  await Share.shareXFiles([XFile(f.path, name: 'waraqa_log.txt')], subject: 'سجل OCR');
}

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
  /// القراءة نفسها تجري في isolate عامل: استدعاء ONNX الأصلي يحجب الخيط الذي
  /// يعمل فيه، وكان يعمل في الخيط الرئيسي فتتجمّد الواجهة («أسفار لا يستجيب»).
  static Future<String> pageLocal(Uint8List png) async {
    if (!await localReady()) {
      throw const OcrFailure('محرّك قراءة النصوص الممسوحة غير مثبّت. ثبّته من التنزيلات ← الإضافات.');
    }
    final text = (await OcrWorker.instance.pageText(png)).trim();
    if (text.isEmpty) throw const OcrFailure('لم يُقرأ نص في هذه الصفحة. جرّب صفحة أوضح أو صورة أكبر.');
    return text;
  }

  OcrEngine._();

}

/// عامل قراءة الصفحات في isolate مستقل: يفتح محركه مرة واحدة (في خيطه هو،
/// فالمحرك لا يُشارك بين خيوط)، ويخدم الصفحات واحدة بعد أخرى. خطأ صفحة واحدة
/// لا يُسقط العامل ولا يمنع الصفحة التالية، وكل خطأ يصل رسالةً عربية جاهزة.
class OcrWorker {
  OcrWorker._();
  static final OcrWorker instance = OcrWorker._();

  SendPort? _to;
  final _pending = <int, Completer<String>>{};
  int _seq = 0;
  Future<void>? _starting;

  Future<void> _ensure() {
    final started = _starting;
    if (started != null) return started;
    return _starting = _start();
  }

  Future<void> _start() async {
    String dir;
    try {
      dir = (await WaraqaInstall.modelDir()).path;
    } catch (e) {
      throw const OcrFailure('تعذر الوصول إلى مجلد نماذج القراءة على الجهاز.');
    }
    final rp = ReceivePort();
    final ready = Completer<SendPort>();
    await Isolate.spawn(_workerMain, <Object>[rp.sendPort, dir], debugName: 'ocr');
    rp.listen((m) {
      if (m is SendPort) {
        if (!ready.isCompleted) ready.complete(m);
        return;
      }
      if (m is! List || m.length != 3) return;
      final c = _pending.remove(m[0] as int);
      if (c == null) return;
      final err = m[1] as String?;
      if (err != null) {
        c.completeError(OcrFailure(err));
      } else {
        c.complete('${m[2] ?? ''}');
      }
    });
    _to = await ready.future.timeout(const Duration(seconds: 30),
        onTimeout: () => throw const OcrFailure('تعذر تشغيل محرّك القراءة. أعد المحاولة أو أعد تثبيت الإضافة.'));
  }

  Future<String> pageText(Uint8List png) async {
    await _ensure();
    final id = ++_seq;
    final c = Completer<String>();
    _pending[id] = c;
    _to!.send(<Object>[id, png]);
    try {
      return await c.future.timeout(const Duration(seconds: 120));
    } on TimeoutException {
      _pending.remove(id);
      throw const OcrFailure('تأخرت قراءة هذه الصفحة. جرّب صفحة أصغر أو أعد المحاولة.');
    }
  }

  static Future<void> _workerMain(List<Object> args) async {
    final out = args[0] as SendPort;
    final dir = args[1] as String;
    final back = ReceivePort();
    out.send(back.sendPort);
    WaraqaEngine? engine;
    String openError = 'تعذر فتح محرّك القراءة. أعد تثبيت الإضافة من التنزيلات.';
    try {
      engine = await WaraqaEngine.openFrom(dir);
    } catch (e) {
      openError = e is WaraqaError ? e.message : openError;
    }
    await for (final m in back) {
      if (m is! List || m.length != 2) continue;
      final id = m[0] as int;
      final png = m[1] as Uint8List;
      final e = engine;
      if (e == null) {
        out.send(<Object?>[id, openError, null]);
        continue;
      }
      try {
        out.send(<Object?>[id, null, e.pageText(png)]);
      } catch (err) {
        // صفحة واحدة فشلت: تُبلَّغ وحدها ويبقى العامل جاهزًا للتي بعدها.
        out.send(<Object?>[id, err is WaraqaError ? err.message : 'تعذر قراءة هذه الصفحة. جرّب صفحة أوضح.', null]);
      }
    }
  }
}
