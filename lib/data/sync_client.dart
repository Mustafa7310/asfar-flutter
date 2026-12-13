import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'sync_crypto.dart';
import 'sync_merge.dart';
import '../core/log.dart';

/// Worker used by the web app (free Cloudflare Workers + D1). Same value as API_BASE in index.html.
const String kAsfarApiBase = 'https://asfar-auth-staging.m21884621-4e8.workers.dev';

/// Keys this client syncs, with the web app's exact localStorage names and value formats.
/// Every other key already in the account payload is carried through untouched.
const List<String> kSyncKeys = [
  'asfar_verse_highlights_v1',
  'asfar_verse_notes_v1',
  'asfar_verse_note_dates_v1',
  'asfar_verse_note_topics_v1',
  'asfar_verse_note_kinds_v1',
  'asfar_saved_v1',
  kNotebookKey,
  'asfar_notebook_bubble41',
  'asfar_assistant_bubble39',
  'asfar_ai_history_v1',
  'asfar_ai_preferences',
  'asfar_ai_tools_v1',
  'asfar_ai_yt_channels_v1',
];
const Set<String> _plainKeys = {'asfar_notebook_bubble41', 'asfar_assistant_bubble39'};

const String kSyncMetaKey = 'asfar_sync_meta_v1';
const String kAccountKey = 'asfar_cloud_account_v1';
const String kOwnerKey = 'asfar_personal_owner_v1';
/// Stored silent-relogin material (id + derived auth key + encryption key) so the app
/// stays signed in across restarts (user edit, Part 3 item 7). Cleared on logout.
const String kSessionKey = 'asfar_cloud_session_v2';
String _stashKey(String id) => 'asfar_android_stash_v1:$id';

/// Key/value store holding values as strings, in the web's formats. The app supplies
/// a SharedPreferences-backed one (sync_prefs.dart); tests use a map.
abstract class SyncStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String? value); // null removes
}

class MemorySyncStorage implements SyncStorage {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      data.remove(key);
    } else {
      data[key] = value;
    }
  }
}

class SyncException implements Exception {
  final String message;
  final int? status;
  SyncException(this.message, [this.status]);
  @override
  String toString() => message;
}

enum GuestChoice { copy, discard, cancel }

class AccountInfo {
  final String id, name, username;
  const AccountInfo(this.id, this.name, this.username);
}

enum SyncPhase { idle, running, done, conflicts, error }

class SyncState {
  final SyncPhase phase;
  final String message;
  final DateTime? at;
  const SyncState(this.phase, this.message, [this.at]);
}

class AsfarSync {
  AsfarSync(this.storage, {String? baseUrl, http.Client? client, this.timeout = const Duration(seconds: 25)})
      : baseUrl = baseUrl ?? kAsfarApiBase,
        _http = client ?? http.Client();

  final SyncStorage storage;
  final String baseUrl;
  final http.Client _http;
  final Duration timeout;

  String? _token;
  Uint8List? _encKey;
  int _expiresAt = 0;
  AccountInfo? account;
  bool _running = false;
  bool _applying = false;
  Timer? _debounce;
  List<String> pendingConflicts = [];

  final _stateCtl = StreamController<SyncState>.broadcast();
  final _changedCtl = StreamController<void>.broadcast();
  SyncState state = const SyncState(SyncPhase.idle, '');

  Stream<SyncState> get states => _stateCtl.stream;

  /// Fires after remote data was written into local storage; screens reload from it.
  Stream<void> get dataChanged => _changedCtl.stream;
  bool get signedIn => _token != null && account != null;

  void _emit(SyncPhase p, String m) {
    state = SyncState(p, m, DateTime.now());
    _stateCtl.add(state);
  }

