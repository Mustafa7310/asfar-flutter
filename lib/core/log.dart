import 'package:flutter/foundation.dart';

/// يُسجّل خطأً كان يُبتلع بصمت. لا يغيّر السلوك: التطبيق يكمل كما كان، لكن
/// يظهر سبب الفشل في سجل التطوير بدل صفحة فارغة بلا تفسير.
void quietCatch(Object e) {
  if (kDebugMode) debugPrint('asfar: $e');
}
