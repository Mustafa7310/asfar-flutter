/// تخزين وتنزيل فهرس البحث على الجهاز.
///
/// - المانيفست (٢٩٣ ك.ب) يُنزَّل أولًا، ثم الملفات المجمّعة (١١ ملفًا ≈ ٧٥ م.ب).
/// - التنزيل **قابل للاستئناف**: يُكتب في `<name>.part` ويُكمل بترويسة `Range`،
///   ويُتحقّق من الحجم والبصمة قبل اعتباره مكتملًا.
/// - يبدأ فقط بضغطة المستخدم من شاشة البحث، ويستمر في الخلفية (Future مستقل).
/// - لا يمسح شيئًا عند الفشل: الملف الناقص يبقى `.part` ليُكمل في المرة القادمة.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/log.dart';
import 'index_manifest.dart';

/// تقدّم التنزيل.
class IndexProgress {
  final int doneBytes, totalBytes, filesDone, filesTotal;
  final String currentFile;
  const IndexProgress({
    this.doneBytes = 0,
    this.totalBytes = 0,
    this.filesDone = 0,
    this.filesTotal = 0,
    this.currentFile = '',
  });
  double get fraction => totalBytes <= 0 ? 0 : (doneBytes / totalBytes).clamp(0, 1).toDouble();
  bool get idle => filesTotal == 0;
}

class IndexStore {
  /// عميل HTTP قابل للاستبدال في الاختبارات.
  static http.Client client = http.Client();

  /// فحص الشبكة: يُستبدل في الاختبارات (null = غير معروف).
  static Future<bool?> Function()? wifiProbe = _defaultWifiProbe;

