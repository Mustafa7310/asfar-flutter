import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'drive_types.dart';
export 'drive_types.dart';
import 'sync_client.dart' show SyncStorage, SyncException, SyncPhase, SyncState, kSyncKeys;
import 'sync_crypto.dart';
import 'sync_merge.dart';
import '../core/log.dart';

const String kDriveFileName = 'asfar-personal-v1.json';

/// معرّف ثابت داخل التشفير (بدل معرّف الحساب): يسمح بفتح النسخة بكلمة المرور
/// وحدها على أي جهاز.
const String kDriveCryptoId = 'asfar-google-drive-v1';

const String kDriveSessionKey = 'asfar_drive_session_v1';
const String kDriveAccountKey = 'asfar_drive_account_v1';
const String kDriveMetaKey = 'asfar_drive_meta_v1';

class DriveSync {
  DriveSync(this.storage, {required this.auth, http.Client? client, this.timeout = const Duration(seconds: 40)})
      : _http = client ?? http.Client();

  final SyncStorage storage;
  final GoogleAuthProvider auth;
  final http.Client _http;
  final Duration timeout;

  GoogleAccount? account;
  Uint8List? _encKey;
  String? _token;
  String? _fileId;
  String? _etag;
  int _revision = 0;
  bool _hasRemote = false;
  bool _running = false;
  bool _applying = false;
  Timer? _debounce;
  List<String> pendingConflicts = [];

  final _stateCtl = StreamController<SyncState>.broadcast();
  final _changedCtl = StreamController<void>.broadcast();
  SyncState state = const SyncState(SyncPhase.idle, '');

  Stream<SyncState> get states => _stateCtl.stream;
  Stream<void> get dataChanged => _changedCtl.stream;

  /// متصل وجاهز للمزامنة (تسجيل دخول + مفتاح تشفير).
  bool get signedIn => _token != null && account != null && _encKey != null;

  /// مسجّل الدخول بحساب Google لكن يحتاج كلمة المرور (جهاز جديد مثلًا).
  bool get hasAccount => account != null;

  void _emit(SyncPhase p, String m) {
    state = SyncState(p, m, DateTime.now());
    _stateCtl.add(state);
  }

  // ---- Google ----
  Future<void> _persistAccount(GoogleAccount a) async {
    account = a;
    await storage.write(kDriveAccountKey, jsonEncode({'id': a.id, 'email': a.email, 'name': a.name}));
  }

  Future<GoogleAccount?> _loadSavedAccount() async {
    try {
      final raw = await storage.read(kDriveAccountKey);
      if (raw == null) return null;
      final m = jsonDecode(raw);
      if (m is! Map) return null;
      return GoogleAccount('${m['id'] ?? ''}', '${m['email'] ?? ''}', '${m['name'] ?? ''}');
    } catch (e) {
      quietCatch(e);
      return null;
    }
  }

