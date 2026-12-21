/// أسماء الملفات عند الحفظ والمشاركة: لا اسم بلا امتداد أبدًا.
///
/// المستخدم قال: «لما أحمل ملف أو صورة أحفظها في التليفون يتحملوا بنفس اسمهم
/// وتنسيق الملف، ميبقى اسم فقط بدون امتداد». فكل اسم يخرج من التطبيق يُمرَّر
/// من هنا: يُؤخذ الامتداد من الملف نفسه إن وُجد، وإلا من نوعه، وإلا من المسار.
library;

/// امتداد من نوع MIME، أو فراغ.
String extFromMime(String mime) {
  final m = mime.trim().toLowerCase();
  if (m.isEmpty) return '';
  const map = {
    'application/pdf': 'pdf',
    'text/markdown': 'md',
    'text/plain': 'txt',
    'application/json': 'json',
    'image/png': 'png',
    'image/jpeg': 'jpg',
    'image/webp': 'webp',
    'audio/mpeg': 'mp3',
    'audio/mp4': 'm4a',
    'video/mp4': 'mp4',
    'application/epub+zip': 'epub',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document': 'docx',
    'application/msword': 'doc',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx',
  };
  if (map.containsKey(m)) return map[m]!;
  if (m.startsWith('image/')) return m.substring(6).replaceAll('jpeg', 'jpg');
  if (m.startsWith('audio/')) return m.substring(6);
  if (m.startsWith('video/')) return m.substring(6);
  return '';
}

/// آخر امتداد في مسار ملف، أو فراغ.
String extFromPath(String? path) {
  if (path == null || path.isEmpty) return '';
  final base = path.split('/').last;
  final i = base.lastIndexOf('.');
  if (i <= 0 || i == base.length - 1) return '';
  final e = base.substring(i + 1);
  if (e.length > 6 || e.contains(' ')) return '';
  return e;
}

/// اسم صالح للحفظ: بلا رموز مسار، وبامتداد دائمًا.
/// الأولوية: امتداد الاسم نفسه، ثم امتداد الملف على القرص، ثم نوعه.
String safeFileName(String name, {String? path, String? mime, String fallback = 'ملف'}) {
  var n = name.trim().replaceAll(RegExp(r'[\\/:*?"<>|\n\r\t]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (n.isEmpty) n = fallback;
  if (n.length > 90) n = n.substring(0, 90).trim();
  final have = extFromPath(n);
  final want = extFromPath(path).isNotEmpty ? extFromPath(path) : extFromMime(mime ?? '');
  if (want.isEmpty) return n;
  if (have.toLowerCase() == want.toLowerCase()) return n;
  if (have.isEmpty) return '$n.$want';
  return n;
}
