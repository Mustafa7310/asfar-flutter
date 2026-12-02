import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:asfar/data/sync_client.dart';
import 'package:asfar/data/sync_crypto.dart';
import 'package:asfar/data/sync_merge.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-process mock of the worker: users, tokens, one sync slot with compare-and-swap revision.
class MockWorker {
  late HttpServer server;
  final users = <String, Map<String, dynamic>>{}; // id -> {auth,name,username}
  final tokens = <String, String>{}; // token -> id
  final sync = <String, Map<String, dynamic>>{}; // id -> {revision,payload}
  int requests = 0;
  Future<String> start() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((req) async {
      requests++;
      final body = await utf8.decoder.bind(req).join();
      final j = body.isEmpty ? <String, dynamic>{} : jsonDecode(body) as Map<String, dynamic>;
      void send(int code, Object o) {
        req.response.statusCode = code;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(o));
        req.response.close();
      }

      final tok = (req.headers.value('authorization') ?? '').replaceFirst('Bearer ', '');
      final me = tokens[tok];
      switch ('${req.method} ${req.uri.path}') {
        case 'POST /v1/register':
          if (users.values.any((u) => u['username'] == j['username'])) return send(409, {'error': 'taken'});
          users[j['id']] = {'auth': j['auth'], 'name': j['name'], 'username': j['username']};
          final t = 't${tokens.length}';
          tokens[t] = j['id'];
          return send(200, {'token': t, 'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000});
        case 'POST /v1/resolve':
          final e = users.entries.where((u) => u.value['username'] == j['username']);
          return e.isEmpty ? send(404, {}) : send(200, {'id': e.first.key});
        case 'POST /v1/login':
          if (users[j['id']]?['auth'] != j['auth']) return send(401, {});
          final t = 't${tokens.length}';
          tokens[t] = j['id'];
          return send(200, {'token': t, 'expiresAt': DateTime.now().millisecondsSinceEpoch + 3600000});
        case 'GET /v1/profile':
          if (me == null) return send(401, {});
          return send(200, {'name': users[me]!['name'], 'username': users[me]!['username']});
        case 'GET /v2/sync':
          if (me == null) return send(401, {});
          return send(200, sync[me] ?? {'revision': 0, 'payload': null});
        case 'POST /v2/sync':
          if (me == null) return send(401, {});
          final cur = (sync[me]?['revision'] as int?) ?? 0;
          if (j['revision'] != cur) return send(409, {});
          sync[me] = {'revision': cur + 1, 'payload': j['payload']};
          return send(200, {'revision': cur + 1});
        case 'POST /v1/logout':
          tokens.remove(tok);
          return send(200, {});
      }
      send(404, {});
    });
    return 'http://127.0.0.1:${server.port}';
  }
}

