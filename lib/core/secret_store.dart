import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'log.dart';

/// خزنة مفاتيح API: تخزين آمن في النظام (Android Keystore عبر
/// flutter_secure_storage) بدل نص صريح في تفضيلات الجهاز.
///
/// الترحيل يجري مرة واحدة: أي مفتاح موجود نصاً في التفضيلات يُنقل إلى الخزنة
/// ثم يُحذف من التفضيلات، فلا يفقد المستخدم مفتاحه عند التحديث.
class SecretStore {
  SecretStore._();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _prefix = 'asfar_key_';

  /// مفتاح التفضيلات القديم (المفتاح النشط قبل الترحيل).
  static const legacyKeyPref = 'asfar_abd_key_v1';

  static Future<void> write(String id, String value) async {
    if (id.trim().isEmpty) return;
    if (value.trim().isEmpty) {
      await _storage.delete(key: '$_prefix$id');
      return;
    }
    await _storage.write(key: '$_prefix$id', value: value);
  }

  static Future<String> read(String id) async {
    if (id.trim().isEmpty) return '';
    try {
      return await _storage.read(key: '$_prefix$id') ?? '';
    } catch (e) {
      quietCatch(e);
      return '';
    }
  }

  static Future<void> delete(String id) async {
    if (id.trim().isEmpty) return;
    try {
      await _storage.delete(key: '$_prefix$id');
    } catch (e) {
      quietCatch(e);
    }
  }

  /// ينقل أي مفتاح قديم مخزَّن نصاً إلى الخزنة ويحذفه من التفضيلات.
  /// يعيد عدد المفاتيح التي نُقلت. تشغيله مرتين لا يضرّ.
  static Future<int> migrate(Map<String, String> plainKeys) async {
    final p = await SharedPreferences.getInstance();
    var moved = 0;
    for (final e in plainKeys.entries) {
      final v = e.value.trim();
      if (v.isEmpty) continue;
      final existing = await read(e.key);
      if (existing.trim().isEmpty) {
        await write(e.key, v);
        moved++;
      }
    }
    if (p.getString(legacyKeyPref) != null) await p.remove(legacyKeyPref);
    return moved;
  }
}
