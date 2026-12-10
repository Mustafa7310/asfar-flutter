// أنواع مشتركة بين محرّك مزامنة Drive وموفّر تسجيل دخول Google.

/// مزامنة اختيارية عبر Google Drive (مجلد appDataFolder المخفي): نفس النسخة
/// المشفّرة ونفس صيغة حساب أسفر، لكن التخزين في Drive بدل خادم أسفر.
const String kDriveScope = 'https://www.googleapis.com/auth/drive.appdata';

class GoogleAccount {
  final String id, email, name;
  const GoogleAccount(this.id, this.email, this.name);
}

class GoogleAuthResult {
  final GoogleAccount account;
  final String accessToken;
  const GoogleAuthResult(this.account, this.accessToken);
}

/// الواجهة الرقيقة لتسجيل دخول Google، حتى يمكن اختبار المزامنة دون جهاز.
abstract class GoogleAuthProvider {
  /// تسجيل دخول تفاعلي (يفتح نافذة Google).
  Future<GoogleAuthResult?> signIn();

  /// تجديد صامت بلا نافذة، أو null إن كان يحتاج تدخلًا.
  Future<GoogleAuthResult?> silent();

  Future<void> signOut();
}

/// يطلب كلمة مرور التشفير من المستخدم. confirm=true عند إنشاء كلمة جديدة.
abstract class PassphrasePrompt {
  Future<String?> ask({required bool confirm, String? error});
}