void main() {
  test('crypto matches the web app (vector made with WebCrypto)', () async {
    final v = jsonDecode(File('test/vector.json').readAsStringSync()) as Map<String, dynamic>;
    final k = await deriveKeys(v['pw'], v['id']);
    expect(k.auth, v['auth']);
    expect(b64uEnc(k.encKey), v['key']);
    final entries = await openEnvelope(v['id'], k.encKey, Map<String, dynamic>.from(v['env']));
    expect(entries['asfar_saved_v1'], '{"a":1}');
    final back = await openEnvelope(v['id'], k.encKey, await buildEnvelope(v['id'], k.encKey, entries));
    expect(back, entries);
    expect(() => openEnvelope('other', k.encKey, Map<String, dynamic>.from(v['env'])), throwsA(isA<SyncDecryptError>()));
  }, timeout: const Timeout(Duration(minutes: 3)));

  group('merge', () {
    List<String> c() => [];
    test('local only / remote only / delete vs edit', () {
      final base = {'a': 1, 'b': 2};
      expect(mergeSync(base, {'a': 1, 'b': 2, 'c': 3}, base, c(), ''), {'a': 1, 'b': 2, 'c': 3});
      expect(mergeSync(base, {'a': 1}, {'a': 1, 'b': 5}, c(), ''), {'a': 1, 'b': 5}); // edit beats delete
      expect(mergeSync(base, {'a': 1}, base, c(), ''), {'a': 1}); // plain delete
    });
    test('timestamp fields take newer', () {
      final cf = c();
      final r = mergeSync({'x': {'updatedAt': '2026-01-01', 't': 'a'}}, {'x': {'updatedAt': '2026-02-01', 't': 'a'}},
          {'x': {'updatedAt': '2026-03-01', 't': 'a'}}, cf, '') as Map;
      expect((r['x'] as Map)['updatedAt'], '2026-03-01');
      expect(cf, isEmpty);
    });
    test('notebook same-note edits merge both texts', () {
      final cf = c();
      final base = {kNotebookKey: {'n1': {'title': 'T', 'body': 'hello world of notes here and more'}}};
      final l = {kNotebookKey: {'n1': {'title': 'T', 'body': 'hello world of notes here and more LOCAL'}}};
      final r = {kNotebookKey: {'n1': {'title': 'T', 'body': 'hello world of notes here and more REMOTE'}}};
      final m = mergeSync(base, l, r, cf, '') as Map;
      expect(((m[kNotebookKey] as Map)['n1'] as Map)['body'], 'hello world of notes here and more LOCAL\n\n REMOTE');
      expect(cf, isEmpty);
    });
    test('non-notebook edits on both sides are a conflict (local kept)', () {
      final cf = c();
      final m = mergeSync({'k': 'a'}, {'k': 'b'}, {'k': 'c'}, cf, '/asfar_verse_notes_v1') as Map;
      expect(m['k'], 'b');
      expect(cf, ['/asfar_verse_notes_v1/k']);
    });
    test('resolveMerge unions maps and id lists', () {
      final r = resolveMerge({'a': 1, 'l': [{'id': 1, 'v': 'x'}]}, {'b': 2, 'l': [{'id': 1, 'v': 'y'}, {'id': 2}]}, true) as Map;
      expect(r['a'], 1);
      expect(r['b'], 2);
      expect((r['l'] as List).length, 2);
      expect(((r['l'] as List)[0] as Map)['v'], 'y');
    });
  });

  group('client against mock worker', () {
    late MockWorker w;
    late String url;
    setUp(() async {
      w = MockWorker();
      url = await w.start();
    });
    tearDown(() => w.server.close(force: true));

    test('register, sync up, second device pulls, edits merge, foreign keys survive', () async {
      final s1 = MemorySyncStorage()..data['asfar_saved_v1'] = '{"folders":["f"]}';
      final a = AsfarSync(s1, baseUrl: url);
      await a.register(name: 'م', username: 'tester_1', password: 'correct horse battery');
      expect(a.state.phase, SyncPhase.done);
      expect(w.sync.values.single['revision'], 1);

      // Simulate the web adding a key we do not know about, by re-encrypting the payload.
      final id = a.account!.id;
      final keys = await deriveKeys('correct horse battery', id);
      var cur = await openEnvelope(id, keys.encKey, Map<String, dynamic>.from(w.sync[id]!['payload']));
      cur = {...cur, 'asfar_prefs_v1': '{"x":1}'};
      w.sync[id] = {'revision': 2, 'payload': await buildEnvelope(id, keys.encKey, cur)};

      final s2 = MemorySyncStorage();
      final b = AsfarSync(s2, baseUrl: url);
      await b.login(username: 'tester_1', password: 'correct horse battery');
      expect(s2.data['asfar_saved_v1'], '{"folders":["f"]}');

      // device 2 adds a note, device 1 adds a saved list; both reach each other
      s2.data['asfar_verse_notes_v1'] = '{"gen.1.1":"note2"}';
      await b.syncNow();
      s1.data['asfar_saved_v1'] = '{"folders":["f","g"]}';
      await a.syncNow();
      expect(s1.data['asfar_verse_notes_v1'], '{"gen.1.1":"note2"}');
      await b.syncNow();
      expect(s2.data['asfar_saved_v1'], '{"folders":["f","g"]}');

      final fin = await openEnvelope(id, keys.encKey, Map<String, dynamic>.from(w.sync[id]!['payload']));
      expect(fin['asfar_prefs_v1'], '{"x":1}');
      expect(w.requests, lessThan(40));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('session persists: a fresh client restores sign-in without the password', () async {
      final s1 = MemorySyncStorage();
      final a = AsfarSync(s1, baseUrl: url);
      await a.register(name: 'م', username: 'restorer_1', password: 'correct horse battery');
      expect(a.signedIn, isTrue);
      expect(s1.data[kSessionKey], isNotNull);

      // App restart: a brand-new client over the same storage signs in silently.
      final b = AsfarSync(s1, baseUrl: url);
      expect(b.signedIn, isFalse);
      await b.restore();
      expect(b.signedIn, isTrue);
      expect(b.account!.username, 'restorer_1');

      // After logout the session is gone: restore does nothing.
      await b.logout();
      expect(s1.data[kSessionKey], isNull);
      final c = AsfarSync(s1, baseUrl: url);
      await c.restore();
      expect(c.signedIn, isFalse);
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('wrong password fails, taken username is rejected', () async {
      final a = AsfarSync(MemorySyncStorage(), baseUrl: url);
      await a.register(name: 'x', username: 'dup_user', password: 'correct horse battery');
      final b = AsfarSync(MemorySyncStorage(), baseUrl: url);
      expect(() => b.login(username: 'dup_user', password: 'wrong password here'), throwsA(isA<SyncException>()));
      expect(() => b.register(name: 'y', username: 'dup_user', password: 'correct horse battery'), throwsA(isA<SyncException>()));
      expect(() => b.register(name: 'y', username: 'x', password: 'short'), throwsA(isA<SyncException>()));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('conflict pauses upload; resolve uploads; logout stashes and clears', () async {
      final s1 = MemorySyncStorage()..data['asfar_verse_notes_v1'] = '{"v":"one"}';
      final a = AsfarSync(s1, baseUrl: url);
      await a.register(name: 'x', username: 'conf_user', password: 'correct horse battery');
      final s2 = MemorySyncStorage();
      final b = AsfarSync(s2, baseUrl: url);
      await b.login(username: 'conf_user', password: 'correct horse battery');
      s1.data['asfar_verse_notes_v1'] = '{"v":"A"}';
      await a.syncNow();
      s2.data['asfar_verse_notes_v1'] = '{"v":"B"}';
      await b.syncNow();
      expect(b.state.phase, SyncPhase.conflicts);
      expect(w.sync[a.account!.id]!['revision'], 2);
      await b.resolveConflicts(preferRemote: true);
      expect(s2.data['asfar_verse_notes_v1'], '{"v":"A"}');
      await b.logout();
      expect(s2.data['asfar_verse_notes_v1'], isNull);
      expect(s2.data['asfar_android_stash_v1:${a.account!.id}'], contains('"v\\":\\"A'));
      expect(s2.data['asfar_personal_owner_v1'], 'guest');
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('over 1 MB is refused, nothing uploaded', () async {
      final s = MemorySyncStorage();
      final a = AsfarSync(s, baseUrl: url);
      await a.register(name: 'x', username: 'big_user', password: 'correct horse battery');
      final rnd = Random(1);
      s.data['asfar_verse_notes_v1'] = jsonEncode({'n': base64.encode(List.generate(1600000, (_) => rnd.nextInt(256)))});
      await a.syncNow();
      expect(a.state.phase, SyncPhase.error);
      expect(w.sync.values.length, 1);
      expect(w.sync.values.single['revision'], 1);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