  /// أول اتصال: تسجيل دخول Google، ثم كلمة مرور تشفير (جديدة أو القائمة).
  Future<void> connect(PassphrasePrompt prompt) async {
    if (_running) return;
    _running = true;
    try {
      _emit(SyncPhase.running, 'جارٍ الاتصال بحساب Google…');
      final r = await auth.signIn();
      if (r == null) {
        _emit(SyncPhase.idle, 'أُلغي الاتصال بحساب Google.');
        return;
      }
      _token = r.accessToken;
      await _persistAccount(r.account);
      _emit(SyncPhase.running, 'جارٍ قراءة نسخة Drive…');
      final remote = await _readRemote();
      final exists = remote != null && remote['payload'] is Map;
      // كلمة المرور: إنشاء عند أول مرة، وإدخال عند وجود نسخة سابقة.
      DerivedKeys? keys;
      for (var attempt = 0; attempt < 3 && keys == null; attempt++) {
        final p = await prompt.ask(confirm: !exists, error: attempt == 0 ? null : 'كلمة المرور غير مطابقة للنسخة الموجودة على Drive.');
        if (p == null) {
          _emit(SyncPhase.idle, 'أصبحت المزامنة مع Drive متوقفة. بياناتك على الجهاز كما هي.');
          return;
        }
        final k = await deriveKeys(p, kDriveCryptoId);
        if (!exists) {
          keys = k;
          break;
        }
        try {
          await openEnvelope(kDriveCryptoId, k.encKey, remote['payload'] as Map<String, dynamic>);
          keys = k;
        } on SyncDecryptError {
          continue;
        }
      }
      if (keys == null) {
        _emit(SyncPhase.error, 'تعذر فتح النسخة المشفّرة على Drive. لم يُكتب شيء.');
        return;
      }
      _encKey = keys.encKey;
      await storage.write(kDriveSessionKey, jsonEncode({'email': r.account.email, 'id': r.account.id, 'enc': b64uEnc(keys.encKey)}));
      _running = false;
      await syncNow();
    } on SyncException catch (e) {
      _emit(SyncPhase.error, e.message);
    } on SyncDecryptError catch (e) {
      _emit(SyncPhase.error, e.message);
    } catch (e) {
      quietCatch(e);
      _emit(SyncPhase.error, 'تعذر الاتصال بـ Google Drive. تحقق من الإنترنت. بياناتك على الجهاز كما هي.');
    } finally {
      _running = false;
    }
  }

  /// استعادة جلسة Drive عند الإقلاع (صامتة، بلا نوافذ).
  Future<void> restore() async {
    if (signedIn) return;
    String enc;
    try {
      final raw = await storage.read(kDriveSessionKey);
      if (raw == null) {
        account ??= await _loadSavedAccount();
        return;
      }
      final s = jsonDecode(raw);
      enc = '${s['enc']}';
      if (enc.isEmpty) return;
    } catch (e) {
      quietCatch(e);
      return;
    }
    try {
      final r = await auth.silent();
      if (r == null) {
        account = await _loadSavedAccount();
        _emit(SyncPhase.idle, 'يحتاج Google Drive إلى تأكيد الدخول من شاشة المزامنة.');
        return;
      }
      _token = r.accessToken;
      await _persistAccount(r.account);
      _encKey = b64uDec(enc);
      await syncNow();
    } on SyncException catch (e) {
      _emit(SyncPhase.error, e.message);
    } catch (e) {
      quietCatch(e);
      _emit(SyncPhase.idle, 'ستُستعاد مزامنة Drive عند توفر الاتصال.');
    }
  }

  Future<void> disconnect() async {
    if (_running) throw SyncException('انتظر اكتمال المزامنة.');
    _debounce?.cancel();
    try {
      await auth.signOut();
    } catch (e) {
      quietCatch(e);
    }
    await storage.write(kDriveSessionKey, null);
    await storage.write(kDriveAccountKey, null);
    _token = null;
    _encKey = null;
    account = null;
    _fileId = null;
    _etag = null;
    _revision = 0;
    _hasRemote = false;
    pendingConflicts = [];
    _emit(SyncPhase.idle, 'فُصل Google Drive. بياناتك على هذا الجهاز كما هي.');
  }

  // ---- Drive HTTP ----
  static const _base = 'https://www.googleapis.com/drive/v3/files';
  static const _uploadBase = 'https://www.googleapis.com/upload/drive/v3/files';

