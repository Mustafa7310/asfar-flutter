import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;
import 'package:koni_archive/koni_archive.dart';
import 'package:path_provider/path_provider.dart';

import '../core/log.dart';
import '../core/num_safe.dart';

/// سجل خطوات محرك ورقة: كل خطوة تُكتب في ملف صغير داخل مجلد التطبيق، فيمكن
/// معرفة أين توقف المحرك على جهاز المستخدم بدل تخمين سبب الإغلاق.
class WaraqaLog {
  static final _lines = <String>[];
  static List<String> get lines => List.unmodifiable(_lines);

  static Future<File> _file() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/waraqa_log.txt');
  }

  static Future<void> add(String step) async {
    final line = '${DateTime.now().toIso8601String()}  $step';
    _lines.add(line);
    if (_lines.length > 200) _lines.removeAt(0);
    try {
      final f = await _file();
      await f.writeAsString('${_lines.join('\n')}\n', flush: true);
    } catch (e) {
      quietCatch(e);
    }
  }

  /// ملف السجل نفسه (نص عادي) للمشاركة.
  static Future<File> file() => _file();

  static Future<String> read() async {
    try {
      final f = await _file();
      return await f.exists() ? await f.readAsString() : '';
    } catch (_) {
      return '';
    }
  }
}

/// سطر أعاده المحرك: مربّعه في الصورة (بالبكسل) وثقته ونصه.
class WaraqaLine {
  final double x0, y0, x1, y1, conf, pageWidth, pageHeight;
  final String text;
  const WaraqaLine(this.x0, this.y0, this.x1, this.y1, this.conf, this.text, this.pageWidth, this.pageHeight);
}

/// خطأ في محرك «ورقة» المحلي، برسالة عربية جاهزة للعرض.
class WaraqaError implements Exception {
  final String message;
  const WaraqaError(this.message);
  @override
  String toString() => message;
}

/// تنزيل ملف مع التحقق من الحجم والبصمة، فلا يُقبل ملف ناقص أو مبدَّل.
/// [onProgress] يبلّغ بما نُزّل من بايتات هذا الملف، فتُعرض النسبة في بطاقة الإضافة.
Future<void> _fetch(String url, File to, int bytes, String sha, {void Function(int got)? onProgress}) async {
  final client = http.Client();
  try {
    final req = http.Request('GET', Uri.parse(url));
    final res = await client.send(req).timeout(const Duration(minutes: 10));
    if (res.statusCode != 200) throw WaraqaError('تعذر التنزيل (${res.statusCode}) من $url');
    final sink = BytesBuilder(copy: false);
    var got = 0;
    await for (final chunk in res.stream.timeout(const Duration(minutes: 5))) {
      sink.add(chunk);
      got += chunk.length;
      onProgress?.call(got);
    }
    final data = sink.takeBytes();
    if (data.length != bytes) throw WaraqaError('الملف ناقص: ${data.length} بدل $bytes بايت.');
    if (sha256.convert(data).toString() != sha) throw WaraqaError('بصمة الملف لا تطابق المثبت.');
    await to.parent.create(recursive: true);
    await to.writeAsBytes(data, flush: true);
  } finally {
    client.close();
  }
}

/// تثبيت محرك ورقة: نموذجا القراءة والكشف، ومكتبة onnxruntime لأندرويد.
///
/// كلها تُنزَّل مع الإضافة لا مع التطبيق: ١٤٫٤ + ٤٫٨ ميجا للنماذج، ومكتبة
/// التشغيل من حزمة أونكس الرسمية على Maven. وبعد التثبيت يعمل بلا اتصال.
class WaraqaInstall {
  static const v1Int8 = (
    name: 'v1-int8.onnx',
    bytes: 14430201,
    sha: '37acb6288f5d557b0dbf16cbd864baa7aedd6cd10e630fbf8f4f2b5ce5b9f8a6',
    url: 'https://huggingface.co/ieasybooks-org/waraqa/resolve/v1/models/v1-int8.onnx',
  );
  static const lines = (
    name: 'lines.onnx',
    bytes: 4826590,
    sha: '6e58ad7b36ebe196f8dfabc26bb5a47e2dde247d8aba0c084149a00ef67af85e',
    url: 'https://huggingface.co/ieasybooks-org/waraqa/resolve/v1/book/lines.onnx',
  );
  // ملاحظة توزيع (قيد معروف، لا يُغيَّر هنا):
  // هذه الإضافة تُنزّل ملفًا أصليًا قابلًا للتنفيذ (libonnxruntime.so) من إصدار
  // waraqa-ort-v1 في مستودع GitHub، لا بيانات فقط. هذا مقبول لتوزيع APK مباشر،
  // لكن سياسة Google Play تمنع في حالات كثيرة تنزيل كود قابل للتنفيذ عن بُعد.
  // لو نُشر التطبيق على Play فالطريق: dynamic feature module يحمل المكتبة مع
  // الحزمة، أو تضمين محرك ورقة كاملًا داخل الحزمة. لا يُغيّر شيء من ذلك في هذه الجولة.
  /// مكتبة التشغيل لأندرويد، مقتطعة من حزمة أونكس الرسمية على Maven ونشرت
  /// كأصل مستقل: يُنزَّل منها ما يخص معمارية الجهاز فقط (٣٤٫٢ بدل ٥٥ ميجا).
  static const runtimeBase =
      'https://github.com/Mustafa7310/asfar-flutter/releases/download/waraqa-ort-v1/';
  static const runtimeFiles = <String, ({String name, int bytes, String sha})>{
    'arm64-v8a': (
      name: 'libonnxruntime-arm64-v8a.so',
      bytes: 34208680,
      sha: '46e0c16cd515c62a1dd6c5994448b5413705478354bc20a756a5a82634c3ca03',
    ),
    'x86_64': (
      name: 'libonnxruntime-x86_64.so',
      bytes: 40827944,
      sha: 'cfd9ede9b5a168750af260027a4dd012345bb407933156b9d4738c62d3454607',
    ),
  };
  static const ortVersion = '1.31.1';
  static const ortAar =
      'https://repo1.maven.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/1.31.1/onnxruntime-android-1.31.1.aar';

