import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/data/search_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('asfar_search_test');
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      if (call.method == 'getApplicationDocumentsDirectory') return tmp.path;
      return tmp.path;
    });
  });

  test('global search includes a downloaded translation, not only quran', () async {
    // Seed one downloaded translation with a chapter containing the query term.
    final dir = Directory('${tmp.path}/asfar_tr')..createSync(recursive: true);
    File('${dir.path}/van.json').writeAsStringSync(jsonEncode({
      'id': 'van',
      'name': 'فان دايك',
      'complete': true,
      'chapters': {
        '1': {
          '1': {'1': 'في البدء خلق الله السماوات والارض', '2': 'وكانت الارض خربة'}
        }
      }
    }));
    final out = await SearchEngine.searchAll('الله');
    expect(out.counts['الكتاب المقدس'] ?? 0, greaterThan(0),
        reason: 'downloaded translation must appear in the global search');
  });
}
