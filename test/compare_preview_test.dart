import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/core/theme.dart';
import 'package:asfar/screens/compare_preview.dart';

/// لقطة مقارنة كما يحفظها مرفق الرسالة في العبد العبراني.
Map<String, dynamic> _snap() => {
      'v': 1,
      'book': 'تكوين',
      'chapter': 1,
      'verses': [1],
      'versions': [
        {
          'name': 'SVD',
          'lang': 'ar',
          'rtl': true,
          'verses': [
            {
              'n': 1,
              'words': [
                ['في', 0],
                ['البدء', 0],
                ['خلق', 1],
                ['الله', 0],
              ],
              'hl': {'0': 'yellow'},
            }
          ],
        },
        {
          'name': 'King James Version (KJV)',
          'lang': 'en',
          'rtl': false,
          'verses': [
            {
              'n': 1,
              'words': [
                ['In', 0],
                ['the', 0],
                ['beginning', 0],
              ],
            }
          ],
        },
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('snapshot parses versions, verses, words, diff flags and highlights', () {
    final s = CompareSnapshot.from(_snap());
    expect(s, isNotNull);
    expect(s!.book, 'تكوين');
    expect(s.chapter, 1);
    expect(s.verses, [1]);
    expect(s.count, 2);
    expect(s.label, 'مقارنة تكوين 1:1');
    final ar = s.versions.first;
    expect(ar.name, 'SVD');
    expect(ar.rtl, isTrue);
    expect(ar.verses.single.words.length, 4);
    expect(ar.verses.single.words[2].$1, 'خلق');
    expect(ar.verses.single.words[2].$2, isTrue); // علامة الاختلاف
    expect(ar.verses.single.hl[0], 'yellow');
  });

  test('junk meta is rejected instead of crashing the bubble', () {
    expect(CompareSnapshot.from(null), isNull);
    expect(CompareSnapshot.from('text'), isNull);
    expect(CompareSnapshot.from({'versions': []}), isNull);
    expect(CompareSnapshot.from({'versions': 'x'}), isNull);
  });

  testWidgets('view draws each translation card with its name and verse number', (t) async {
    SharedPreferences.setMockInitialValues({});
    await ThemeController.instance.load();
    final s = CompareSnapshot.from(_snap())!;
    await t.pumpWidget(MaterialApp(
      theme: asfarTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: SingleChildScrollView(child: CompareSnapshotView(snap: s))),
      ),
    ));
    await t.pump();
    expect(find.text('SVD'), findsOneWidget);
    expect(find.text('King James Version (KJV)'), findsOneWidget);
    // الأعداد بأرقام عربية داخل بطاقة كل ترجمة
    expect(find.text('١'), findsNWidgets(2));
    // كلمات العدد ظاهرة (طبقتان للتمييز: خلفية ونص، فالكلمة المميزة تظهر مرتين)
    expect(find.text('البدء'), findsWidgets);
    expect(find.text('خلق'), findsWidgets);
    expect(find.text('beginning'), findsOneWidget);
  });
}