  Future<http.Response> _send(Future<http.Response> Function(String token) run) async {
    var token = _token;
    if (token == null) {
      final r = await auth.silent();
      if (r == null) throw SyncException('انتهت جلسة Google. أعد الربط من شاشة المزامنة.');
      _token = token = r.accessToken;
      await _persistAccount(r.account);
    }
    http.Response res;
    try {
      res = await run(token).timeout(timeout);
    } on TimeoutException {
      throw SyncException('انتهت مهلة الاتصال بـ Drive. بياناتك المحلية محفوظة؛ حاول من جديد.');
    } catch (e) {
      quietCatch(e);
      throw SyncException('تعذر الاتصال بـ Google Drive. تحقق من الإنترنت. بياناتك المحلية محفوظة.');
    }
    if (res.statusCode == 401) {
      final r = await auth.silent();
      if (r == null) throw SyncException('انتهت جلسة Google. أعد الربط من شاشة المزامنة.');
      _token = r.accessToken;
      try {
        res = await run(_token!).timeout(timeout);
      } on TimeoutException {
        throw SyncException('انتهت مهلة الاتصال بـ Drive. بياناتك المحلية محفوظة؛ حاول من جديد.');
      }
    }
    if (res.statusCode == 412) throw SyncException('تغيّرت النسخة على Drive من جهاز آخر. ستُعاد المزامنة دون الكتابة فوقها.', 409);
    if (res.statusCode == 403) {
      throw SyncException('رفض Google الوصول إلى Drive. تأكد من السماح بصلاحية التطبيق، ثم أعد المحاولة.');
    }
    if (res.statusCode == 401 || res.statusCode == 404) return res;
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw SyncException('خطأ من Google Drive (${res.statusCode}). بياناتك المحلية محفوظة.');
    }
    return res;
  }

  /// يقرأ ملف النسخة من appDataFolder ويضبط [_fileId] و[_etag] و[_revision].
  Future<Map<String, dynamic>?> _readRemote() async {
    _fileId = null;
    _etag = null;
    _revision = 0;
    _hasRemote = false;
    final q = Uri.encodeQueryComponent("name='$kDriveFileName' and trashed=false");
    final list = await _send((t) => _http.get(
          Uri.parse('$_base?spaces=appdata&pageSize=10&orderBy=createdTime&fields=files(id,name,version)&q=$q'),
          headers: {'Authorization': 'Bearer $t', 'Accept': 'application/json'},
        ));
    if (list.statusCode == 404) return null;
    final lj = jsonDecode(utf8.decode(list.bodyBytes));
    final files = (lj is Map ? lj['files'] : null) as List?;
    if (files == null || files.isEmpty) return null;
    final id = '${(files.first as Map)['id']}';
    if (id.isEmpty || id == 'null') return null;
    // بيانات الملف (لنسخة المزامنة etag) ثم المحتوى.
    final meta = await _send((t) => _http.get(
          Uri.parse('$_base/$id?fields=id,name,version'),
          headers: {'Authorization': 'Bearer $t', 'Accept': 'application/json'},
        ));
    if (meta.statusCode == 404) return null;
    _fileId = id;
    _etag = meta.headers['etag'];
    final mj = jsonDecode(utf8.decode(meta.bodyBytes));
    if (mj is Map && mj['version'] is num) _revision = (mj['version'] as num).toInt();
    final media = await _send((t) => _http.get(
          Uri.parse('$_base/$id?alt=media'),
          headers: {'Authorization': 'Bearer $t', 'Accept': 'application/json'},
        ));
    if (media.statusCode == 404) return null;
    final doc = jsonDecode(utf8.decode(media.bodyBytes));
    if (doc is! Map<String, dynamic>) throw SyncException('نسخة Drive غير مفهومة. لم يُكتب شيء.');
    _hasRemote = doc['payload'] is Map;
    _revision = (doc['revision'] is num) ? (doc['revision'] as num).toInt() : _revision;
    return doc;
  }

  /// يكتب النسخة (إنشاء أول مرة، أو تحديث مشروط بـ etag).
  Future<void> _writeRemote(Map<String, dynamic> doc) async {
    final boundary = 'asfar-${DateTime.now().microsecondsSinceEpoch}';
    final meta = _fileId == null
        ? {'name': kDriveFileName, 'parents': ['appDataFolder']}
        : {'name': kDriveFileName};
    final body = utf8.encode('--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '${jsonEncode(meta)}\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '${jsonEncode(doc)}\r\n'
        '--$boundary--\r\n');
    final headers = <String, String>{
      'Content-Type': 'multipart/related; boundary=$boundary',
      'Accept': 'application/json',
      if (_etag != null) 'If-Match': _etag!,
    };
    final uri = _fileId == null
        ? Uri.parse('$_uploadBase?uploadType=multipart&fields=id,name,version')
        : Uri.parse('$_uploadBase/$_fileId?uploadType=multipart&fields=id,name,version');
    final res = await _send((t) => _fileId == null
        ? _http.post(uri, headers: {...headers, 'Authorization': 'Bearer $t'}, body: body)
        : _http.patch(uri, headers: {...headers, 'Authorization': 'Bearer $t'}, body: body));
    final j = jsonDecode(utf8.decode(res.bodyBytes));
    if (j is Map) {
      if (j['id'] != null) _fileId = '${j['id']}';
      if (j['version'] is num) _revision = (j['version'] as num).toInt();
    }
    _etag = res.headers['etag'] ?? _etag;
    _hasRemote = true;
  }

  // ---- merge / sync ----
  bool _valid(String k, Object? v) {
    if (v is! String) return false;
    if (k == 'asfar_notebook_bubble41' || k == 'asfar_assistant_bubble39') return v.length < 200;
    try {
      jsonDecode(v);
      return true;
    } catch (e) {
      quietCatch(e);
      return false;
    }
  }

  Map<String, Object?> _parse(Map<String, String> entries) {
    final out = <String, Object?>{};
    for (final e in entries.entries) {
      if (!kSyncKeys.contains(e.key)) continue;
      if (!_valid(e.key, e.value)) throw SyncException('بيانات شخصية غير صالحة: ${e.key}؛ لم تُستبدل النسخة.');
      out[e.key] = _plain(e.key) ? e.value : jsonDecode(e.value);
    }
    return out;
  }

  static bool _plain(String k) => k == 'asfar_notebook_bubble41' || k == 'asfar_assistant_bubble39';

  Map<String, String> _strings(Map<String, Object?> parsed) =>
      {for (final e in parsed.entries) e.key: _plain(e.key) ? e.value as String : jsonEncode(e.value)};

  Future<Map<String, dynamic>> _meta() async {
    try {
      final d = jsonDecode(await storage.read(kDriveMetaKey) ?? '{}');
      return d is Map<String, dynamic> ? d : {};
    } catch (e) {
      quietCatch(e);
      return {};
    }
  }

  Future<Map<String, String>> _readLive() async {
    final out = <String, String>{};
    for (final k in kSyncKeys) {
      final v = await storage.read(k);
      if (v != null) out[k] = v;
    }
    return out;
  }

  Future<void> _applyLocal(Map<String, String> local, Map<String, String> next) async {
    var changed = false;
    _applying = true;
    try {
      for (final k in kSyncKeys) {
        final n = next[k], l = local[k];
        if (n == l) continue;
        await storage.write(k, n);
        changed = true;
      }
    } finally {
      _applying = false;
    }
    if (changed) _changedCtl.add(null);
  }

  /// بعد أي كتابة محلية لمفتاح مُزامَن (تأخير 1.8 ثانية كما في الموقع).
  void scheduleSync() {
    if (_applying || !signedIn) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1800), () => syncNow());
  }

  Future<void> syncNow() async {
    if (_running || !signedIn) return;
    _running = true;
    _emit(SyncPhase.running, 'جارٍ المزامنة مع Google Drive…');
    try {
      final remote = await _readRemote();
      final payload = remote?['payload'];
      final remoteStrings =
          payload is Map<String, dynamic> ? await openEnvelope(kDriveCryptoId, _encKey!, payload) : <String, String>{};
      final local = await _readLive();
      final meta = await _meta();
      final prior = meta['entries'];
      final baseParsed = prior is Map ? Map<String, Object?>.from(prior) : <String, Object?>{};
      final localParsed = _parse(local), remoteParsed = _parse(remoteStrings);
      final conflicts = <String>[];
      final merged = <String, Object?>{};
      for (final k in {...baseParsed.keys, ...localParsed.keys, ...remoteParsed.keys}) {
        if (!kSyncKeys.contains(k)) continue;
        final v = mergeSync(baseParsed.containsKey(k) ? baseParsed[k] : kMissing,
            localParsed.containsKey(k) ? localParsed[k] : kMissing, remoteParsed.containsKey(k) ? remoteParsed[k] : kMissing, conflicts, '/$k');
        if (v != kMissing) merged[k] = v;
      }
      final mergedStrings = _strings(merged);
      await _applyLocal(local, mergedStrings);
      pendingConflicts = conflicts;
      if (conflicts.isNotEmpty) {
        _emit(SyncPhase.conflicts, 'تم استرجاع البيانات غير المتعارضة. تبقّت تغييرات مختلفة تحتاج حل تعارض؛ لم نكتب فوق نسخة Drive.');
        return;
      }
      await _upload(remoteStrings, mergedStrings);
    } on SyncException catch (e) {
      _emit(SyncPhase.error, e.status == 409 ? 'تغيّرت نسخة Drive على جهاز آخر. ستُعاد المزامنة دون الكتابة فوقها.' : 'لم تتم المزامنة؛ بيانات الجهاز محفوظة. ${e.message}');
    } on SyncDecryptError catch (e) {
      _emit(SyncPhase.error, e.message);
    } catch (e) {
      quietCatch(e);
      _emit(SyncPhase.error, 'لم تتم المزامنة؛ بيانات الجهاز محفوظة.');
    } finally {
      _running = false;
    }
  }

  Future<void> _upload(Map<String, String> remoteStrings, Map<String, String> mergedStrings) async {
    final full = <String, String>{
      for (final e in remoteStrings.entries) if (!kSyncKeys.contains(e.key)) e.key: e.value,
      ...mergedStrings,
    };
    var same = _hasRemote;
    for (final k in kSyncKeys) {
      if (remoteStrings[k] != mergedStrings[k]) same = false;
    }
    var revision = _revision;
    if (!same) {
      final env = await buildEnvelope(kDriveCryptoId, _encKey!, full);
      final envSize = utf8.encode(jsonEncode(env)).length;
      if (envSize > kMaxEnvelopeBytes) {
        throw SyncException('تجاوزت البيانات الشخصية ١ ميجابايت بعد التشفير (${(envSize / 1024).round()} ك.ب). '
            'لم تُحذف بياناتك الأصلية. قلّل الصور أو النصوص الكبيرة ثم أعد المحاولة.');
      }
      revision += 1;
      await _writeRemote({
        'v': 1,
        'revision': revision,
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
        'payload': env,
      });
    }
    await storage.write(kDriveMetaKey, jsonEncode({'revision': revision, 'entries': _parse(mergedStrings)}));
    pendingConflicts = [];
    _emit(SyncPhase.done, 'تمت المزامنة مع Google Drive');
  }

  /// بعد التعارض: اعتبر نسخة هذا الجهاز أو نسخة Drive، مع دمج الباقي.
  Future<void> resolveConflicts({required bool preferRemote}) async {
    if (_running || !signedIn) return;
    _running = true;
    try {
      final remote = await _readRemote();
      final payload = remote?['payload'];
      final remoteStrings =
          payload is Map<String, dynamic> ? await openEnvelope(kDriveCryptoId, _encKey!, payload) : <String, String>{};
      final local = await _readLive();
      final rp = _parse(remoteStrings), lp = _parse(local);
      final out = <String, Object?>{};
      for (final k in {...lp.keys, ...rp.keys}) {
        if (!lp.containsKey(k)) {
          out[k] = rp[k];
        } else if (!rp.containsKey(k)) {
          out[k] = lp[k];
        } else if (_plain(k)) {
          out[k] = preferRemote ? rp[k] : lp[k];
        } else {
          out[k] = resolveMerge(lp[k], rp[k], preferRemote);
        }
      }
      final strings = _strings(out);
      await _applyLocal(local, strings);
      await _upload(remoteStrings, strings);
    } on SyncException catch (e) {
      _emit(SyncPhase.error, e.message);
    } on SyncDecryptError catch (e) {
      _emit(SyncPhase.error, e.message);
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _debounce?.cancel();
    _stateCtl.close();
    _changedCtl.close();
    _http.close();
  }
}
