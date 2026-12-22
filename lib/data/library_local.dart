import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'library_store.dart';

/// نسخة كتاب الكتالوج على الجهاز: تنزيلها، وإدارتها داخل مكتبة الجهاز نفسها.
///
/// الكتالوج بياناتٌ عن بُعد، فليس لكل كتاب ملف محلي. هذا الصف ينزّل الملف إلى
/// مكتبة على الجهاز باسم المؤلف، ثم يتيح تعديل اسمه أو نقله أو حذفه من هناك.
class LibraryLocal {
  static Map<String, dynamic> _lib = {'folders': <dynamic>[], 'files': <dynamic>[]};

  static Future<Map<String, dynamic>> load() async {
    _lib = await LibraryStore.readLibrary();
    return _lib;
  }

  static List<Map<String, dynamic>> get folders => (_lib['folders'] as List).cast<Map<String, dynamic>>();
  static List<Map<String, dynamic>> get files => (_lib['files'] as List).cast<Map<String, dynamic>>();

  /// اسم الملف بلا امتداد وبلا حالة أحرف، للمقارنة بين عنوان الكتالوج واسم الملف.
  static String base(String n) => n.replaceAll(RegExp(r'\.[A-Za-z0-9]{1,6}$'), '').trim().toLowerCase();

  static Map<String, dynamic>? find(String title) {
    final t = base(title);
    for (final f in files) {
      if (base('${f['name']}') == t) return f;
    }
    return null;
  }

  static bool has(String title) => find(title) != null;

  /// يحفظ صورة المؤلف والنبذة واللينكات مع مجلد المكتبة على الجهاز،
  /// فتظهر بطاقتها في «على الجهاز» كما في الكتالوج.
  static Future<void> saveLibraryMeta(
    String name, {
    Uint8List? photo,
    String bio = '',
    String bioSource = '',
    List<MapEntry<String, String>> links = const [],
  }) async {
    final id = _folder(name);
    final f = folders.firstWhere((x) => '${x['id']}' == id, orElse: () => <String, dynamic>{});
    if (f.isEmpty) return;
    if (bio.trim().isNotEmpty) f['bio'] = bio.trim();
    if (bioSource.trim().isNotEmpty) f['bioSource'] = bioSource.trim();
    if (links.isNotEmpty) f['links'] = [for (final l in links) {'t': l.key, 'u': l.value}];
    if (photo != null && photo.isNotEmpty) {
      await LibraryStore.putBlob('bthumb', 'lib:$id', photo);
      f['pic'] = true;
    }
    await LibraryStore.writeLibrary(_lib);
  }

  /// بيانات مكتبة محفوظة على الجهاز (نبذة/لينكات/صورة).
  static Map<String, dynamic>? meta(String folderId) {
    for (final f in folders) {
      if ('${f['id']}' == folderId) return f;
    }
    return null;
  }

  /// مجلد المكتبة على الجهاز باسم المؤلف، يُنشأ أول مرة.
  static String _folder(String name) {
    final n = name.trim();
    for (final f in folders) {
      if ('${f['parent'] ?? ''}'.isEmpty && '${f['name']}'.trim() == n) return '${f['id']}';
    }
    final f = <String, dynamic>{'id': LibraryStore.uid(), 'name': n, 'parent': ''};
    folders.add(f);
    return '${f['id']}';
  }

  /// ينزّل ملف الكتاب إلى مكتبة الجهاز ويعيد اسم الملف كما حُفظ.
  static Future<String> download(String folderName, {required String title, required String link, String format = ''}) async {
    final got = await LibraryStore.fetchLink(link);
    var name = title.trim();
    final ext = got.name.contains('.') ? LibraryStore.ext(got.name) : (format.trim().isNotEmpty ? format.trim().toLowerCase() : 'pdf');
    if (LibraryStore.ext(name) != ext) name = '$name.$ext';
    final folder = _folder(folderName);
    final id = LibraryStore.uid();
    await LibraryStore.putBlob('book', id, got.bytes);
    files.add(<String, dynamic>{
      'id': id,
      'folder': folder,
      'name': name,
      'size': got.bytes.length,
      'at': DateTime.now().millisecondsSinceEpoch,
      'th': false,
    });
    await LibraryStore.writeLibrary(_lib);
    return name;
  }

  /// ملف مقسّم أجزاء (أكبر من حد الأصل الواحد): تُنزَّل الأجزاء بالترتيب إلى
  /// ملف مؤقت ثم تُلصق كملف واحد في مكتبة الجهاز، فلا يرى المستخدم التقسيم.
  static Future<String> downloadParts(String folderName, {required String title, required List<String> urls, String format = ''}) async {
    if (urls.isEmpty) throw Exception('لا توجد أجزاء للتنزيل');
    final tmpDir = await getTemporaryDirectory();
    final tmp = File('${tmpDir.path}/asfar_part_${DateTime.now().microsecondsSinceEpoch}.bin');
    final client = http.Client();
    final sink = tmp.openWrite();
    try {
      for (final u in urls) {
        final req = http.Request('GET', Uri.parse(LibraryStore.directUrl(u)));
        final resp = await client.send(req).timeout(const Duration(minutes: 30));
        if (resp.statusCode != 200) throw Exception('رد الخادم برمز ${resp.statusCode}');
        await sink.addStream(resp.stream);
      }
    } finally {
      await sink.flush();
      await sink.close();
      client.close();
    }
    if (!await tmp.exists() || await tmp.length() == 0) throw Exception('الملف فارغ');
    var name = title.trim();
    final ext = format.trim().isNotEmpty ? format.trim().toLowerCase() : 'pdf';
    if (LibraryStore.ext(name) != ext) name = '$name.$ext';
    final folder = _folder(folderName);
    final id = LibraryStore.uid();
    await LibraryStore.putBlobFromFile('book', id, tmp.path);
    await tmp.delete();
    files.add(<String, dynamic>{
      'id': id,
      'folder': folder,
      'name': name,
      'size': await (await LibraryStore.blobFile('book', id)).length(),
      'at': DateTime.now().millisecondsSinceEpoch,
      'th': false,
    });
    await LibraryStore.writeLibrary(_lib);
    return name;
  }

  /// يحفظ صورة أول صفحة للملف ويعلّم عليه، فتظهر مصغّرة البطاقة من الملف نفسه.
  static Future<void> saveThumb(String id, List<int> bytes) async {
    await LibraryStore.putBlob('bthumb', id, bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
    for (final f in files) {
      if ('${f['id']}' == id) f['th'] = true;
    }
    await LibraryStore.writeLibrary(_lib);
  }

  static Future<void> rename(String title, String newName) async {
    final f = find(title);
    if (f == null || newName.trim().isEmpty) return;
    f['name'] = newName.trim();
    await LibraryStore.writeLibrary(_lib);
  }

  static Future<void> moveTo(String title, String folderId) async {
    final f = find(title);
    if (f == null) return;
    f['folder'] = folderId;
    await LibraryStore.writeLibrary(_lib);
  }

  static Future<void> remove(String title) async {
    final f = find(title);
    if (f == null) return;
    files.removeWhere((x) => x['id'] == f['id']);
    await LibraryStore.delBlob('book', '${f['id']}');
    await LibraryStore.delBlob('bthumb', '${f['id']}');
    await LibraryStore.writeLibrary(_lib);
  }
}
