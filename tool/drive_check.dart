// فحص محرّك مزامنة Drive مقابل خادم Drive مزيّف، بلا جهاز وبلا واجهة (dev only).
// نفس الحالات موجودة في test/drive_sync_test.dart وتعمل على CI.
// للتشغيل محليًا: انسخ .dart_tool/package_config.json إلى .dart_tool/pc_stub.json
// واجعل مدخل flutter فيه يشير إلى بديل مصغّر يعرّف kDebugMode وdebugPrint، ثم:
//   dart --packages=.dart_tool/pc_stub.json tool/drive_check.dart
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:asfar/data/drive_sync.dart';
import 'package:asfar/data/sync_client.dart' show SyncStorage, MemorySyncStorage;

var _fails = 0, _passes = 0;

void check(bool ok, String what, [String? detail]) {
  if (ok) {
    _passes++;
  } else {
    _fails++;
    print('FAIL: $what${detail == null ? '' : '  ($detail)'}');
  }
}

Future<void> run(String name, Future<void> Function() body) async {
  try {
    await body();
    print('ok   $name');
  } catch (e) {
    _fails++;
    print('FAIL $name: $e');
  }
}

/// خادم Drive مزيّف: appDataFolder، ورفض الكتابة عند تغيّر النسخة (412).
class FakeDrive {
  String? fileId;
  Map<String, dynamic>? doc;
  int version = 0;
  int posts = 0, patches = 0;
  /// يحاكي كتابة جهاز آخر بين قراءة النسخة والكتابة عليها.
  bool bumpBeforePatch = false;

  http.Client client() => MockClient((req) async {
        final url = req.url.toString();
        if (req.headers['Authorization'] != 'Bearer tok') return http.Response('{"error":"unauth"}', 401);
        if (req.method == 'GET' && url.contains('/drive/v3/files?') && url.contains('spaces=appdata')) {
          final files = fileId == null
              ? <Map<String, dynamic>>[]
              : [
                  {'id': fileId, 'name': kDriveFileName, 'version': version}
                ];
          return http.Response(jsonEncode({'files': files}), 200);
        }
        if (req.method == 'GET' && url.contains('fields=id,name,version')) {
          if (fileId == null) return http.Response('{"error":"nf"}', 404);
          return http.Response(jsonEncode({'id': fileId, 'name': kDriveFileName, 'version': version}), 200,
              headers: {'etag': '"v$version"'});
        }
        if (req.method == 'GET' && url.contains('alt=media')) {
          if (doc == null) return http.Response('{"error":"nf"}', 404);
          return http.Response(jsonEncode(doc), 200);
        }
        if (req.method == 'POST' && url.contains('uploadType=multipart')) {
          posts++;
          if (fileId != null) return http.Response('{"error":"exists"}', 400);
          fileId = 'file-1';
          doc = _body(req.body);
          version++;
          return http.Response(jsonEncode({'id': fileId, 'version': version}), 200);
        }
        if (req.method == 'PATCH' && url.contains('uploadType=multipart')) {
          patches++;
          if (bumpBeforePatch) {
            bumpBeforePatch = false;
            version++;
          }
          if (req.headers['If-Match'] != '"v$version"') return http.Response('{"error":"precondition"}', 412);
          doc = _body(req.body);
          version++;
          return http.Response(jsonEncode({'id': fileId, 'version': version}), 200);
        }
        return http.Response('{"error":"unhandled $url"}', 400);
      });

  /// محتوى الملف من multipart/related: [0] الحد+الترويسة، [1] بيانات الملف، [2] المحتوى.
  Map<String, dynamic> _body(String raw) {
    final parts = raw.split('\r\n\r\n');
    return jsonDecode(parts[2].split('\r\n--')[0].trim()) as Map<String, dynamic>;
  }
}

class FakeAuth implements GoogleAuthProvider {
  int signIns = 0, signOuts = 0;
  @override
  Future<GoogleAuthResult?> signIn() async {
    signIns++;
    return GoogleAuthResult(const GoogleAccount('g-1', 'mustafa@example.com', 'Mustafa'), 'tok');
  }

  @override
  Future<GoogleAuthResult?> silent() async =>
      GoogleAuthResult(const GoogleAccount('g-1', 'mustafa@example.com', 'Mustafa'), 'tok');

  @override
  Future<void> signOut() async => signOuts++;
}

class FakePrompt implements PassphrasePrompt {
  FakePrompt(this.answers);
  final List<String?> answers;
  int calls = 0;
  final List<String?> errors = [];
  @override
  Future<String?> ask({required bool confirm, String? error}) async {
    errors.add(error);
    return calls < answers.length ? answers[calls++] : null;
  }
}

