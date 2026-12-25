import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:asfar/data/drive_sync.dart';
import 'package:asfar/data/sync_client.dart' show SyncStorage, MemorySyncStorage;

/// خادم Drive مزيّف: يحاكي appDataFolder، ورفض الكتابة عند تغيّر النسخة (412).
class FakeDrive {
  String? fileId;
  String? etag;
  Map<String, dynamic>? doc;
  int version = 0;
  int posts = 0, patches = 0;
  /// يحاكي كتابة جهاز آخر بين قراءة النسخة والكتابة عليها.
  bool bumpBeforePatch = false;
  final List<String> log = [];

  http.Client client() => MockClient((req) async {
        final url = req.url.toString();
        log.add('${req.method} $url');
        final auth = req.headers['Authorization'];
        if (auth != 'Bearer tok') return http.Response('{"error":"unauth"}', 401);
        if (req.method == 'GET' && url.contains('/drive/v3/files?') && url.contains('spaces=appdata')) {
          final files = fileId == null ? <Map<String, dynamic>>[] : [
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
          etag = '"v${++version}"';
          doc = _body(req.body);
          return http.Response(jsonEncode({'id': fileId, 'version': version}), 200);
        }
        if (req.method == 'PATCH' && url.contains('uploadType=multipart')) {
          patches++;
          if (bumpBeforePatch) {
            bumpBeforePatch = false;
            version++;
          }
          if (req.headers['If-Match'] != '"v$version"') return http.Response('{"error":"precondition"}', 412);
          etag = '"v${++version}"';
          doc = _body(req.body);
          return http.Response(jsonEncode({'id': fileId, 'version': version}), 200);
        }
        return http.Response('{"error":"unhandled $url"}', 400);
      });

  /// يستخرج الجزء الثاني (المحتوى) من multipart/related.
  Map<String, dynamic> _body(String raw) {
    // جسم multipart/related: جزء أول للبيانات الوصفية (name/parents) وجزء ثانٍ للمحتوى.
    final parts = raw.split('\r\n\r\n');
    return jsonDecode(parts.last.split('\r\n--')[0].trim()) as Map<String, dynamic>;
  }
}

class FakeAuth implements GoogleAuthProvider {
  FakeAuth({this.email = 'mustafa@example.com'});
  final String email;
  int signIns = 0, signOuts = 0;
  @override
  Future<GoogleAuthResult?> signIn() async {
    signIns++;
    return GoogleAuthResult(GoogleAccount('g-1', email, 'Mustafa'), 'tok');
  }

  @override
  Future<GoogleAuthResult?> silent() async => GoogleAuthResult(GoogleAccount('g-1', email, 'Mustafa'), 'tok');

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

void main() {
  late MemorySyncStorage a, b;
  late FakeDrive server;

  setUp(() {
    a = MemorySyncStorage();
    b = MemorySyncStorage();
    server = FakeDrive();
  });

  DriveSync mk(MemorySyncStorage st) => DriveSync(st, client: server.client(), auth: FakeAuth());

  test('first connect creates one encrypted file and uploads local data', () async {
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    final d = mk(a);
    final prompt = FakePrompt(['passphrase-1234']);
    await d.connect(prompt);
    expect(d.signedIn, isTrue, reason: d.state.message);
    expect(server.posts, 1);
    expect(server.doc!['payload'], isNotNull);
    // النسخة على Drive مشفّرة: لا يظهر نص البيانات.
    expect(jsonEncode(server.doc), isNot(contains('"t"')));
    expect(prompt.errors.first, isNull);
  });

  test('second device with the same passphrase restores data', () async {
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    await mk(a).connect(FakePrompt(['passphrase-1234']));
    final d2 = mk(b);
    await d2.connect(FakePrompt(['passphrase-1234']));
    expect(d2.signedIn, isTrue, reason: d2.state.message);
    expect(b.data['asfar_saved_v1'], jsonEncode([{'t': 'x'}]));
  });

  test('wrong passphrase is rejected and nothing is overwritten', () async {
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    await mk(a).connect(FakePrompt(['passphrase-1234']));
    final before = jsonEncode(server.doc);
    final d2 = mk(b);
    await d2.connect(FakePrompt(['wrong-pass-9999', 'wrong-pass-8888', 'wrong-pass-7777']));
    expect(d2.signedIn, isFalse);
    expect(server.patches, 0);
    expect(jsonEncode(server.doc), before);
  });

  test('a newer local edit is uploaded as a conditional update', () async {
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'one'}]));
    final d = mk(a);
    await d.connect(FakePrompt(['passphrase-1234']));
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'one'}, {'t': 'two'}]));
    await d.syncNow();
    expect(server.patches, 1);
    expect(server.version, greaterThan(1));
    // جهاز آخر يقرأ النسخة المحدّثة.
    final d2 = mk(b);
    await d2.connect(FakePrompt(['passphrase-1234']));
    expect(b.data['asfar_saved_v1'], jsonEncode([{'t': 'one'}, {'t': 'two'}]));
  });

  test('a stale etag gives a conflict message instead of overwriting', () async {
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'one'}]));
    final d = mk(a);
    await d.connect(FakePrompt(['passphrase-1234']));
    server.bumpBeforePatch = true; // جهاز آخر كتب بين القراءة والكتابة
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'two'}]));
    await d.syncNow();
    expect(d.state.message, contains('جهاز آخر'));
  });

  test('restore uses the saved session silently, and disconnect clears it', () async {
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'x'}]));
    final d = mk(a);
    await d.connect(FakePrompt(['passphrase-1234']));
    final d2 = mk(a);
    await d2.restore();
    expect(d2.signedIn, isTrue);
    await d2.disconnect();
    expect(d2.signedIn, isFalse);
    expect(a.data.containsKey(kDriveSessionKey), isFalse);
    expect(a.data['asfar_saved_v1'], jsonEncode([{'t': 'x'}])); // البيانات المحلية باقية
  });

  test('missing keys on the remote do not delete local data', () async {
    await a.write('asfar_saved_v1', jsonEncode([{'t': 'keep'}]));
    await a.write('asfar_notebook_sync_v1', jsonEncode({'n': 1}));
    final d = mk(a);
    await d.connect(FakePrompt(['passphrase-1234']));
    // جهاز آخر عنده مفتاح واحد فقط.
    final other = MemorySyncStorage();
    await other.write('asfar_saved_v1', jsonEncode([{'t': 'keep'}]));
    final d2 = mk(other);
    await d2.connect(FakePrompt(['passphrase-1234']));
    await d.syncNow();
    expect(a.data['asfar_notebook_sync_v1'], jsonEncode({'n': 1}));
    expect(other.data['asfar_notebook_sync_v1'], jsonEncode({'n': 1}));
  });

  test('local storage type is the shared SyncStorage interface', () {
    final SyncStorage st = MemorySyncStorage();
    expect(st, isNotNull);
  });
}
