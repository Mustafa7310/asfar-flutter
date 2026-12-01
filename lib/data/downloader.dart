import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

typedef Progress = void Function(double fraction);

/// Streams a file, reports progress, verifies SHA-256 when given, then saves it under app storage.
class Downloader {
  Future<File> fetch(String url, String name, {String sha = '', Progress? onProgress}) async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/downloads/$name');
    await file.parent.create(recursive: true);
    final req = http.Request('GET', Uri.parse(url));
    final res = await http.Client().send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final total = res.contentLength ?? 0;
    final tmp = File('${file.path}.part');
    final sink = tmp.openWrite();
    var got = 0;
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) onProgress?.call(got / total);
    }
    await sink.close();
    if (sha.isNotEmpty) {
      final d = await sha256.bind(tmp.openRead()).first;
      if (d.toString() != sha) {
        await tmp.delete();
        throw Exception('SHA mismatch');
      }
    }
    await tmp.rename(file.path);
    return file;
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
    try {
      final dir = await getApplicationSupportDirectory();
      final f = File('${dir.path}/downloads/\$name');
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

}
