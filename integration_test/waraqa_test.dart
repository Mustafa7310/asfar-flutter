// إثبات محرك ورقة على الجهاز نفسه: صفحة عربية ممسوحة ← نص، بلا اتصال.
//
// الملفات (النموذجان ومكتبة التشغيل والصفحة) يدفعها سكربت البناء إلى
// /sdcard/Download/waraqa، والاختبار ينسخها إلى مجلد التطبيق ثم يقرأ الصفحة.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:asfar/data/waraqa.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('ورقة: صفحة عربية ممسوحة إلى نص', (tester) async {
    final src = Directory('/sdcard/Download/waraqa');
    expect(src.existsSync(), isTrue, reason: 'لم تُدفع ملفات الاختبار إلى الجهاز');

    final dir = await WaraqaInstall.modelDir();
    await dir.create(recursive: true);
    for (final name in [WaraqaInstall.v1Int8.name, WaraqaInstall.lines.name]) {
      await File('${src.path}/$name').copy('${dir.path}/$name');
    }
    final lib = File('${(await WaraqaInstall.root()).path}/lib/libonnxruntime.so');
    await lib.parent.create(recursive: true);
    await File('${src.path}/libonnxruntime.so').copy(lib.path);

    expect(await WaraqaInstall.isInstalled(), isTrue);

    final watch = Stopwatch()..start();
    final engine = await WaraqaEngine.open();
    final openMs = watch.elapsedMilliseconds;
    watch.reset();
    final text = engine.pageText(await File('${src.path}/page.png').readAsBytes());
    final ocrMs = watch.elapsedMilliseconds;

    // ignore: avoid_print
    print('WARAQA_DEVICE open=${openMs}ms ocr=${ocrMs}ms chars=${text.trim().characters.length}');
    // ignore: avoid_print
    print('WARAQA_TEXT_START\n$text\nWARAQA_TEXT_END');
    expect(text.trim().isNotEmpty, isTrue);
  });
}
