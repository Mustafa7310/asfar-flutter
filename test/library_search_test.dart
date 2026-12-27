import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'dart:io';

import 'package:asfar/data/library_search.dart';
import 'package:asfar/data/search_index/index_store.dart';
import 'package:asfar/screens/library_search.dart';

/// خدمة لا تُنهي البحث: لحالة الانتظار.
class _NeverService implements LibrarySearchService {
  final _c = Completer<List<LibrarySearchHit>>();
  @override
  Future<List<LibrarySearchHit>> search(String query,
          {LibrarySearchFilter filter = const LibrarySearchFilter(), int limit = 40}) =>
      _c.future;
  @override
  Future<List<String>> libraries() async => const ['مكتبة المخطوطات'];
  @override
  Future<List<String>> authors() async => const ['مريم قاسم'];
}

/// خدمة بنتائج مكتوبة: تحل محل الفهرس في اختبارات الواجهة.
class _FakeService implements LibrarySearchService {
  _FakeService({this.hits = const [], this.error});
  final List<LibrarySearchHit> hits;
  final String? error;
  @override
  Future<List<LibrarySearchHit>> search(String query,
      {LibrarySearchFilter filter = const LibrarySearchFilter(), int limit = 40}) async {
    if (error != null) throw LibrarySearchException(error!);
    if (filter.library != null && filter.library!.isNotEmpty) {
      return hits.where((h) => h.library == filter.library).toList();
    }
    return hits;
  }

  @override
  Future<List<String>> libraries() async => const ['مكتبة الدراسات الكتابية', 'مكتبة المخطوطات'];
  @override
  Future<List<String>> authors() async => const [];
}

LibrarySearchHit hit({int page = 12, String library = 'مكتبة الدراسات الكتابية'}) => LibrarySearchHit(
      bookId: '18pdf-80e2ac29',
      bookTitle: 'مدخل إلى نقد النص',
      author: library,
      library: library,
      page: page,
      snippet: 'وكان النص يُقرأ في الكنيسة على مسامع الشعب ثم يُشرح',
      matchStart: 5,
      matchEnd: 9,
    );

Widget wrap(Widget w) => MaterialApp(
      locale: const Locale('ar'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

void main() {
  setUp(() async {
    // لا شبكة في الاختبار: المانيفست يفشل بهدوء فتُعرض بطاقة التنزيل.
    IndexStore.client = MockClient((r) async => http.Response('', 404));
    final tmp = await Directory.systemTemp.createTemp('idxui');
    final support = Directory('${tmp.path}/support')..createSync(recursive: true);
    final docs = Directory('${tmp.path}/docs')..createSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async {
      return call.method == 'getApplicationSupportDirectory' ? support.path : docs.path;
    });
  });

  testWidgets('حالة الانتظار تظهر نصًا عربيًا لا شاشة فارغة', (t) async {
    await t.pumpWidget(wrap(LibrarySearchScreen(service: _NeverService(), onOpen: (_) {}, initialQuery: 'التقليد')));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('جارٍ البحث في الكتب…'), findsOneWidget);
  });

  testWidgets('النتائج: كتاب وصفحة ومقتطف مميّز، والضغط يفتح', (t) async {
    LibrarySearchHit? opened;
    await t.pumpWidget(wrap(LibrarySearchScreen(
      service: _FakeService(hits: [hit()]),
      onOpen: (h) => opened = h,
      initialQuery: 'النص',
    )));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('صفحة'), findsWidgets);
    expect(find.text('مدخل إلى نقد النص'), findsOneWidget);
    final rich = t.widgetList<RichText>(find.byType(RichText)).where((r) => r.text.toPlainText().contains('النص'));
    expect(rich, isNotEmpty, reason: 'الكلمة مميّزة داخل المقتطف');
    await t.tap(find.text('افتح في المكتبة'));
    expect(opened, isNotNull);
    expect(opened!.page, 12);
  });

  testWidgets('لا نتائج: رسالة واضحة', (t) async {
    await t.pumpWidget(wrap(LibrarySearchScreen(service: _FakeService(), onOpen: (_) {}, initialQuery: 'زرافة')));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('لا نتائج'), findsOneWidget);
  });

  testWidgets('فشل البحث: رسالة وزر إعادة محاولة', (t) async {
    await t.pumpWidget(wrap(LibrarySearchScreen(
      service: _FakeService(error: 'تعذّر الاتصال بالفهرس'),
      onOpen: (_) {},
      initialQuery: 'خطأ',
    )));
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('تعذّر الاتصال'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  });

  test('الفلتر يقيّد النتائج بالمكتبة', () async {
    final svc = _FakeService(hits: [hit(), hit(page: 40, library: 'مكتبة المخطوطات')]);
    final all = await svc.search('النص');
    final one = await svc.search('النص', filter: LibrarySearchFilter(library: 'مكتبة المخطوطات'));
    expect(all.length, 2);
    expect(one.length, 1);
    expect(one.every((h) => h.library == 'مكتبة المخطوطات'), isTrue);
  });

  testWidgets('بلا فهرس منزَّل: البحث متاح أونلاين والتنزيل اختياري', (t) async {
    await t.pumpWidget(wrap(LibrarySearchScreen(onOpen: (_) {})));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    // البحث يعمل بلا تنزيل، والبطاقة تعرض التنزيل كخيار للأوفلاين.
    expect(find.text('البحث جاهز أونلاين'), findsOneWidget);
    expect(find.textContaining('بلا أي تنزيل'), findsOneWidget);
    expect(find.textContaining('نزّل فهرس البحث'), findsOneWidget);
    expect(find.textContaining('م.ب'), findsWidgets, reason: 'الحجم مكتوب صريحًا');
  });
}
