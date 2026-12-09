import 'package:flutter/foundation.dart';

/// Hand-off from the comparison screen to the assistant (web: asfarStartAiComparison).
/// Call enqueueComparison(html) then open the assistant screen. AbdScreen consumes the request
/// on open (or at once when already open, through [signal]) and starts a NEW chat whose user
/// message is [prompt] with the comparison table attached.
class AbdInbound {
  static const prompt = 'حلّل المقارنة في الجدول المرفق، وميّز الاختلافات اللفظية والدلالية مع توثيق حدود الترجيح.';
  static String? _pending;
  static dynamic _pendingAttachment; // AbdAttachment، يُملأ كمسودة: المستخدم يكتب رسالته بنفسه.

  static void enqueueAttachment(dynamic attachment) {
    _pendingAttachment = attachment;
    signal.value++;
  }

  static dynamic consumeAttachment() {
    final a = _pendingAttachment;
    _pendingAttachment = null;
    return a;
  }

  /// Bumped on every enqueue so an already-open assistant screen reacts.
  static final signal = ValueNotifier<int>(0);

  static void enqueueComparison(String comparisonHtml) {
    _pending = comparisonHtml;
    signal.value++;
  }

  static String? consumePending() {
    final p = _pending;
    _pending = null;
    return p;
  }
}
