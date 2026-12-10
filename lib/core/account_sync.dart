import '../data/sync_client.dart';
import '../data/sync_prefs.dart';
import 'drive_account.dart';

/// The app's single AsfarSync instance (account + encrypted sync, web 0.11.0 protocol).
/// Opened once at startup; screens call [poke] after writing a synced key and listen
/// to `instance.dataChanged` (via Personal.bump) to reload from storage.
class AccountSync {
  AccountSync._();

  static AsfarSync? instance;

  static Future<AsfarSync> open() async {
    final i = instance;
    if (i != null) return i;
    final s = AsfarSync(await PrefsSyncStorage.open());
    instance = s;
    // استعادة الجلسة المحفوظة (تسجيل دخول صامت) دون حجب الإقلاع.
    s.restore();
    return s;
  }

  /// Call after any local write to a synced key (debounced 1.8s like the page).
  static void poke() {
    instance?.scheduleSync();
    DriveAccount.poke();
  }
}
