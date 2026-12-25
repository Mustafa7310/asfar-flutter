import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/abd.dart';

/// رسالة مستخدم تحمل مرفق مقارنة بثلاث ترجمات (كما ينتجها زر «حلّل بالعبد» في صفحة المقارنة).
Map<String, dynamic> _userMsgWithCompare() => {
      'role': 'user',
      'content': 'هل النص فيه اختلافات جوهرية؟',
      'atts': [
        {
          'name': 'مقارنة تكوين 1:1',
          'type': 'text',
          'witness': false,
          'text': '| تكوين 1:1 | SVD | BEBLIA_LA | KJV |\n|---|---|---|---|\n| 1 | في البدء | في البدء | In the beginning |',
          'meta': {
            'v': 1,
            'book': 'تكوين',
            'chapter': 1,
            'verses': [1],
            'versions': [
              {'name': 'SVD', 'lang': 'ar', 'rtl': true, 'verses': [{'n': 1, 'words': [['في', 0], ['البدء', 1]]}]},
              {'name': 'Beblia LA', 'lang': 'ar', 'rtl': true, 'verses': [{'n': 1, 'words': [['في', 0], ['البدء', 0]]}]},
              {'name': 'KJV', 'lang': 'en', 'rtl': false, 'verses': [{'n': 1, 'words': [['In', 0], ['the', 0], ['beginning', 0]]}]},
            ],
          },
        }
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // خزنة المفاتيح الآمنة بلاجن أصلي لا يعمل في اختبار الويدجت. بدون هذا الـmock
  // يفشل تحميل الإعدادات فيتوقف _load قبل تحميل السجل، فتظهر «لا توجد محادثات».
  final vault = <String, String>{};
  setUp(() {
    vault.clear();
    const ch = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async {
      final args = (call.arguments as Map?) ?? const {};
      final k = '${args['key'] ?? ''}';
      switch (call.method) {
        case 'read':
          return vault[k];
        case 'write':
          vault[k] = '${args['value'] ?? ''}';
          return null;
        case 'delete':
          vault.remove(k);
          return null;
        case 'readAll':
          return Map<String, String>.from(vault);
        default:
          return null;
      }
    });
  });

  Future<void> pumpWithHistory(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({
      'asfar_ai_history_v1': jsonEncode([
        {
          'id': 'c1',
          'title': 'مقارنة تكوين',
          'updated': DateTime.now().toUtc().toIso8601String(),
          'messages': [_userMsgWithCompare(), {'role': 'assistant', 'content': 'نعم، فروق لفظية.'}],
        }
      ]),
    });
    await t.pumpWidget(MaterialApp(home: Scaffold(body: AbdScreen(onBack: () {}))));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    // افتح السجل ثم المحادثة المحفوظة
    await t.tap(find.byIcon(Icons.menu));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('مقارنة تكوين').last);
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('comparison card shows how many translations it holds', (t) async {
    await pumpWithHistory(t);
    expect(find.textContaining('ترجمات'), findsWidgets);
    expect(find.text('٣ ترجمات'), findsOneWidget);
  });

  testWidgets('long press opens a light popup with edit, delete and retry', (t) async {
    await pumpWithHistory(t);
    // الضغط على الرسالة لم يعد يظهر أيقونتي التعديل والحذف
    expect(find.byIcon(Icons.edit_outlined), findsOneWidget); // أيقونة الشريط العلوي فقط
    await t.longPress(find.text('هل النص فيه اختلافات جوهرية؟'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('تعديل'), findsOneWidget);
    expect(find.text('حذف'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
  });

  testWidgets('tapping a comparison card opens the page-style viewer', (t) async {
    await pumpWithHistory(t);
    await t.tap(find.text('مقارنة تكوين 1:1'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    // كل ترجمة في بطاقتها كما في صفحة المقارنة، مع عدد الترجمات في العنوان
    expect(find.text('SVD'), findsWidgets);
    expect(find.text('KJV'), findsWidgets);
    expect(find.text('ترجمة واحدة'), findsNothing);
    expect(find.text('٣ ترجمات'), findsWidgets);
  });
}
