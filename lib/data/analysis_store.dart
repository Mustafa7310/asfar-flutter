import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'analysis_catalog.g.dart';
import 'downloader.dart';

/// Files are stored by the first 16 hex digits of their SHA-256, so a file shared by
/// an individual pack and the combined original-language pack is kept once.
String analysisFileName(AnalysisFile f) => 'analysis_${f.sha.substring(0, 16)}.txt';

/// Ids of the files that make up the combined original-language pack
/// (TAHOT 4 files, TAGNT 2 files, TBESG). Same set the web page fetches, minus the held TBESH.
const originalPackIds = ['hebrew-positions', 'greek-positions', 'greek'];

List<AnalysisFile> originalPackFiles() => [
      for (final id in originalPackIds) ...analysisPacks.firstWhere((p) => p.id == id).files,
    ];

int originalPackBytes() => originalPackFiles().fold(0, (a, f) => a + f.bytes);

class AnalysisStore {
  static final _dl = Downloader();

  static Future<bool> hasFiles(List<AnalysisFile> files) async {
    for (final f in files) {
      if (!await _dl.exists(analysisFileName(f))) return false;
    }
    return true;
  }

  /// Downloads missing files in order. Each file is checked against its pinned SHA-256 by [Downloader].
  /// Progress is reported over the total bytes of all files.
  static Future<void> download(List<AnalysisFile> files, {void Function(double)? onProgress}) async {
    final total = files.fold<int>(0, (a, f) => a + f.bytes);
    var done = 0;
    for (final f in files) {
      final name = analysisFileName(f);
      if (await _dl.exists(name)) {
        done += f.bytes;
        onProgress?.call(total == 0 ? 1 : done / total);
        continue;
      }
      await _dl.fetch(f.url, name, sha: f.sha, onProgress: (fr) {
        onProgress?.call(total == 0 ? 0 : (done + fr * f.bytes) / total);
      });
      done += f.bytes;
    }
    onProgress?.call(1);
  }

  static Future<void> delete(List<AnalysisFile> files) async {
    final dir = await getApplicationSupportDirectory();
    for (final f in files) {
      final file = File('${dir.path}/downloads/${analysisFileName(f)}');
      if (await file.exists()) await file.delete();
    }
  }

  /// Reads a stored file as UTF-8 text (for the future parsing/reader step).
  static Future<String?> read(AnalysisFile f) async {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/downloads/${analysisFileName(f)}');
    return await file.exists() ? file.readAsString() : null;
  }
}
