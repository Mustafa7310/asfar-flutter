import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// تنظيف ملفات التصدير المؤقتة القديمة. التصدير يكتب في المجلد المؤقت ثم
/// يُشارك الملف أو يُحفظ في المستندات، ولا يُحذف فورًا كي لا ينكسر التطبيق
/// الذي يستلمه؛ هنا تُحذف النسخ التي مرّ عليها يوم كامل.
Future<int> cleanTempExports() async {
  var n = 0;
  try {
    final dir = await getTemporaryDirectory();
    final cut = DateTime.now().subtract(const Duration(hours: 24));
    await for (final e in dir.list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (!name.startsWith('asfar_tmp_')) continue;
      try {
        final st = await e.stat();
        if (st.modified.isBefore(cut)) {
          await e.delete();
          n++;
        }
      } catch (_) {}
    }
  } catch (_) {}
  return n;
}
