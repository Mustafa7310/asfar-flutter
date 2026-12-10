import '../data/drive_sync.dart';
import '../data/google_auth.dart';
import '../data/sync_prefs.dart';

/// نسخة واحدة من مزامنة Google Drive (اختيارية). تُفتح عند الإقلاع وتستعيد
/// جلستها بصمت إن كان المستخدم قد ربطها سابقًا.
class DriveAccount {
  DriveAccount._();

  static DriveSync? instance;

  static Future<DriveSync> open() async {
    final i = instance;
    if (i != null) return i;
    final s = DriveSync(await PrefsSyncStorage.open(), auth: GoogleSignInProvider());
    instance = s;
    s.restore();
    return s;
  }

  /// بعد أي كتابة محلية لمفتاح مُزامَن (تأخير داخلي ١.٨ ثانية).
  static void poke() => instance?.scheduleSync();
}
