/// فتح كتاب PDF بعيد بلا انتظار تنزيله كله.
///
/// الكتب المنشورة في الكتالوج غير مُهيّأة للعرض التدريجي (`/Linearized` غائب)،
/// فـpdfium لا يستطيع رسم أول صفحة قبل أن يقرأ جدول الإحالات في آخر الملف.
/// الحل هنا: ملف متفرّق على القرص بالحجم الكامل، تُكتب فيه أولًا نهاية الملف
/// (جدول الإحالات) وأوله (كائنات الصفحات الأولى)، فيُفتح المستند ويُعرض، ثم
/// يكمل التنزيل في الخلفية بلا أن يمنع العرض.
library;

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

class PdfStream {
  /// حجم الذيل الذي يحمل جدول الإحالات.
  static const tailBytes = 768 * 1024;

  /// حجم الرأس الذي يحمل عادةً أول الصفحات.
  static const headBytes = 1536 * 1024;

  /// يجهّز ملفًا متفرّقًا صالحًا لفتح المستند وعرض أول صفحاته.
  /// يعيد الملف، أو null لو تعذّر (فيتولّى المستدعي المسار القديم).
  static Future<File?> prepare(
    String url, {
    required File out,
    void Function(int done, int total)? onProgress,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    try {
      final head = await http.head(Uri.parse(url)).timeout(timeout);
      final total = int.tryParse(head.headers['content-length'] ?? '') ?? 0;
      if (total <= 0) return null;
      if (total <= headBytes + tailBytes) {
        // صغير: تنزيل كامل أرخص من التقطيع.
        final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
        if (r.statusCode != 200) return null;
        await out.parent.create(recursive: true);
        await out.writeAsBytes(r.bodyBytes, flush: true);
        onProgress?.call(r.bodyBytes.length, total);
        return out;
      }
      await out.parent.create(recursive: true);
      final raf = await out.open(mode: FileMode.write);
      try {
        await raf.truncate(total); // ملف متفرّق: الحجم محجوز والفراغ أصفار
        // ١) الذيل: جدول الإحالات.
        final tailStart = total - tailBytes;
        final tail = await _range(url, tailStart, total - 1, timeout);
        if (tail == null) return null;
        await raf.setPosition(tailStart);
        await raf.writeFrom(tail);
        onProgress?.call(tail.length, total);
        // ٢) الرأس: أول الصفحات.
        final headData = await _range(url, 0, headBytes - 1, timeout);
        if (headData == null) return null;
        await raf.setPosition(0);
        await raf.writeFrom(headData);
        onProgress?.call(tail.length + headData.length, total);
        await raf.flush();
      } finally {
        await raf.close();
      }
      return out;
    } catch (_) {
      return null;
    }
  }

  /// يكمل بقية الملف في الخلفية، ويستدعي [onDone] عند الاكتمال.
  static Future<void> fillRest(
    String url,
    File out, {
    void Function(int done, int total)? onProgress,
    void Function()? onDone,
  }) async {
    try {
      final total = await out.length();
      final raf = await out.open(mode: FileMode.append);
      try {
        var at = headBytes;
        while (at < total - tailBytes) {
          final end = (at + 2 * 1024 * 1024 - 1).clamp(0, total - tailBytes - 1);
          final chunk = await _range(url, at, end, const Duration(seconds: 40));
          if (chunk == null) return;
          await raf.setPosition(at);
          await raf.writeFrom(chunk);
          await raf.flush();
          at = end + 1;
          onProgress?.call(at, total);
        }
      } finally {
        await raf.close();
      }
      onDone?.call();
    } catch (_) {
      // اكتمال التنزيل ليس شرطًا للعرض.
    }
  }

  static Future<List<int>?> _range(String url, int from, int to, Duration timeout) async {
    try {
      final r = await http.get(Uri.parse(url), headers: {'Range': 'bytes=$from-$to'}).timeout(timeout);
      if (r.statusCode != 206 && r.statusCode != 200) return null;
      return r.bodyBytes;
    } catch (_) {
      return null;
    }
  }
}

/// تنزيل متوازٍ (عدة نطاقات في وقت واحد) مع تقدّم حقيقي بالبايت والسرعة.
/// يُستعمل للكتب غير المُهيّأة للعرض التدريجي: تُنزَّل بأقصى سرعة متاحة ثم
/// تُفتح من القرص، بدل تدفّق بطيء يبدو معلّقًا.
class PdfFetch {
  static const workers = 8;
  static const chunk = 2 * 1024 * 1024;

  /// ينزّل [url] إلى [out]. يعيد الملف عند الاكتمال، أو null عند الفشل.
  /// [onProgress] يُنادى بالمنزَّل والكلي والسرعة (بايت/ث).
  static Future<File?> fetch(
    String url, {
    required File out,
    void Function(int done, int total, double bytesPerSec)? onProgress,
    bool Function()? cancelled,
  }) async {
    try {
      if (await out.exists() && await out.length() > 1024) return out; // محفوظ سابقًا
      final head = await http.head(Uri.parse(url)).timeout(const Duration(seconds: 20));
      final total = int.tryParse(head.headers['content-length'] ?? '') ?? 0;
      if (total <= 0) return null;
      await out.parent.create(recursive: true);
      final raf = await out.open(mode: FileMode.write);
      await raf.truncate(total);
      await raf.close();
      var done = 0;
      final sw = Stopwatch()..start();
      final part = (total / workers).ceil();
      Future<bool> worker(int from, int to) async {
        var at = from;
        final f = await out.open(mode: FileMode.write);
        try {
          while (at <= to) {
            if (cancelled?.call() ?? false) return false;
            final end = (at + chunk - 1) > to ? to : at + chunk - 1;
            final bytes = await _range(url, at, end, const Duration(seconds: 45));
            if (bytes == null) return false;
            await f.setPosition(at);
            await f.writeFrom(bytes);
            at = end + 1;
            done += bytes.length;
            final secs = sw.elapsedMilliseconds / 1000.0;
            onProgress?.call(done, total, secs > 0 ? done / secs : 0);
          }
          return true;
        } finally {
          await f.close();
        }
      }

      final futures = <Future<bool>>[];
      for (var w = 0; w < workers; w++) {
        final from = w * part;
        if (from >= total) break;
        final to = ((w + 1) * part - 1).clamp(0, total - 1);
        futures.add(worker(from, to));
      }
      final oks = await Future.wait(futures);
      if (oks.any((x) => !x)) return null;
      return out;
    } catch (_) {
      return null;
    }
  }

  static Future<List<int>?> _range(String url, int from, int to, Duration timeout) async {
    try {
      final r = await http.get(Uri.parse(url), headers: {'Range': 'bytes=$from-$to'}).timeout(timeout);
      if (r.statusCode != 206 && r.statusCode != 200) return null;
      return r.bodyBytes;
    } catch (_) {
      return null;
    }
  }
}
