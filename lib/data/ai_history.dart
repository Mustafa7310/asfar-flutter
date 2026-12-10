import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// One research chat, stored like the web: asfar_ai_history_v1 = JSON list of
/// {id,title,messages:[{role,content,...}],updated(ISO),pinned?,titleManuallyEdited?}.
/// Extra keys of unknown origin are preserved so web <-> app account sync round-trips.
class AiChat {
  String id, title, updated;
  bool pinned, titleManuallyEdited;
  List<Map<String, dynamic>> messages;
  Map<String, dynamic> extra;
  AiChat({required this.id, required this.title, required this.messages, required this.updated, this.pinned = false, this.titleManuallyEdited = false, Map<String, dynamic>? extra})
      : extra = extra ?? {};

  static AiChat? from(dynamic j) {
    if (j is! Map) return null;
    final m = Map<String, dynamic>.from(j);
    final msgs = <Map<String, dynamic>>[];
    for (final x in (m.remove('messages') as List? ?? [])) {
      if (x is Map) msgs.add(Map<String, dynamic>.from(x));
    }
    final c = AiChat(
      id: '${m.remove('id') ?? 'chat-${DateTime.now().millisecondsSinceEpoch}'}',
      title: '${m.remove('title') ?? 'محادثة'}',
      messages: msgs,
      updated: '${m.remove('updated') ?? DateTime.now().toUtc().toIso8601String()}',
      pinned: m.remove('pinned') == true,
      titleManuallyEdited: m.remove('titleManuallyEdited') == true,
      extra: m,
    );
    return c;
  }

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'title': title,
        'messages': messages,
        'updated': updated,
        if (pinned) 'pinned': true,
        if (titleManuallyEdited) 'titleManuallyEdited': true,
      };

  /// Plain text of one message content (string or OpenAI-style parts).
  static String textOf(dynamic content) {
    if (content is String) return content;
    if (content is List) {
      return content.whereType<Map>().where((p) => p['type'] == 'text' && p['hidden'] != true).map((p) => '${p['text'] ?? ''}').join(' ');
    }
    return '';
  }
}

class AiHistory {
  static const key = 'asfar_ai_history_v1';

  static Future<List<AiChat>> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return [];
    try {
      final j = jsonDecode(raw);
      if (j is! List) return [];
      return [for (final x in j) if (AiChat.from(x) != null) AiChat.from(x)!];
    } catch (_) {
      return [];
    }
  }

  /// حجم السجل المخزَّن بالبايت، لعرضه والتحذير قبل أن يتجاوز حد المزامنة.
  static Future<int> bytes() async {
    try {
      return (await SharedPreferences.getInstance()).getString(key)?.length ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// حدّ تقريبي يترك مجالًا لبقية البيانات داخل الحزمة المشفّرة (١ م.ب).
  static const int syncBudget = 600 * 1024;

  static Future<bool> save(List<AiChat> list) async {
    try {
      return await (await SharedPreferences.getInstance()).setString(key, jsonEncode([for (final c in list) c.toJson()]));
    } catch (_) {
      return false;
    }
  }

  /// Same ordering as the page: pinned first, then newest.
  static List<AiChat> sorted(List<AiChat> l, [String q = '']) {
    final s = q.trim().toLowerCase();
    final r = l.where((h) => s.isEmpty || h.title.toLowerCase().contains(s) || jsonEncode(h.messages).toLowerCase().contains(s)).toList();
    r.sort((a, b) => (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0) != 0 ? (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0) : b.updated.compareTo(a.updated));
    return r;
  }

  /// Port of deriveChatTitle (simplified stop-word subject extraction).
  static String deriveTitle(String q) {
    var text = q
        .replaceAll(RegExp(r'\[مرفقات:[^\]]*\]'), '')
        .replaceAll(RegExp(r'https?://\S+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.isEmpty) return 'بحث بالمرفقات';
    const books = ['التكوين', 'الخروج', 'اللاويين', 'العدد', 'التثنية', 'يشوع', 'القضاة', 'راعوث', 'صموئيل', 'الملوك', 'المزامير', 'الأمثال', 'إشعياء', 'إرميا', 'حزقيال', 'دانيال', 'متى', 'مرقس', 'لوقا', 'يوحنا', 'أعمال الرسل', 'رومية', 'كورنثوس', 'غلاطية', 'أفسس', 'فيلبي', 'كولوسي', 'العبرانيين', 'يعقوب', 'الرؤيا'];
    for (final b in books) {
      if (RegExp('(?:سفر|إنجيل|رسالة)?\\s*$b').hasMatch(text)) return b;
    }
    const stop = {'من', 'في', 'على', 'عن', 'إلى', 'الى', 'هو', 'هي', 'ما', 'هل', 'كيف', 'ماذا', 'الذي', 'التي', 'لي', 'هذا', 'هذه', 'ذلك', 'هناك', 'تاريخ', 'نص', 'الكتاب', 'المقدس', 'أريد', 'معرفة', 'شرح', 'معلومات'};
    final cleaned = text.replaceFirst(RegExp(r'^(?:ما|هل|كيف|لماذا|متى|أين|اشرح|وضح|قارن|ما هو|ما هي)\s+'), '');
    final tokens = cleaned.split(RegExp(r'[؟?!،,؛;:.]')).first.split(' ').where((e) => e.isNotEmpty);
    var subject = tokens.where((w) => !stop.contains(w)).take(5).join(' ');
    if (subject.isEmpty) subject = text.split(' ').take(5).join(' ');
    if (subject.length > 56) subject = '${subject.substring(0, 53).trimRight()}…';
    return subject.isEmpty ? 'سؤال جديد' : subject;
  }
}
