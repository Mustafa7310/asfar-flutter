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