  static Future<Directory> root() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/waraqa');

  static Future<Directory> modelDir() async => Directory('${(await root()).path}/v1-int8');

  /// مجلد المكتبة داخل حزمة أونكس بحسب معمارية الجهاز الحالي.
  static String abiFolder() {
    switch (Abi.current()) {
      case Abi.androidArm64:
        return 'arm64-v8a';
      case Abi.androidX64:
        return 'x86_64';
      case Abi.androidArm:
        return 'armeabi-v7a';
      case Abi.androidIA32:
        return 'x86';
      default:
        return 'arm64-v8a';
    }
  }

  /// اسم مكتبة التشغيل كما تُحمَّل من داخل الحزمة (jniLibs). أندرويد ١٠ فما فوق
  /// يمنع تحميل مكتبة أصلية من مجلد بيانات قابل للكتابة، فالمكتبة تُضمَّن في
  /// الـAPK ويُطلب تحميلها بالاسم فيجدها المُحمِّل في مجلد مكتبات التطبيق.
  static const ortSoname = 'libonnxruntime.so';

  /// هل مكتبة التشغيل محمّلة فعلًا من داخل الحزمة؟
  static Future<bool> runtimeLoads() async {
    try {
      DynamicLibrary.open(ortSoname);
      return true;
    } catch (e) {
      await WaraqaLog.add('فشل تحميل $ortSoname من الحزمة: $e');
      return false;
    }
  }

  static Future<bool> isInstalled() async {
    final d = await modelDir();
    final a = File('${d.path}/${v1Int8.name}');
    final b = File('${d.path}/${lines.name}');
    if (!await a.exists() || !await b.exists()) {
      await WaraqaLog.add('النماذج غير موجودة في ${d.path}');
      return false;
    }
    if (await a.length() != v1Int8.bytes || await b.length() != lines.bytes) {
      await WaraqaLog.add('حجم النماذج لا يطابق المثبت');
      return false;
    }
    if (!await runtimeLoads()) return false;
    return true;
  }

  /// ينزّل كل ما يحتاجه المحرك. `onStage` نص المرحلة للعرض في الواجهة.
  static Future<void> install({void Function(String stage)? onStage, void Function(double fraction)? onProgress}) async {
    final d = await modelDir();
    await d.create(recursive: true);
    final total = v1Int8.bytes + lines.bytes;
    onStage?.call('تنزيل قارئ الأسطر (١٤ م.ب)…');
    await _fetch(v1Int8.url, File('${d.path}/${v1Int8.name}'), v1Int8.bytes, v1Int8.sha,
        onProgress: (got) => onProgress?.call(got / total));
    onStage?.call('تنزيل كاشف السطور (٤٫٨ م.ب)…');
    await _fetch(lines.url, File('${d.path}/${lines.name}'), lines.bytes, lines.sha,
        onProgress: (got) => onProgress?.call((v1Int8.bytes + got) / total));
    await WaraqaLog.add('نُزّلت النماذج وتحققت بصماتها');
    if (!await runtimeLoads()) {
      throw const WaraqaError('مكتبة التشغيل غير موجودة في هذه النسخة من التطبيق. حدّث التطبيق ثم أعد المحاولة.');
    }
    onStage?.call('تم تثبيت محرك ورقة.');
  }

  static Future<void> remove() async {
    try {
      final r = await root();
      if (await r.exists()) await r.delete(recursive: true);
    } catch (e) {
      quietCatch(e);
    }
  }
}

/// محرك ورقة المحلي: صفحة ممسوحة ← نص عربي، بلا اتصال وبلا مفتاح.
class WaraqaEngine {
  WaraqaEngine._(this._handle, this._lib);

  final Pointer<Void> _handle;
  final DynamicLibrary _lib;
  static WaraqaEngine? _open;

  static WaraqaEngine? get current => _open;

