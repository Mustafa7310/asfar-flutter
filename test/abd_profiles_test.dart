import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:asfar/screens/abd.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('old single connection migrates into one active profile', () async {
    SharedPreferences.setMockInitialValues({
      'asfar_ai_config_v2': '{"endpoint":"https://x/v1/chat/completions","model":"m1","remember":true,"provider37":"openai"}',
      'asfar_ai_key_v1': 'k1',
    });
    final c = await AbdConfig.load();
    expect(c.profiles.length, 1);
    expect(c.activeProfileId, c.profiles.first.id);
    expect(c.profiles.first.name, 'm1');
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
    expect(d.profiles.length, 2);
    expect(d.profiles[0].key, 'ka');
    expect(d.profiles[1].key, '');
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
