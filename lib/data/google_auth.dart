import 'dart:async';

import 'package:google_sign_in/google_sign_in.dart';

import 'drive_types.dart';
import 'sync_client.dart' show SyncException;
import '../core/log.dart';

/// معرّف عميل الويب (serverClientId) من Google Cloud — مشروع 294413080222.
/// عميل Android المسجَّل للحزمة it.plus.asfar.asfar (بصمة SHA-1 من keystore
/// GitHub Actions) لا يُكتب هنا: Google يطابق الحزمة والبصمة تلقائيًا.
const String kGoogleServerClientId = '294413080222-6dch9avv6dnugdkfb1eiam19ajmq4pbm.apps.googleusercontent.com';

/// تسجيل دخول Google الحقيقي عبر حزمة google_sign_in ٧.
/// يفصلها هذا الملف عن محرّك المزامنة حتى يُختبر المحرّك بدون جهاز.
class GoogleSignInProvider implements GoogleAuthProvider {
  GoogleSignInProvider({this.serverClientId = kGoogleServerClientId});

  final String serverClientId;
  bool _ready = false;

  Future<GoogleSignIn> _init() async {
    final g = GoogleSignIn.instance;
    if (!_ready) {
      await g.initialize(serverClientId: serverClientId.isEmpty ? null : serverClientId);
      _ready = true;
    }
    return g;
  }

  Future<GoogleAuthResult> _result(GoogleSignInAccount acc) async {
    var authz = await acc.authorizationClient.authorizationForScopes(const [kDriveScope]);
    authz ??= await acc.authorizationClient.authorizeScopes(const [kDriveScope]);
    return GoogleAuthResult(
      GoogleAccount(acc.id, acc.email, (acc.displayName ?? '').isEmpty ? acc.email : acc.displayName!),
      authz.accessToken,
    );
  }

  @override
  Future<GoogleAuthResult?> signIn() async {
    final g = await _init();
    final GoogleSignInAccount acc;
    try {
      acc = await g.authenticate(scopeHint: const [kDriveScope]);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw SyncException(_explain(e));
    } catch (e) {
      quietCatch(e);
      throw SyncException('تعذر تسجيل الدخول بحساب Google. حاول مرة أخرى.');
    }
    return _result(acc);
  }

  @override
  Future<GoogleAuthResult?> silent() async {
    try {
      final g = await _init();
      final f = g.attemptLightweightAuthentication();
      if (f == null) return null;
      final acc = await f;
      if (acc == null) return null;
      final authz = await acc.authorizationClient.authorizationForScopes(const [kDriveScope]);
      if (authz == null) return null;
      return GoogleAuthResult(
        GoogleAccount(acc.id, acc.email, (acc.displayName ?? '').isEmpty ? acc.email : acc.displayName!),
        authz.accessToken,
      );
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await (await _init()).signOut();
    } catch (e) {
      quietCatch(e);
    }
  }

  String _explain(GoogleSignInException e) {
    switch (e.code) {
      case GoogleSignInExceptionCode.clientConfigurationError:
      case GoogleSignInExceptionCode.providerConfigurationError:
        return 'إعداد Google غير مكتمل على هذا الإصدار من التطبيق (بصمة التطبيق أو معرّف العميل). أبلغ المطوّر.';
      case GoogleSignInExceptionCode.interrupted:
        return 'توقف تسجيل الدخول بحساب Google. حاول مرة أخرى.';
      default:
        return 'تعذر تسجيل الدخول بحساب Google (${e.description ?? e.code.name}).';
    }
  }
}
