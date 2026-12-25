import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/abd.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // خزنة المفاتيح الآمنة بلاجن أصلي لا يعمل في اختبار الويدجت: نُعيد null للقراءة
  // ونقبل الكتابة، فيبقى الاختبار عن منطق البروفايلات لا عن البيئة.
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

  test('old single connection migrates into one active profile', () async {
    SharedPreferences.setMockInitialValues({
      'asfar_ai_config_v2': '{"endpoint":"https://x/v1/chat/completions","model":"m1","remember":true,"provider37":"openai"}',
      'asfar_ai_key_v1': 'k1',
    });
    final c = await AbdConfig.load();
    // «العبد الافتراضي» يُضاف دائمًا (ensureFreeProfile)، فالمُرحَّل يكون الثاني.
    expect(c.profiles.length, 2);
    final migrated = c.profiles.firstWhere((p) => p.id != kAbdFreeId);
    expect(c.activeProfileId, migrated.id);
    expect(migrated.name, 'm1');
    expect(c.model, 'm1');
    expect(c.key, 'k1');
  });

  test('save/load keeps profiles and non-remember keys stay session-only', () async {
    SharedPreferences.setMockInitialValues({});
    final c = AbdConfig(endpoint: 'https://a', model: 'a', key: 'ka', provider: 'auto');
    c.profiles = [
      AbdProfile(id: 'p1', name: 'نموذج أ', endpoint: 'https://a', model: 'a', key: 'ka', remember: true),
      AbdProfile(id: 'p2', name: 'نموذج ب', endpoint: 'https://b', model: 'b', key: 'kb', remember: false),
    ];
    c.activeProfileId = 'p2';
    await c.save();
    final d = await AbdConfig.load();
    // بروفايلان محفوظان + «العبد الافتراضي» الذي يُضاف دائمًا.
    expect(d.profiles.length, 3);
    // البحث بالمعرّف لا بالترتيب: «العبد الافتراضي» قد يأتي أولًا.
    expect(d.profiles.firstWhere((x) => x.id == 'p1').key, 'ka');
    expect(d.profiles.firstWhere((x) => x.id == 'p2').key, '');
    expect(d.activeProfileId, 'p2');
    expect(d.model, 'b');
  });

  test('activate copies profile fields into the config', () {
    final c = AbdConfig();
    final p = AbdProfile(id: 'p1', name: 'x', endpoint: 'https://e', provider: 'gemini', model: 'm', key: 'k', remember: true);
    c.activate(p);
    expect(c.endpoint, 'https://e');
    expect(c.provider, 'gemini');
    expect(c.activeProfileId, 'p1');
  });
}