  static Future<WaraqaEngine> open() async {
    if (_open != null) return _open!;
    await WaraqaLog.add('بدء فتح المحرك');
    if (!await WaraqaInstall.isInstalled()) {
      await WaraqaLog.add('المحرك غير مثبت');
      throw const WaraqaError('محرك ورقة غير مثبت. ثبّته من تبويب التنزيلات ← الإضافات.');
    }
    final dir = await WaraqaInstall.modelDir();
    return openFrom(dir.path);
  }

  /// فتح المحرك من مجلد نماذج معروف مسبقًا.
  /// يُستعمل من isolate العامل: مسارات path_provider لا تعمل في خيط خلفي،
  /// فيُحسب المجلد في الخيط الرئيسي ويُمرَّر نصًّا.
  static Future<WaraqaEngine> openFrom(String dirPath) async {
    if (_open != null) return _open!;
    await WaraqaLog.add('بدء فتح المحرك من $dirPath');
    final dir = Directory(dirPath);
    final DynamicLibrary dylib;
    try {
      dylib = DynamicLibrary.open('libwaraqa_ffi.so');
      await WaraqaLog.add('حُمّلت مكتبة ورقة');
    } catch (e) {
      await WaraqaLog.add('فشل تحميل libwaraqa_ffi.so: $e');
      throw WaraqaError('تعذر تحميل مكتبة ورقة: $e');
    }
    final openF = dylib.lookupFunction<Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Int32),
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, int)>('waraqa_open');
    final dirP = dir.path.toNativeUtf8();
    // لا مسار للمكتبة إطلاقًا (nullptr): المحرك يفتحها بالاسم وحده عبر dlopen،
    // فيجدها مُحمِّل أندرويد في مجلد مكتبات التطبيق داخل الحزمة. تمرير الاسم
    // "libonnxruntime.so" كمسار صريح كان المحرك يحوّله إلى مسار مطلق نسبةً
    // لمجلد العمل (وهو "/" في تطبيق أندرويد)، فيفشل:
    // «cannot resolve ONNX Runtime library libonnxruntime.so: No such file or directory».
    Pointer<Void> h;
    try {
      h = openF(dirP, nullptr, 1);
    } finally {
      malloc.free(dirP);
    }
    if (h == nullptr) {
      final msg = _lastError(dylib);
      await WaraqaLog.add('فشل waraqa_open: $msg');
      throw WaraqaError(msg);
    }
    await WaraqaLog.add('فُتح المحرك من ${dir.path}');
    return _open = WaraqaEngine._(h, dylib);
  }

  static String _lastError(DynamicLibrary lib) {
    try {
      final f = lib.lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>('waraqa_last_error');
      final p = f();
      if (p == nullptr) return 'خطأ غير معروف في محرك ورقة.';
      final s = p.toDartString();
      lib.lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>('waraqa_free_string')(p);
      return s;
    } catch (_) {
      return 'خطأ غير معروف في محرك ورقة.';
    }
  }

  /// نص الصفحة كاملًا من صورة PNG أو JPEG.
  String pageText(Uint8List image) {
    WaraqaLog.add('قراءة صفحة بحجم ${image.length} بايت');
    final f = _lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>, Pointer<Uint8>, Size),
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Uint8>, int)>('waraqa_page_text');
    final buf = malloc.allocate<Uint8>(image.length);
    try {
      buf.asTypedList(image.length).setAll(0, image);
      final res = f(_handle, buf, image.length);
      if (res == nullptr) throw WaraqaError(_lastError(_lib));
      final text = res.toDartString();
      _lib.lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>('waraqa_free_string')(res);
      return text;
    } finally {
      malloc.free(buf);
    }
  }

  /// سطور الصفحة بمربّعاتها وثقتها من صورة PNG أو JPEG.
  /// تُستعمل لإعادة رسم الصفحة المصوّرة: النص في موضعه لا في قائمة منفصلة.
  static Future<List<WaraqaLine>> pageLines(Uint8List image) async {
    final e = await open();
    final f = e._lib.lookupFunction<Pointer<Utf8> Function(Pointer<Void>, Pointer<Uint8>, Size),
        Pointer<Utf8> Function(Pointer<Void>, Pointer<Uint8>, int)>('waraqa_page_lines');
    final buf = malloc.allocate<Uint8>(image.length);
    try {
      buf.asTypedList(image.length).setAll(0, image);
      final res = f(e._handle, buf, image.length);
      if (res == nullptr) throw WaraqaError(WaraqaEngine._lastError(e._lib));
      final raw = res.toDartString();
      e._lib.lookupFunction<Void Function(Pointer<Utf8>), void Function(Pointer<Utf8>)>('waraqa_free_string')(res);
      final doc = jsonDecode(raw) as Map<String, dynamic>;
      final w = asDouble(doc['width']), h = asDouble(doc['height']);
      return [
        for (final l in (doc['lines'] as List? ?? const []))
          if (l is Map)
            WaraqaLine(asDouble(l['x0']), asDouble(l['y0']), asDouble(l['x1']), asDouble(l['y1']),
                asDouble(l['conf']), '${l['text'] ?? ''}', w, h)
      ];
    } finally {
      malloc.free(buf);
    }
  }

  void close() {
    try {
      _lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('waraqa_close')(_handle);
    } catch (e) {
      quietCatch(e);
    }
    _open = null;
  }
}
