import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// مرجع ظهر في إجابة المساعد أو إحدى الإضافات، ويُجمع ليُقرأ في صفحة «المصادر والمراجع».
class SourceRef {
  const SourceRef({required this.text, this.url = '', this.from = '', required this.at});

  /// نص المرجع كما ظهر (عنوان الرابط أو سطر الإحالة).
  final String text;

  /// رابط إن كان المرجع رابطًا.
  final String url;

  /// اسم المحادثة أو الإضافة التي ورد فيها.
  final String from;

  final DateTime at;

  Map<String, dynamic> toJson() => {'t': text, 'u': url, 'f': from, 'at': at.toIso8601String()};

  static SourceRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final t = '${raw['t'] ?? ''}'.trim();
    final u = '${raw['u'] ?? ''}'.trim();
    if (t.isEmpty && u.isEmpty) return null;
    return SourceRef(
      text: t.isEmpty ? u : t,
      url: u,
      from: '${raw['f'] ?? ''}'.trim(),
      at: DateTime.tryParse('${raw['at'] ?? ''}') ?? DateTime.now(),
    );
  }

  /// مفتاح التكرار: الرابط إن وُجد، وإلا النص.
  String get key => (url.isNotEmpty ? url : text).trim().toLowerCase();
}

/// سجل المراجع: يُحفظ على الجهاز، ويُضاف إليه ما يظهر في الإجابات، بلا تكرار.
class SourcesLog {
  static const _k = 'asfar_sources_log_v1';
  static const _max = 300;

  static Future<List<SourceRef>> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_k);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return [for (final e in list) if (SourceRef.fromJson(e) != null) SourceRef.fromJson(e)!];
    } catch (_) {
      return [];
    }
  }

  /// يضيف مراجع جديدة ويحفظ. يعيد عدد ما أُضيف فعلًا.
  static Future<int> addAll(Iterable<SourceRef> refs) async {
    final incoming = [for (final r in refs) if (r.key.isNotEmpty) r];
    if (incoming.isEmpty) return 0;
    final p = await SharedPreferences.getInstance();
    final current = await load();
    final seen = {for (final r in current) r.key};
    final fresh = <SourceRef>[];
    for (final r in incoming) {
      if (seen.add(r.key)) fresh.add(r);
    }
    if (fresh.isEmpty) return 0;
    final out = [...fresh.reversed, ...current];
    final trimmed = out.length > _max ? out.sublist(0, _max) : out;
    await p.setString(_k, jsonEncode([for (final r in trimmed) r.toJson()]));
    return fresh.length;
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_k);
  }
}

/// سطور لا تُعدّ مراجع: كلام التطبيق عن نفسه.
const _skip = [
  'روابط وردت في الإجابة، لم يتحقق التطبيق من محتواها أو توفرها.',
  'لم تتوفر مراجع إضافية موثوقة يمكن عرضها في هذه الإجابة.',
  'التطبيق لا يجري بحث ويب تلقائيًا.',
];

/// يستخرج المراجع من نص إجابة: روابط ماركداون، وروابط عارية، وأسطر الإحالة تحت
/// عنوان «مصادر» أو «مراجع». لا يخترع مرجعًا، وكل ما يجده هو ما كُتب في الإجابة.
List<SourceRef> sourcesFromAnswer(String answer, {String chat = ''}) {
  final out = <SourceRef>[];
  final now = DateTime.now();
  final text = answer.trim();
  if (text.isEmpty) return out;

  // ١) روابط ماركداون [عنوان](رابط)
  final md = RegExp(r'\[([^\]\n]{1,200})\]\((https?://[^\s)]+)\)');
  for (final m in md.allMatches(text)) {
    out.add(SourceRef(text: m.group(1)!.trim(), url: m.group(2)!.trim(), from: chat, at: now));
  }
  final seenUrls = {for (final r in out) r.url};

  // ٢) روابط عارية لم تُذكر في ماركداون
  final bare = RegExp(r'https?://[^\s\)\]\>«»،]+');
  for (final m in bare.allMatches(text)) {
    var u = m.group(0)!.trim();
    while (u.endsWith('.') || u.endsWith(',') || u.endsWith('؛')) {
      u = u.substring(0, u.length - 1);
    }
    if (seenUrls.add(u)) out.add(SourceRef(text: u, url: u, from: chat, at: now));
  }

  // ٣) أسطر إحالة بلا رابط تحت عنوان مصادر/مراجع
  var inSources = false;
  for (final line in text.split('\n')) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final head = t.replaceAll('#', '').replaceAll('*', '').trim();
    if (head.length <= 40 && (head.contains('مصادر') || head.contains('مراجع') || head.contains('المصادر') || head.contains('المراجع'))) {
      inSources = true;
      continue;
    }
    if (!inSources) continue;
    if (t.startsWith('-') || t.startsWith('•') || t.startsWith('*')) {
      final body = t.replaceFirst(RegExp(r'^[-•*]\s*'), '').trim();
      if (body.isEmpty) continue;
      if (body.contains('http')) continue; // سبق إضافته كرابط
      if (_skip.any((s) => body.startsWith(s))) continue;
      if (body.length > 300) continue;
      out.add(SourceRef(text: body, from: chat, at: now));
    }
  }
  return out;
}
