import 'dart:convert';
import 'dart:io' show GZipCodec;
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Same parameters as the web app's account code (index.html, asfarCloudAccount).
const int kPbkdf2Iterations = 600000;
const int kMinPassword = 10;
const int kMaxEnvelopeBytes = 1048576;

String b64uEnc(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

Uint8List b64uDec(String text) {
  final pad = (4 - text.length % 4) % 4;
  return Uint8List.fromList(base64Url.decode(text + '=' * pad));
}

String newAccountId() {
  final r = Random.secure();
  return b64uEnc(List<int>.generate(16, (_) => r.nextInt(256)));
}

/// Auth value sent to the server plus the raw AES key bytes (kept in memory only).
class DerivedKeys {
  final String auth;
  final Uint8List encKey;
  const DerivedKeys(this.auth, this.encKey);
}

Future<DerivedKeys> _deriveKeysSync(List<String> args) async {
  final password = unorm.nfkc(args[0]);
  final id = args[1];
  final pbkdf2 = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: kPbkdf2Iterations, bits: 256);
  final master = await pbkdf2.deriveKeyFromPassword(password: password, nonce: utf8.encode('asfar-v1:$id'));
  final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
  Future<List<int>> part(String info) async =>
      (await hkdf.deriveKey(secretKey: master, nonce: const <int>[], info: utf8.encode(info))).extractBytes();
  final auth = await part('asfar-v1-auth');
  final enc = await part('asfar-v1-encryption');
  return DerivedKeys(b64uEnc(auth), Uint8List.fromList(enc));
}

/// 600k PBKDF2 rounds are heavy in Dart, so run them off the UI isolate.
Future<DerivedKeys> deriveKeys(String password, String id) =>
    Isolate.run(() => _deriveKeysSync([password, id]));

final _aes = AesGcm.with256bits();
List<int> _aad(String id) => utf8.encode('asfar-personal-v1:$id');

/// entries: web localStorage key -> string value (exactly what the web stores).
Future<Map<String, dynamic>> buildEnvelope(String id, Uint8List encKey, Map<String, String> entries) async {
  final plain = utf8.encode(jsonEncode({'v': 1, 'createdAt': DateTime.now().toUtc().toIso8601String(), 'localStorage': entries}));
  final zipped = GZipCodec().encode(plain);
  final r = Random.secure();
  final iv = List<int>.generate(12, (_) => r.nextInt(256));
  final box = await _aes.encrypt(zipped, secretKey: SecretKey(encKey), nonce: iv, aad: _aad(id));
  return {'v': 1, 'iv': b64uEnc(iv), 'data': b64uEnc([...box.cipherText, ...box.mac.bytes]), 'z': 1};
}

class SyncDecryptError implements Exception {
  final String message;
  SyncDecryptError(this.message);
  @override
  String toString() => message;
}

Future<Map<String, String>> openEnvelope(String id, Uint8List encKey, Map<String, dynamic> env) async {
  if (env['v'] != 1) throw SyncDecryptError('صيغة النسخة غير مدعومة.');
  List<int> bytes;
  try {
    final all = b64uDec(env['data'] as String);
    if (all.length < 16) throw SyncDecryptError('بيانات تالفة.');
    final box = SecretBox(all.sublist(0, all.length - 16),
        nonce: b64uDec(env['iv'] as String), mac: Mac(all.sublist(all.length - 16)));
    bytes = await _aes.decrypt(box, secretKey: SecretKey(encKey), aad: _aad(id));
  } catch (_) {
    throw SyncDecryptError('تعذر فك تشفير النسخة. كلمة المرور أو الحساب غير مطابق.');
  }
  if (env['z'] == 1) bytes = GZipCodec().decode(bytes);
  final parsed = jsonDecode(utf8.decode(bytes));
  if (parsed is! Map || parsed['v'] != 1 || parsed['localStorage'] is! Map) {
    throw SyncDecryptError('محتوى النسخة غير صالح.');
  }
  return {for (final e in (parsed['localStorage'] as Map).entries) e.key as String: e.value as String};
}
