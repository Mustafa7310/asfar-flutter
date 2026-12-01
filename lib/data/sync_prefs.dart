import 'package:shared_preferences/shared_preferences.dart';

import 'sync_client.dart';

/// SharedPreferences-backed store. Values are the web's exact strings under the web's key names.
class PrefsSyncStorage implements SyncStorage {
  PrefsSyncStorage(this._p);
  final SharedPreferences _p;

  static Future<PrefsSyncStorage> open() async => PrefsSyncStorage(await SharedPreferences.getInstance());

  @override
  Future<String?> read(String key) async {
    await _p.reload();
    return _p.getString(key);
  }

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      await _p.remove(key);
    } else {
      await _p.setString(key, value);
    }
  }
}