late MemorySyncStorage a, b;
late FakeDrive server;

DriveSync mk(MemorySyncStorage st) => DriveSync(st, client: server.client(), auth: FakeAuth());

void reset() {
  a = MemorySyncStorage();
  b = MemorySyncStorage();
  server = FakeDrive();
}

Future<void> main() async {
  await run('first connect creates one encrypted file and uploads local data', () async {
    reset();
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    final d = mk(a);
    final prompt = FakePrompt(['passphrase-1234']);
    await d.connect(prompt);
    check(d.signedIn, 'signed in', d.state.message);
    check(server.posts == 1, 'one create', '${server.posts}');
    check(server.doc?['payload'] != null, 'payload present');
    check(!jsonEncode(server.doc).contains('"t"'), 'payload is encrypted');
    check(prompt.errors.first == null, 'no error shown first');
  });

  await run('second device with the same passphrase restores data', () async {
    reset();
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    await mk(a).connect(FakePrompt(['passphrase-1234']));
    final d2 = mk(b);
    await d2.connect(FakePrompt(['passphrase-1234']));
    check(d2.signedIn, 'second device signed in', d2.state.message);
    check(b.data['asfar_saved_v1'] == jsonEncode([{'t': 'x'}]), 'restored data');
  });

  await run('wrong passphrase is rejected and nothing is overwritten', () async {
    reset();
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    await mk(a).connect(FakePrompt(['passphrase-1234']));
    final before = jsonEncode(server.doc);
    final d2 = mk(b);
    await d2.connect(FakePrompt(['wrong-pass-9999', 'wrong-pass-8888', 'wrong-pass-7777']));
    check(!d2.signedIn, 'not signed in with wrong passphrase');
    check(server.patches == 0, 'no write on wrong passphrase', '${server.patches}');
    check(jsonEncode(server.doc) == before, 'remote untouched');
  });

  await run('a newer local edit is uploaded as a conditional update', () async {
    reset();
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'one'}]));
    final d = mk(a);
    await d.connect(FakePrompt(['passphrase-1234']));
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'one'}, {'t': 'two'}]));
    await d.syncNow();
    check(server.patches == 1, 'one conditional update', '${server.patches}');
    check(server.version > 1, 'version advanced');
    final d2 = mk(b);
    await d2.connect(FakePrompt(['passphrase-1234']));
    check(b.data['asfar_saved_v1'] == jsonEncode([{'t': 'one'}, {'t': 'two'}]), 'second device sees update');
  });

  await run('a stale etag gives a conflict message instead of overwriting', () async {
    reset();
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'one'}]));
    final d = mk(a);
    await d.connect(FakePrompt(['passphrase-1234']));
    server.bumpBeforePatch = true; // جهاز آخر كتب بين القراءة والكتابة
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'two'}]));
    await d.syncNow();
    check(d.state.message.contains('جهاز آخر'), 'conflict message', d.state.message);
  });

  await run('restore uses the saved session silently, and disconnect clears it', () async {
    reset();
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    await mk(a).connect(FakePrompt(['passphrase-1234']));
    final d2 = mk(a);
    await d2.restore();
    check(d2.signedIn, 'restored session');
    await d2.disconnect();
    check(!d2.signedIn, 'disconnected');
    check(!a.data.containsKey(kDriveSessionKey), 'session cleared');
    check(a.data['asfar_saved_v1'] == jsonEncode([{'t': 'x'}]), 'local data kept');
  });

  await run('missing keys on the remote do not delete local data', () async {
    reset();
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'keep'}]));
    await a.write('asfar_notebook_sync_v1', jsonEncode({'n': 1}));
    final d = mk(a);
    await d.connect(FakePrompt(['passphrase-1234']));
    final other = MemorySyncStorage();
    await other.write('asfar_saved_v1', jsonEncode([{'t': 'keep'}]));
    final d2 = mk(other);
    await d2.connect(FakePrompt(['passphrase-1234']));
    await d.syncNow();
    check(a.data['asfar_notebook_sync_v1'] == jsonEncode({'n': 1}), 'key kept on device A');
    check(other.data['asfar_notebook_sync_v1'] == jsonEncode({'n': 1}), 'key arrived on device B');
  });

  await run('storage contract', () async {
    final SyncStorage st = MemorySyncStorage();
    await st.write('k', 'v');
    check(await st.read('k') == 'v', 'storage read/write');
  });

  print('---');
  print('passed: $_passes   failed: $_fails');
  if (_fails > 0) throw StateError('فشل الفحص');
}
