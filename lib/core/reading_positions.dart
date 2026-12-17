import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/log.dart';
import 'num_safe.dart';

/// حفظ موضع القراءة لكل الأقسام (قراره، دفعة ٢ بند ٧) بنفس مفاتيح الموقع
/// (asfar_reading_positions_v1 / asfar_last_reading_section_v1) حتى تدخل في
/// النسخة الاحتياطية المشتركة. لكل قسم: التسمية + موضع التمرير + مرساة أول
/// آية/فقرة ظاهرة + حالة القسم (ترجمة/سفر/إصحاح أو سورة أو عمل وطبعة...).
class ReadingPositions {
  ReadingPositions._();

  static const _key = 'asfar_reading_positions_v1';
  static const _lastKey = 'asfar_last_reading_section_v1';

  /// نسخة في الذاكرة + كتابة مؤجّلة: التمرير يستدعي save مرات كثيرة، وكل
  /// كتابة كانت تعيد قراءة الملف كله وترميزه من جديد.
  static Map<String, dynamic>? _cache;
  static Timer? _timer;
  static var _dirty = false;
  static String _last = '';

  static Future<Map<String, dynamic>> _all() async {
    final c = _cache;
    if (c != null) return c;
    try {
      final p = await SharedPreferences.getInstance();
      return _cache = Map<String, dynamic>.from(jsonDecode(p.getString(_key) ?? '{}') as Map);
    } catch (_) {
      return _cache = {};
    }
  }

  static Future<void> _flush() async {
    if (!_dirty) return;
    _dirty = false;
    final c = _cache;
    if (c == null) return;
    try {
      final p = await SharedPreferences.getInstance();
      // نقرأ الطازج من التخزين أولًا (قد تكون المزامنة جلبت أقسامًا أخرى)،
      // ثم تُطبَّق مواضع هذا الجهاز فوقه فلا يضيع ما جاء من حسابك.
      Map<String, dynamic> fresh;
      try {
        fresh = Map<String, dynamic>.from(jsonDecode(p.getString(_key) ?? '{}') as Map);
      } catch (_) {
        fresh = <String, dynamic>{};
      }
      fresh.addAll(c);
      _cache = fresh;
      await p.setString(_key, jsonEncode(fresh));
      if (_last.isNotEmpty) await p.setString(_lastKey, _last);
    } catch (e) { quietCatch(e); }
  }

  /// يكتب ما تراكم الآن (عند إغلاق الشاشة أو خروج التطبيق).
  static Future<void> flushNow() async {
    _timer?.cancel();
    _timer = null;
    await _flush();
  }

  /// يسجل موضع القسم الحالي ويحدّث «آخر قسم مفتوح».
  static Future<void> save(String section, {required String label, required double offset, String anchor = '', Map<String, dynamic> state = const {}}) async {
    try {
      final all = await _all();
      all[section] = {
        'label': label,
        'offset': offset,
        'anchor': anchor,
        'state': state,
        'at': DateTime.now().toIso8601String(),
      };
      _last = section;
      _dirty = true;
      _timer?.cancel();
      _timer = Timer(const Duration(milliseconds: 900), _flush);
    } catch (e) { quietCatch(e); }
  }

  /// يقرأ الموضع المحفوظ لقسم، أو null.
  static Future<Map<String, dynamic>?> load(String section) async {
    final all = await _all();
    final r = all[section];
    return r is Map ? Map<String, dynamic>.from(r) : null;
  }

  static Future<String?> lastSection() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getString(_lastKey);
    } catch (_) {
      return null;
    }
  }
}

/// يربط ScrollController بقسم: يحفظ الموضع عند توقف التمرير وعند الإغلاق،
/// ويستعيده بعد أول تحميل إن طابقت حالة القسم المحفوظة الحالة الحالية.
class ReadingPositionSaver {
  ReadingPositionSaver({required this.section, required this.controller, required this.label, required this.state, this.anchor});

  final String section;
  final ScrollController controller;
  final String Function() label;
  final Map<String, dynamic> Function() state;
  final String Function()? anchor;

  var _restored = false;
  var _disposed = false;

  /// يستدعى بعد اكتمال أول تحميل للمحتوى: يقفز للموضع المحفوظ إن طابقت الحالة.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final r = await ReadingPositions.load(section);
    if (r == null || _disposed) return;
    final saved = r['state'];
    if (saved is! Map || saved.toString() != state().toString()) return;
    final off = asDouble(r['offset']);
    if (off <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !controller.hasClients) return;
      try {
        controller.jumpTo(off.clamp(0, controller.position.maxScrollExtent));
      } catch (e) { quietCatch(e); }
    });
  }

  Future<void> saveNow() async {
    if (!controller.hasClients) return;
    await ReadingPositions.save(section, label: label(), offset: controller.offset, anchor: anchor?.call() ?? '', state: state());
  }

  void dispose() {
    _disposed = true;
    saveNow().then((_) => ReadingPositions.flushNow());
  }
}
