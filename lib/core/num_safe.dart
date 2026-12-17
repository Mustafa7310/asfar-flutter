/// تحويل آمن للأرقام القادمة من ملفات البيانات.
///
/// البيانات ليست كودًا: قد يأتي الحقل نصًّا ("8.01") أو غائبًا أو null، وقد
/// يتغيّر نوعه بين نسخة وأخرى من نفس المصدر. التحويل الصريح `as num` يرمي
/// استثناءً في هذه الحالات فيسقط الكتاب أو القسم كله. هذه الدوال تقبل الرقم
/// والنص الرقمي وتعيد قيمة افتراضية بدل الاستثناء.
library;

/// رقم صحيح من أي قيمة: int، أو num، أو نص رقمي ("12" أو "8.01" أو "12 رقمًا").
/// يعيد [fallback] إن لم يكن في القيمة رقم.
int asInt(Object? v, {int fallback = 0}) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return fallback;
    final i = int.tryParse(t);
    if (i != null) return i;
    final d = double.tryParse(t);
    if (d != null && d.isFinite) return d.toInt();
    final m = RegExp(r'^\s*(\d+)').firstMatch(t);
    if (m != null) return int.tryParse(m.group(1)!) ?? fallback;
  }
  return fallback;
}

/// عدد عشري من أي قيمة، بنفس تسامح [asInt].
double asDouble(Object? v, {double fallback = 0}) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return fallback;
    final d = double.tryParse(t);
    if (d != null && d.isFinite) return d;
    final m = RegExp(r'^\s*(-?\d+(?:\.\d+)?)').firstMatch(t);
    if (m != null) return double.tryParse(m.group(1)!) ?? fallback;
  }
  return fallback;
}

/// رقم إن وُجد، وإلا null: للحدود والقياسات التي يكون غيابها معنى.
num? asNumOrNull(Object? v) {
  if (v is num) return v;
  if (v is String) {
    final t = v.trim();
    if (t.isEmpty) return null;
    return num.tryParse(t) ?? double.tryParse(t);
  }
  return null;
}