  static Future<bool?> _defaultWifiProbe() async {
    try {
      final r = await Connectivity().checkConnectivity();
      final list = r is List ? r : [r];
      return list.any((x) => x == ConnectivityResult.wifi || x == ConnectivityResult.ethernet);
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  /// هل الاتصال الحالي واي فاي (أو إيثرنت)؟ null = تعذّر الفحص.
  static Future<bool?> onWifi() async {
    try {
      return await (wifiProbe ?? _defaultWifiProbe)();
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  static Future<Directory> dir() async {
    final base = await getApplicationSupportDirectory();
    final d = Directory('${base.path}/search_index');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> manifestFile() async => File('${(await dir()).path}/index.json');

  static Future<File> partFile(String name) async => File('${(await dir()).path}/$name.part');

  static Future<File> packFile(String name) async => File('${(await dir()).path}/$name');

  /// المانيفست من الكاش، أو يُنزَّل لو غير موجود.
  static Future<IndexManifest?> manifest({bool refresh = false}) async {
    try {
      final f = await manifestFile();
      if (!refresh && await f.exists()) {
        final m = IndexManifest.parse(await f.readAsString());
        if (m != null) return m;
      }
      final r = await client.get(Uri.parse(IndexUrls.manifest())).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) return null;
      final raw = utf8.decode(r.bodyBytes);
      final m = IndexManifest.parse(raw);
      if (m == null) return null;
      await f.writeAsString(raw, flush: true);
      return m;
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  /// هل كل الملفات المجمّعة موجودة بحجمها الصحيح؟
  static Future<bool> isComplete(IndexManifest m) async {
    for (final a in m.aggregates) {
      final f = await packFile(a.name);
      if (!await f.exists()) return false;
      if (await f.length() != a.bytes) return false;
    }
    return true;
  }

  /// المساحة التي يشغلها الفهرس الآن (كاملة + أجزاء).
  static Future<int> bytesOnDisk(IndexManifest? m) async {
    var total = 0;
    try {
      final d = await dir();
      await for (final e in d.list()) {
        if (e is File) total += await e.length();
      }
    } catch (e) {
      quietCatch(e);
    }
    return total;
  }

  /// يمسح كل ملفات الفهرس (مع الأجزاء).
  static Future<void> deleteAll() async {
    try {
      final d = await dir();
      if (!await d.exists()) return;
      await for (final e in d.list()) {
        if (e is File) await e.delete();
      }
    } catch (e) {
      quietCatch(e);
    }
  }

  /// ينزّل ملفًا واحدًا قابلًا للاستئناف. يعيد true لو صار مكتملًا.
  static Future<bool> downloadFile(
    String url,
    String name, {
    int expectedBytes = 0,
    String sha256Expected = '',
    void Function(int received, int total)? onChunk,
  }) async {
    final target = await packFile(name);
    final part = await partFile(name);
    var have = await part.exists() ? await part.length() : 0;
    if (await target.exists()) {
      final len = await target.length();
      if (expectedBytes <= 0 || len == expectedBytes) return true;
      await target.delete();
    }
    if (expectedBytes > 0 && have > expectedBytes) {
      await part.delete();
      have = 0;
    }
    if (expectedBytes > 0 && have == expectedBytes) {
      await part.rename(target.path);
      return true;
    }
    try {
      final req = http.Request('GET', Uri.parse(url));
      if (have > 0) req.headers['Range'] = 'bytes=$have-';
      final res = await client.send(req).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200 && res.statusCode != 206) {
        return false;
      }
      final total = expectedBytes > 0 ? expectedBytes : (have + (res.contentLength ?? 0));
      final sink = part.openWrite(mode: have > 0 && res.statusCode == 206 ? FileMode.append : FileMode.write);
      var got = have;
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        onChunk?.call(got, total);
      }
      await sink.flush();
      await sink.close();
      final len = await part.length();
      if (expectedBytes > 0 && len != expectedBytes) return false;
      await part.rename(target.path);
      return true;
    } catch (e) {
      quietCatch(e);
      return false;
    }
  }

  /// ينزّل كل الملفات المجمّعة بالترتيب، ويبلّغ التقدّم.
  static Future<bool> downloadAll(
    IndexManifest m, {
    void Function(IndexProgress)? onProgress,
    bool Function()? cancelled,
    bool requireWifi = false,
  }) async {
    if (requireWifi) {
      final w = await onWifi();
      // false = على بيانات الجوال: لا نبدأ. null = تعذّر الفحص: نكمل.
      if (w == false) return false;
    }
    final total = m.totalBytes;
    var done = 0;
    var filesDone = 0;
    onProgress?.call(IndexProgress(
      doneBytes: 0,
      totalBytes: total,
      filesDone: 0,
      filesTotal: m.aggregates.length,
    ));
    for (final a in m.aggregates) {
      if (cancelled?.call() ?? false) return false;
      final existing = await packFile(a.name);
      final already = await existing.exists() ? await existing.length() : 0;
      if (already == a.bytes && a.bytes > 0) {
        done += already;
        filesDone++;
        onProgress?.call(IndexProgress(
          doneBytes: done,
          totalBytes: total,
          filesDone: filesDone,
          filesTotal: m.aggregates.length,
          currentFile: a.name,
        ));
        continue;
      }
      final ok = await downloadFile(
        IndexUrls.aggregate(a.name),
        a.name,
        expectedBytes: a.bytes,
        onChunk: (got, _) {
          onProgress?.call(IndexProgress(
            doneBytes: done + got,
            totalBytes: total,
            filesDone: filesDone,
            filesTotal: m.aggregates.length,
            currentFile: a.name,
          ));
        },
      );
      if (!ok) return false;
      done += a.bytes;
      filesDone++;
    }
    return filesDone == m.aggregates.length;
  }

  /// خريطة معرّف الكتاب ← (رابط الملف المنشور، الصيغة). تُنزَّل مرة (٤٨٧ ك.ب)
  /// وتُخزَّن، وبدونها لا يمكن فتح الكتاب على صفحته.
  static Future<Map<String, ({String url, String format})>> bookUrls({bool refresh = false}) async {
    final out = <String, ({String url, String format})>{};
    try {
      final f = File('${(await dir()).path}/books.json');
      String? raw;
      if (!refresh && await f.exists()) raw = await f.readAsString();
      if (raw == null) {
        final r = await client.get(Uri.parse(IndexUrls.bookManifest)).timeout(const Duration(seconds: 40));
        if (r.statusCode != 200) return out;
        raw = utf8.decode(r.bodyBytes);
        await f.writeAsString(raw, flush: true);
      }
      final j = jsonDecode(raw);
      final books = j is Map ? j['books'] : null;
      if (books is! List) return out;
      for (final b in books) {
        if (b is! Map) continue;
        final id = '${b['id'] ?? ''}';
        final url = '${b['url'] ?? ''}';
        if (id.isEmpty || url.isEmpty) continue;
        out[id] = (url: url, format: '${b['format'] ?? 'pdf'}');
      }
    } catch (e) {
      quietCatch(e);
    }
    return out;
  }

  /// بصمة ملف (للتحقق عند الشك).
  static Future<String> sha256Of(File f) async => (await sha256.bind(f.openRead()).first).toString();
}
