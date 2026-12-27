import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

typedef Progress = void Function(double fraction);

/// Readable reason for a failed download (never empty, never swallowed).
String dlErrorText(Object e) {
  if (e is SocketException) return 'لا يوجد اتصال بالإنترنت أو تعذر الوصول إلى الخادم';
  if (e is HttpException) return 'خطأ في الاتصال: ${e.message}';
  final s = '$e'.replaceFirst('Exception: ', '').replaceFirst('TimeoutException', 'انتهت مهلة الاتصال');
  return s.trim().isEmpty ? 'خطأ غير معروف' : s;
}

/// Streams a file, reports progress, verifies SHA-256 when given, then saves it under app storage.
/// An interrupted download keeps its `.part` file and the next call resumes it with an HTTP Range
/// request (when the server supports it), like the page's resumable downloads.
class Downloader {
  Future<File> fetch(String url, String name, {String sha = '', Progress? onProgress}) async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/downloads/$name');
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.part');
    var have = await tmp.exists() ? await tmp.length() : 0;
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(url));
      if (have > 0) req.headers['Range'] = 'bytes=$have-';
      final res = await client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode == 416) {
        // The partial file is stale or already complete: start over.
        await tmp.delete();
        have = 0;
        return await fetch(url, name, sha: sha, onProgress: onProgress);
      }
      if (res.statusCode != 200 && res.statusCode != 206) throw Exception('HTTP ${res.statusCode}');
      final resumed = res.statusCode == 206 && have > 0;
      if (!resumed) have = 0;
      final len = res.contentLength ?? 0;
      final total = len > 0 ? len + have : 0;
      final sink = tmp.openWrite(mode: resumed ? FileMode.append : FileMode.write);
      var got = have;
      try {
        await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress?.call(got / total);
        }
      } finally {
        await sink.close();
      }
      if (total > 0 && got < total) throw Exception('انقطع التنزيل عند ${(got * 100 / total).round()}٪ ويمكن استكماله');
      if (sha.isNotEmpty) {
        final d = await sha256.bind(tmp.openRead()).first;
        if (d.toString() != sha) {
          await tmp.delete();
          throw Exception('بصمة الملف غير مطابقة، أُعيد التنزيل من البداية عند المحاولة التالية');
        }
      }
      await tmp.rename(file.path);
      return file;
    } finally {
      client.close();
    }
  }

  /// Bytes already stored in the partial file (0 when none): lets the UI offer «استكمال».
  Future<int> partialBytes(String name) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/downloads/$name.part');
      return await f.exists() ? await f.length() : 0;
    } catch (_) {
      // MissingPluginException in widget tests, FS errors on device.
      return 0;
    }
  }

  /// مسار الملف المحفوظ بالاسم نفسه الذي يستعمله [fetch] (بلا تنزيل).
  Future<String> pathOf(String name) async {
    final dir = await getApplicationSupportDirectory();
    return '${dir.path}/downloads/$name';
  }

  Future<bool> exists(String name) async {
    try {
      final dir = await getApplicationSupportDirectory();
      return await File('${dir.path}/downloads/$name').exists();
    } catch (_) {
      return false;
    }
  }

  Future<void> delete(String name) async {
    final dir = await getApplicationSupportDirectory();
    for (final n in [name, '$name.part']) {
      final f = File('${dir.path}/downloads/$n');
      if (await f.exists()) await f.delete();
    }
  }
}

/// هل يخدم هذا الرابط نطاقات بايت (HTTP Range)؟ عليه يتوقف أن يُفتح الكتاب
/// صفحةً صفحة بدل تنزيله كله: خوادم تدعم النطاقات تسمح بجلب ذيل الملف (جدول
/// المراجع) ثم صفحاته عند الطلب، وخوادم لا تدعمها تُجبر العميل على الملف كاملًا.
/// الفحص يطلب بايتًا واحدًا فقط، فلا يستهلك من بيانات المستخدم شيئًا يُذكر.
Future<bool> httpSupportsRange(Uri url, {Duration timeout = const Duration(seconds: 8)}) async {
  final c = http.Client();
  try {
    final req = http.Request('GET', url)..headers['Range'] = 'bytes=0-0';
    final res = await c.send(req).timeout(timeout);
    // 206 = نُفِّذ النطاق، ويُشترط معه content-range صريح.
    if (res.statusCode == 206) return (res.headers['content-range'] ?? '').isNotEmpty;
    return false;
  } catch (_) {
    return false;
  } finally {
    c.close();
  }
}
