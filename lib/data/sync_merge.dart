import 'dart:convert';

/// Port of the web app's three-way merge (mergeSync37) and conflict resolver (cloudMergeValue).
/// Values are parsed JSON (Map, List, String, num, bool, null). [kMissing] means "absent".
const Object kMissing = _Missing();

class _Missing {
  const _Missing();
}

const kNotebookKey = 'asfar_notebook_sync_v1';

String _normWs(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
const _bubbleKeys = {'/asfar_notebook_bubble41', '/asfar_assistant_bubble39'};
final _stampPath = RegExp(r'/(updatedAt|updated|createdAt|savedAt|modifiedAt|lastModified)$');
final _nbStampPath = RegExp(r'/(updated|created|date)$');

bool deepEq(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !deepEq(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEq(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return a == b;
}

bool _eq(Object? a, Object? b) {
  if (a == kMissing || b == kMissing) return a == kMissing && b == kMissing;
  return deepEq(a, b);
}

Object? _at(Object? container, Object key) {
  if (container is Map) return container.containsKey(key) ? container[key] : kMissing;
  if (container is List && key is int) return key < container.length ? container[key] : kMissing;
  return kMissing;
}

bool _unsafeKey(String k) => k == '__proto__' || k == 'prototype' || k == 'constructor';

/// Returns the merged value, or [kMissing] when the result is a deletion.
Object? mergeSync(Object? base, Object? local, Object? remote, List<String> conflicts, [String path = '']) {
  if (_eq(local, remote)) return local;
  if (_eq(local, base)) return remote;
  if (_eq(remote, base)) return local;
  if (local is Map && remote is Map && (base == kMissing || base is Map)) {
    final out = <String, Object?>{};
    final keys = <String>{
      if (base is Map) ...base.keys.cast<String>(),
      ...local.keys.cast<String>(),
      ...remote.keys.cast<String>(),
    };
    for (final k in keys) {
      if (_unsafeKey(k)) throw StateError('مفتاح مزامنة غير آمن.');
      final v = mergeSync(_at(base, k), _at(local, k), _at(remote, k), conflicts, '$path/$k');
      if (v != kMissing) out[k] = v;
    }
    return out;
  }
  final nbPath = path.startsWith('/$kNotebookKey/');
  if (_stampPath.hasMatch(path) && local != kMissing && remote != kMissing) {
    if (local is String && remote is String) return local.compareTo(remote) > 0 ? local : remote;
    if (local is num && remote is num) return local > remote ? local : remote;
  }
  if (local == kMissing) return remote;
  if (remote == kMissing) return local;
  if (_bubbleKeys.contains(path)) return local;
  if (nbPath) {
    if (local is List && remote is List) {
      final n = local.length > remote.length ? local.length : remote.length;
      final out = <Object?>[];
      for (var i = 0; i < n; i++) {
        final v = mergeSync(base is List ? _at(base, i) : kMissing, _at(local, i), _at(remote, i), conflicts, '$path/$i');
        if (v != kMissing) out.add(v);
      }
      return out;
    }
    if (local is String && remote is String) {
      if (_nbStampPath.hasMatch(path)) return local.compareTo(remote) > 0 ? local : remote;
      if (local.contains(remote)) return local;
      if (remote.contains(local)) return remote;
      // نفس النص بفروق مسافات/أسطر فقط: لا معنى للصق نسخة ثانية.
      final nl = _normWs(local), nr = _normWs(remote);
      if (nl.contains(nr)) return local;
      if (nr.contains(nl)) return remote;
      final html = (local + remote).contains('<');
      if (local.length < 40 && !html) return local;
      final sep = html ? '<hr>' : '\n\n';
      if (base is String && base.isNotEmpty && local.startsWith(base) && remote.startsWith(base)) {
        return local + sep + remote.substring(base.length);
      }
      return local + sep + remote;
    }
    return local;
  }
  conflicts.add(path);
  return local;
}

/// Loss-preserving merge used after the user picks a side for real conflicts.
Object? resolveMerge(Object? local, Object? remote, bool preferRemote, [int depth = 0]) {
  if (depth > 40) throw StateError('البيانات أعمق من الحد الآمن للدمج.');
  if (deepEq(local, remote)) return local;
  if (local is Map && remote is Map) {
    final out = <String, Object?>{};
    for (final k in {...local.keys.cast<String>(), ...remote.keys.cast<String>()}) {
      if (_unsafeKey(k)) throw StateError('مفتاح بيانات غير آمن.');
      if (!local.containsKey(k)) {
        out[k] = remote[k];
      } else if (!remote.containsKey(k)) {
        out[k] = local[k];
      } else {
        out[k] = resolveMerge(local[k], remote[k], preferRemote, depth + 1);
      }
    }
    return out;
  }
  if (local is List && remote is List) {
    bool pair(List l) => l.length >= 2 && l[0] is num && l[1] is num;
    if (pair(local) && pair(remote)) return preferRemote ? remote : local;
    final out = [...local];
    final seen = {for (final v in out) jsonEncode(v)};
    for (final item in remote) {
      if (seen.contains(jsonEncode(item))) continue;
      final idx = (item is Map && item['id'] != null)
          ? out.indexWhere((v) => v is Map && v['id'] == item['id'])
          : -1;
      if (idx >= 0) {
        out[idx] = resolveMerge(out[idx], item, preferRemote, depth + 1);
      } else {
        out.add(item);
      }
      seen.add(jsonEncode(item));
    }
    return out;
  }
  return preferRemote ? remote : local;
}
