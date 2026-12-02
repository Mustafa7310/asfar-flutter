import 'dart:ui';
import 'refs.dart';

/// مصادر الخط الزمني والخريطة الخمسة + لون ثابت لكل مصدر مشترك بين العرضين.
class TlSource {
  final String id, label;
  final int color;
  const TlSource(this.id, this.label, this.color);
}

const tlSources = <TlSource>[
  TlSource('bible', 'الكتاب المقدس', 0xFF3B6EA5),
  TlSource('quran', 'القرآن الكريم', 0xFF1F8A5B),
  TlSource('sunnah', 'كتب السنة', 0xFFB8860B),
  TlSource('jewish', 'التقليد اليهودي', 0xFF7A5CCE),
  TlSource('church', 'التقليد الكنسي', 0xFFB0413E),
];

TlSource tlSourceOf(String id) => tlSources.firstWhere((s) => s.id == id, orElse: () => tlSources.first);
Color tlColorOf(String id) => Color(tlSourceOf(id).color);

/// عنصر موحّد في الخط الزمني/الخريطة: حدث أو شخصية (له نطاق سنوات) أو مكان (له إحداثيات).
class TlItem {
  final String src; // bible | quran | sunnah | jewish | church
  final String type; // event | person | place
  final String name, note;
  final int y1, y2;
  final List<String> refs;
  final String? extra;
  final double? lat, lon;
  const TlItem({required this.src, required this.type, required this.name, this.note = '', this.y1 = 0, this.y2 = 0, this.refs = const [], this.extra, this.lat, this.lon});

  Map<String, dynamic> toJson() => {'s': src, 't': type, 'n': name, if (note.isNotEmpty) 'd': note, 'y1': y1, 'y2': y2, if (refs.isNotEmpty) 'r': refs, if (extra != null) 'x': extra, if (lat != null) 'la': lat, if (lon != null) 'lo': lon};
  static TlItem fromJson(Map j) => TlItem(
        src: '${j['s'] ?? 'bible'}',
        type: '${j['t'] ?? 'event'}',
        name: '${j['n'] ?? ''}',
        note: '${j['d'] ?? ''}',
        y1: (j['y1'] as num? ?? 0).toInt(),
        y2: (j['y2'] as num? ?? 0).toInt(),
        refs: [for (final r in (j['r'] as List? ?? const [])) '$r'],
        extra: j['x'] as String?,
        lat: (j['la'] as num?)?.toDouble(),
        lon: (j['lo'] as num?)?.toDouble(),
      );
}

/// المحور القديم (tracks) إلى المصدر الجديد.
const _trackSrc = {'ot': 'bible', 'lxx': 'bible', 'nt': 'bible', 'tal': 'jewish', 'cou': 'church', 'qur': 'quran', 'had': 'sunnah'};

/// المدن غير الكتابية في قائمة النقاط الحالية ومصدرها.
const _pointSrc = <String, String>{
  'مكة': 'sunnah', 'المدينة': 'sunnah', 'صنعاء': 'sunnah', 'الكوفة': 'sunnah', 'البصرة': 'sunnah', 'بخارى': 'sunnah', 'نيسابور': 'sunnah', 'القاهرة': 'sunnah',
  'نيقية (إزنيق)': 'church', 'خلقيدونية': 'church', 'القسطنطينية': 'church', 'قرطاج': 'church', 'هيبو': 'church', 'حلب': 'church', 'الإسكندرية': 'church',
};

class TimelineStore {
  /// العناصر الحالية (من parallels المدمج) موحّدة بالشكل الجديد.
  /// الحزمة القابلة للتنزيل (كل المصادر الخمسة) ستُدمج هنا لاحقًا عند اعتماد مصادر البيانات.
  static List<TlItem> items() {
    final d = ParallelsData.instance;
    return [
      for (final e in d.events)
        TlItem(
          src: _trackSrc['${e[0]}'] ?? 'bible',
          type: 'event',
          name: '${e[1]}',
          y1: (e[2] as num).toInt(),
          y2: (e[3] as num).toInt(),
          note: '${e[4]}',
          refs: List<String>.from(e[5] as List),
          extra: e.length > 6 ? e[6] as String : null,
        ),
      for (final p in d.points)
        TlItem(src: _pointSrc['${p[0]}'] ?? 'bible', type: 'place', name: '${p[0]}', lat: (p[1] as num).toDouble(), lon: (p[2] as num).toDouble()),
    ];
  }

  static List<TlItem> filtered({String src = '', String type = '', String query = ''}) {
    final q = query.replaceAll(RegExp(r'[ً-ْـ]'), '');
    return [
      for (final it in items())
        if ((src.isEmpty || it.src == src) &&
            (type.isEmpty || it.type == type) &&
            (q.isEmpty || '${it.name} ${it.note}'.replaceAll(RegExp(r'[ً-ْـ]'), '').contains(q)))
          it,
    ];
  }
}