  // ---- HTTP ----
  Future<Map<String, dynamic>> _api(String method, String path, [Object? body]) async {
    final uri = Uri.parse('$baseUrl$path');
    final headers = {'Accept': 'application/json', if (body != null) 'Content-Type': 'application/json', if (_token != null) 'Authorization': 'Bearer $_token'};
    http.Response res;
    try {
      final enc = body == null ? null : jsonEncode(body);
      res = await (method == 'GET' ? _http.get(uri, headers: headers) : _http.post(uri, headers: headers, body: enc)).timeout(timeout);
    } on TimeoutException {
      throw SyncException('انتهت مهلة الاتصال بالخادم. بياناتك المحلية محفوظة؛ حاول من جديد.');
    } catch (_) {
      throw SyncException('تعذر الاتصال بالخادم. تحقق من الإنترنت. بياناتك المحلية محفوظة.');
    }
    Map<String, dynamic>? data;
    try {
      final d = jsonDecode(utf8.decode(res.bodyBytes));
      if (d is Map<String, dynamic>) data = d;
    } catch (e) { quietCatch(e); }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      const msgs = {
        401: 'بيانات الدخول غير صحيحة أو انتهت الجلسة.',
        409: 'غير متاح، اختر غيره',
        404: 'اسم المستخدم غير موجود.',
        413: 'حجم البيانات أكبر من الحد المسموح (١ ميجابايت).',
        429: 'محاولات كثيرة. انتظر قليلًا ثم حاول.',
        403: 'الخادم رفض الاتصال. تواصل مع المطوّر.',
        503: 'الخادم غير متاح الآن. حاول بعد قليل.',
      };
      throw SyncException(msgs[res.statusCode] ?? (data?['error']?.toString() ?? 'خطأ من الخادم (${res.statusCode})'), res.statusCode);
    }
    return data ?? {};
  }

  // ---- sign-in / sign-up ----
  static final _usernameRe = RegExp(r'^[a-z0-9_]{3,30}$');

  Future<AccountInfo?> register({required String name, required String username, required String password, Future<GuestChoice> Function()? onGuestData}) async {
    username = username.trim().replaceFirst('@', '').toLowerCase();
    name = name.trim();
    if (name.isEmpty || name.length > 60) throw SyncException('أدخل الاسم.');
    if (!_usernameRe.hasMatch(username)) throw SyncException('اليوزرنيم من ٣ إلى ٣٠ حرفًا إنجليزيًا صغيرًا أو رقمًا أو _.');
    if (password.length < kMinPassword) throw SyncException('كلمة المرور أقصر من $kMinPassword أحرف.');
    final id = newAccountId();
    final keys = await deriveKeys(password, id);
    _token = null;
    final res = await _api('POST', '/v1/register', {'id': id, 'name': name, 'username': username, 'auth': keys.auth});
    return _finishLogin(id, keys, res, onGuestData);
  }

  Future<AccountInfo?> login({required String username, required String password, Future<GuestChoice> Function()? onGuestData}) async {
    username = username.trim().replaceFirst('@', '').toLowerCase();
    if (username.isEmpty) throw SyncException('أدخل اسم المستخدم.');
    if (password.length < kMinPassword) throw SyncException('كلمة المرور أقصر من $kMinPassword أحرف.');
    _token = null;
    final id = (await _api('POST', '/v1/resolve', {'username': username}))['id'] as String;
    final keys = await deriveKeys(password, id);
    final res = await _api('POST', '/v1/login', {'id': id, 'auth': keys.auth});
    return _finishLogin(id, keys, res, onGuestData);
  }

  Future<AccountInfo?> _finishLogin(String id, DerivedKeys keys, Map<String, dynamic> res, Future<GuestChoice> Function()? onGuestData) async {
    final token = res['token'] as String;
    _token = token;
    Map<String, dynamic> info;
    try {
      info = await _api('GET', '/v1/profile');
    } catch (e) {
      _token = null;
      rethrow;
    }
    // Move the on-device workspace to this account.
    final owner = await storage.read(kOwnerKey) ?? 'guest';
    if (owner != id) {
      if (owner != 'guest') await _stashCurrent(owner);
      final stash = await storage.read(_stashKey(id));
      if (stash != null) {
        await _clearLive();
        await _restore(stash);
      } else {
        final live = await _readLive();
        if (live.isNotEmpty) {
          final choice = onGuestData == null ? GuestChoice.copy : await onGuestData();
          if (choice == GuestChoice.cancel) {
            _token = null;
            return null;
          }
          if (choice == GuestChoice.discard) await _clearLive();
        }
      }
      await storage.write(kOwnerKey, id);
    }
    _encKey = keys.encKey;
    _expiresAt = (res['expiresAt'] is num) ? (res['expiresAt'] as num).toInt() : DateTime.now().millisecondsSinceEpoch + 14400000;
    account = AccountInfo(id, (info['name'] ?? '').toString(), (info['username'] ?? '').toString());
    await storage.write(kAccountKey, jsonEncode({'id': id, 'name': account!.name, 'username': account!.username}));
    await storage.write(kSessionKey, jsonEncode({'id': id, 'auth': keys.auth, 'enc': b64uEnc(keys.encKey)}));
    await syncNow();
    return account;
  }

  /// Restores the saved session at startup: silent re-login with the stored derived
  /// auth key, so the app does not ask for the password on every open. A 401/404
  /// (password changed, account gone) drops the session; a network failure keeps it
  /// for the next launch.
  Future<void> restore() async {
    if (signedIn) return;
    String id, auth, enc;
    Map<String, dynamic> savedAccount;
    try {
      final raw = await storage.read(kSessionKey);
      final accRaw = await storage.read(kAccountKey);
      if (raw == null || accRaw == null) return;
      final s = jsonDecode(raw);
      savedAccount = jsonDecode(accRaw) as Map<String, dynamic>;
      id = '${s['id']}';
      auth = '${s['auth']}';
      enc = '${s['enc']}';
      if (id.isEmpty || auth.isEmpty || enc.isEmpty) return;
    } catch (_) {
      return;
    }
    try {
      _emit(SyncPhase.running, 'استعادة جلسة الحساب…');
      final res = await _api('POST', '/v1/login', {'id': id, 'auth': auth});
      _token = res['token'] as String;
      Map<String, dynamic> info;
      try {
        info = await _api('GET', '/v1/profile');
      } catch (_) {
        _token = null;
        rethrow;
      }
      _encKey = b64uDec(enc);
      _expiresAt = (res['expiresAt'] is num) ? (res['expiresAt'] as num).toInt() : DateTime.now().millisecondsSinceEpoch + 14400000;
      account = AccountInfo(id, (info['name'] ?? savedAccount['name'] ?? '').toString(), (info['username'] ?? savedAccount['username'] ?? '').toString());
      await storage.write(kAccountKey, jsonEncode({'id': id, 'name': account!.name, 'username': account!.username}));
      _emit(SyncPhase.done, 'تم تسجيل الدخول تلقائيًا.');
      await syncNow();
    } on SyncException catch (e) {
      if (e.status == 401 || e.status == 403 || e.status == 404) {
        await storage.write(kSessionKey, null);
        await storage.write(kAccountKey, null);
        account = null;
        _emit(SyncPhase.idle, 'انتهت صلاحية الحساب. سجّل الدخول من جديد.');
      } else {
        _emit(SyncPhase.idle, 'ستُستعاد جلسة حسابك عند توفر الاتصال.');
      }
    } catch (e) { quietCatch(e); }
  }

  Future<void> logout() async {
    if (_running) throw SyncException('انتظر اكتمال المزامنة قبل تسجيل الخروج.');
    _debounce?.cancel();
    final a = account;
    try {
      if (_token != null) await _api('POST', '/v1/logout', {});
    } catch (e) { quietCatch(e); }
    if (a != null) {
      await _stashCurrent(a.id);
      await _clearLive();
      await storage.write(kOwnerKey, 'guest');
    }
    await storage.write(kSessionKey, null);
    await storage.write(kAccountKey, null);
    _token = null;
    _encKey = null;
    account = null;
    pendingConflicts = [];
    _emit(SyncPhase.idle, 'تم تسجيل الخروج. بيانات حسابك محفوظة على هذا الجهاز.');
  }

  // ---- local workspace ----
  Future<Map<String, String>> _readLive() async {
    final out = <String, String>{};
    for (final k in kSyncKeys) {
      final v = await storage.read(k);
      if (v != null) out[k] = v;
    }
    return out;
  }

  Future<void> _clearLive() async {
    for (final k in kSyncKeys) {
      await storage.write(k, null);
    }
    _changedCtl.add(null);
  }

  Future<void> _stashCurrent(String id) async => storage.write(_stashKey(id), jsonEncode(await _readLive()));

  Future<void> _restore(String stash) async {
    final m = jsonDecode(stash) as Map;
    for (final e in m.entries) {
      if (kSyncKeys.contains(e.key) && _valid(e.key as String, e.value)) await storage.write(e.key as String, e.value as String);
    }
    _changedCtl.add(null);
  }

  // ---- parsing ----
  bool _valid(String k, Object? v) {
    if (v is! String) return false;
    if (_plainKeys.contains(k)) return v.length < 200;
    try {
      jsonDecode(v);
      return true;
    } catch (_) {
      return false;
    }
  }

  Map<String, Object?> _parse(Map<String, String> entries) {
    final out = <String, Object?>{};
    for (final e in entries.entries) {
      if (!kSyncKeys.contains(e.key)) continue;
      if (!_valid(e.key, e.value)) throw SyncException('بيانات شخصية غير صالحة: ${e.key}؛ لم تُستبدل النسخة.');
      out[e.key] = _plainKeys.contains(e.key) ? e.value : jsonDecode(e.value);
    }
    return out;
  }

  Map<String, String> _strings(Map<String, Object?> parsed) =>
      {for (final e in parsed.entries) e.key: _plainKeys.contains(e.key) ? e.value as String : jsonEncode(e.value)};

  Future<Map<String, dynamic>> _meta() async {
    try {
      final d = jsonDecode(await storage.read(kSyncMetaKey) ?? '{}');
      return d is Map<String, dynamic> ? d : {};
    } catch (_) {
      return {};
    }
  }

  // ---- sync ----
  /// Call after any local write to a synced key. Waits 1.8 s like the web app.
  void scheduleSync() {
    if (_applying || !signedIn) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 1800), () => syncNow());
  }

  bool get _expired => DateTime.now().millisecondsSinceEpoch >= _expiresAt;

  Future<void> syncNow() async {
    final a = account;
    final key = _encKey;
    if (_running || a == null || _token == null || key == null) return;
    if (_expired) {
      _emit(SyncPhase.error, 'انتهت جلسة الحساب. سجّل الدخول مجددًا لإكمال المزامنة.');
      return;
    }
    _running = true;
    _emit(SyncPhase.running, 'جارٍ مزامنة البيانات الشخصية…');
    try {
      final remote = await _api('GET', '/v2/sync');
      final payload = remote['payload'];
      final remoteStrings = payload is Map<String, dynamic> ? await openEnvelope(a.id, key, payload) : <String, String>{};
      final local = await _readLive();
      final meta = await _meta();
      final prior = meta[a.id] is Map ? (meta[a.id] as Map)['entries'] : null;
      final baseParsed = prior is Map ? Map<String, Object?>.from(prior) : <String, Object?>{};
      final localParsed = _parse(local), remoteParsed = _parse(remoteStrings);
      final conflicts = <String>[];
      final merged = <String, Object?>{};
      for (final k in {...baseParsed.keys, ...localParsed.keys, ...remoteParsed.keys}) {
        if (!kSyncKeys.contains(k)) continue;
        final v = mergeSync(baseParsed.containsKey(k) ? baseParsed[k] : kMissing, localParsed.containsKey(k) ? localParsed[k] : kMissing,
            remoteParsed.containsKey(k) ? remoteParsed[k] : kMissing, conflicts, '/$k');
        if (v != kMissing) merged[k] = v;
      }
      final mergedStrings = _strings(merged);
      await _applyLocal(local, mergedStrings);
      pendingConflicts = conflicts;
      if (conflicts.isNotEmpty) {
        _emit(SyncPhase.conflicts, 'تم استرجاع البيانات غير المتعارضة. تبقّت تغييرات مختلفة تحتاج حل تعارض المزامنة؛ لم نكتب فوق بيانات الحساب.');
        return;
      }
      await _upload(a, key, remote, remoteStrings, mergedStrings, meta);
    } on SyncException catch (e) {
      _emit(SyncPhase.error, e.status == 409 ? 'تغيرت بيانات الحساب على جهاز آخر. ستُعاد المزامنة دون الكتابة فوقها.' : 'لم تتم المزامنة؛ بيانات الجهاز محفوظة. ${e.message}');
    } on SyncDecryptError catch (e) {
      _emit(SyncPhase.error, e.message);
    } catch (e) {
      _emit(SyncPhase.error, 'لم تتم المزامنة؛ بيانات الجهاز محفوظة.');
    } finally {
      _running = false;
    }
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

  /// أسماء مفهومة للمفاتيح الكبيرة، لتقول الرسالة أي بيانات تجاوزت الحد.
  static const _friendly = {
    'asfar_notebook_sync_v1': 'الدفتر',
    'asfar_ai_history_v1': 'سجل المحادثات',
    'asfar_verse_notes_v1': 'الملاحظات',
    'asfar_saved_v1': 'المحفوظات',
    'asfar_projects_v1': 'المشاريع',
    'asfar_reading_positions_v1': 'مواضع القراءة',
    'asfar_notes_meta_v45': 'تصنيفات الملاحظات',
    'asfar_verse_highlights_v1': 'التظليل',
  };

  static String _biggestKey(Map<String, String> m) {
    var best = '';
    var size = 0;
    for (final e in m.entries) {
      final n = utf8.encode(e.value).length;
      if (n > size) {
        size = n;
        best = e.key;
      }
    }
    if (best.isEmpty) return 'غير معروف';
    final label = _friendly[best] ?? best;
    return '$label ${(size / 1024).round()} ك.ب';
  }

  /// Uploads the merged set. Keys this client does not know stay exactly as the account has them.
  Future<void> _upload(AccountInfo a, Uint8List key, Map<String, dynamic> remote, Map<String, String> remoteStrings, Map<String, String> mergedStrings, Map<String, dynamic> meta) async {
    var revision = (remote['revision'] as num?)?.toInt() ?? 0;
    final hasPayload = remote['payload'] != null;
    final full = <String, String>{
      for (final e in remoteStrings.entries) if (!kSyncKeys.contains(e.key)) e.key: e.value,
      ...mergedStrings,
    };
    var same = hasPayload;
    for (final k in kSyncKeys) {
      if (remoteStrings[k] != mergedStrings[k]) same = false;
    }
    if (!same) {
      final env = await buildEnvelope(a.id, key, full);
      final envSize = utf8.encode(jsonEncode(env)).length;
      if (envSize > kMaxEnvelopeBytes) {
        throw SyncException(
            'تجاوزت البيانات الشخصية ١ ميجابايت بعد التشفير (${(envSize / 1024).round()} ك.ب، أكبرها: ${_biggestKey(full)}). '
            'لم تُحذف بياناتك الأصلية. قلّل الصور أو النصوص الكبيرة ثم أعد المحاولة.');
      }
      final saved = await _api('POST', '/v2/sync', {'revision': revision, 'payload': env});
      revision = (saved['revision'] as num?)?.toInt() ?? revision + 1;
    }
    meta[a.id] = {'revision': revision, 'entries': _parse(mergedStrings)};
    await storage.write(kSyncMetaKey, jsonEncode(meta));
    pendingConflicts = [];
    _emit(SyncPhase.done, 'تمت المزامنة التلقائية');
  }

  /// After conflicts: keep this device's or the account's value for each conflict, merge everything else, upload.
  Future<void> resolveConflicts({required bool preferRemote}) async {
    final a = account, key = _encKey;
    if (_running || a == null || key == null) return;
    _running = true;
    try {
      final remote = await _api('GET', '/v2/sync');
      final payload = remote['payload'];
      final remoteStrings = payload is Map<String, dynamic> ? await openEnvelope(a.id, key, payload) : <String, String>{};
      final local = await _readLive();
      final rp = _parse(remoteStrings), lp = _parse(local);
      final out = <String, Object?>{};
      for (final k in {...lp.keys, ...rp.keys}) {
        if (!lp.containsKey(k)) {
          out[k] = rp[k];
        } else if (!rp.containsKey(k)) {
          out[k] = lp[k];
        } else if (_plainKeys.contains(k)) {
          out[k] = preferRemote ? rp[k] : lp[k];
        } else {
          out[k] = resolveMerge(lp[k], rp[k], preferRemote);
        }
      }
      final strings = _strings(out);
      await _applyLocal(local, strings);
      await _upload(a, key, remote, remoteStrings, strings, await _meta());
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
