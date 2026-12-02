import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/refs.dart';
import 'pc_widgets.dart';

const _min = -1500, _max = 2000;
String _yr(int y) => y < 0 ? '${-y} ق.م.' : '$y م';

/// الخط الزمني والخريطة (0.8.8): parallel-track timeline with disputed dates as ranges, and an offline points-only map.
class TimelineView extends StatefulWidget {
  final VoidCallback onClose, onConcepts;
  final void Function(Ref ref)? onOpenRef;
  /// يفتح مباشرة على الخريطة (زر «الخريطة» المنفصل في صفحة المفاهيم).
  final bool initialMap;
  const TimelineView({super.key, required this.onClose, required this.onConcepts, this.onOpenRef, this.initialMap = false});
  @override
  State<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends State<TimelineView> {
  late bool map = widget.initialMap;
  int sel = -1;
  String query = '';

  // The page's single header row: رجوع, title, the two view buttons, المفاهيم (0.8.8 p89-row).
  Widget _hdrBtn(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 32, padding: const EdgeInsets.symmetric(horizontal: 12), alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        ),
      );

  Widget _segBtn(String t, bool on, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          height: 32, padding: const EdgeInsets.symmetric(horizontal: 12), alignment: Alignment.center,
          decoration: BoxDecoration(color: on ? pcAccent : AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: on ? Colors.white : AsfarPalette.text)),
        ),
      );

  void _ref(String r) {
    final it = parseRef(r);
    if (it != null) widget.onOpenRef?.call(it);
  }

  @override
  Widget build(BuildContext context) {
    final d = ParallelsData.instance;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _hdrBtn('رجوع', widget.onClose),
        Text('الخط الزمني والخريطة', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        _segBtn('الخط الزمني', !map, () => setState(() => map = false)),
        _segBtn('الخريطة', map, () => setState(() => map = true)),
        _hdrBtn('المفاهيم', widget.onConcepts),
      ]),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Text('تنبيه: المحتوى كله مُجمَّع يدويًا من المعرفة الأكاديمية العامة وليس من قاعدة بيانات مرخّصة، ويحتاج مراجعة متخصص. التواريخ الخلافية تظهر كنطاق مع الآراء. النطاق لا يعني أن الحدث استغرق هذه المدة، بل أن تاريخه غير محسوم.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.8)),
      ),
      const SizedBox(height: 8),
      // شريط بحث بالاسم (بند المفاهيم): يصفّي الأحداث والشخصيات في الخط الزمني، والأماكن في الخريطة.
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
        child: TextField(
          onChanged: (v) => setState(() => query = v.trim()),
          style: TextStyle(color: AsfarPalette.text, fontSize: 14),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: map ? 'ابحث عن مكان بالاسم...' : 'ابحث عن حدث تاريخي أو شخصية بالاسم...',
            hintStyle: TextStyle(color: AsfarPalette.muted),
            prefixIcon: Icon(Icons.search, size: 20, color: AsfarPalette.muted),
          ),
        ),
      ),
      const SizedBox(height: 4),
      if (!map) ...[
        for (final t in d.tracks) ...[
          if (d.events.where((x) => x[0] == t[0] && _matches(x)).isNotEmpty)
            Padding(padding: const EdgeInsets.fromLTRB(0, 18, 0, 8), child: Text(t[1] as String, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
          for (final e in d.events.where((x) => x[0] == t[0] && _matches(x))) _event(e),
        ],
        if (query.isNotEmpty && d.events.where(_matches).isEmpty)
          Padding(padding: const EdgeInsets.all(24), child: Text('لا نتائج مطابقة.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AsfarPalette.muted))),
      ] else
        _map(d),
    ]);
  }

  bool _matches(List<dynamic> e) {
    if (query.isEmpty) return true;
    final q = query.replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '');
    return '${e[1]} ${e[4]}'.replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '').contains(q);
  }

  Widget _event(List<dynamic> e) {
    final a = (e[2] as num).toInt(), b = (e[3] as num).toInt();
    final refs = List<String>.from(e[5] as List);
    final extra = e.length > 6 ? e[6] as String : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14), width: double.infinity, decoration: pcCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(e[1] as String, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (c, k) {
          final w = k.maxWidth;
          final l = (a - _min) / (_max - _min), bw = ((b - a) / (_max - _min)).clamp(0.006, 1.0);
          // The page positions bars with `left` in an RTL box, so the early end sits at the right.
          return Container(
            height: 8, width: w,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
            child: Stack(children: [
              Positioned(right: w * l, width: w * bw, top: 0, bottom: 0, child: Container(decoration: BoxDecoration(color: pcAccent, borderRadius: BorderRadius.circular(999)))),
            ]),
          );
        }),
        const SizedBox(height: 8),
        Text(a == b ? _yr(a) : '${_yr(a)} إلى ${_yr(b)}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        const SizedBox(height: 4),
        Text(e[4] as String, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.8)),
        if (refs.isNotEmpty || extra != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in refs) PcBtn('افتح ${r.replaceFirst(RegExp(r'^q '), 'قرآن ').replaceAllMapped(RegExp(r'(\d):(\d)'), (m) => '${m[1]} : ${m[2]}')}', () => _ref(r)),
              if (extra != null) PcBtn('افتح في قارئ الحديث', () => widget.onOpenRef?.call(Ref('hadith', bi: int.parse(extra.split(':')[1]), n: 1, label: hadithNames[int.parse(extra.split(':')[1])]))),
            ]),
          ),
      ]),
    );
  }

  Widget _map(ParallelsData d) {
    final q = query.replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '');
    final pts = q.isEmpty ? d.points : [for (final p in d.points) if ('${p[0]}'.replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '').contains(q)) p];
    return Container(
      padding: const EdgeInsets.all(14), decoration: pcCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (c, k) {
          final w = k.maxWidth, h = w * 330 / 600;
          return GestureDetector(
            onTapUp: (t) {
              var best = -1;
              var bd = 28.0;
              for (var i = 0; i < pts.length; i++) {
                final p = _xy(pts[i], w, h);
                final dist = (p - t.localPosition).distance;
                if (dist < bd) { bd = dist; best = i; }
              }
              if (best >= 0) setState(() => sel = best);
            },
            child: SizedBox(width: w, height: h, child: CustomPaint(painter: _MapPainter(pts, sel, pcAccent))),
          );
        }),
        const SizedBox(height: 10),
        Text(
          sel >= 0 && sel < pts.length ? '${pts[sel][0]}: خط العرض ${pts[sel][1]}، خط الطول ${pts[sel][2]} (تقريبي).' : (pts.isEmpty ? 'لا نتائج مطابقة.' : 'اضغط على نقطة. الخريطة نقاط فقط بدون خرائط خلفية، تعمل بدون إنترنت. المواقع القديمة المختلف عليها (مثل جبل سيناء) تقريبية أو تقليدية.'),
          style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.8),
        ),
        const SizedBox(height: 6),
        Text('إحداثيات المدن الكبرى مدخلة يدويًا وتقريبية. لم تُستخدم قاعدة OpenBible لأن ترخيصها لم يُتحقق منه ضمن هذه الجولة.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.8)),
      ]),
    );
  }
}

Offset _xy(List<dynamic> p, double w, double h) => Offset(((p[2] as num).toDouble() - 5) / 61 * w, (46 - (p[1] as num).toDouble()) / 34 * h);

class _MapPainter extends CustomPainter {
  final List<List<dynamic>> pts;
  final int sel;
  final Color accent;
  _MapPainter(this.pts, this.sel, this.accent);
  @override
  void paint(Canvas canvas, Size s) {
    final grid = Paint()..color = const Color(0x40808080)..strokeWidth = 1;
    for (final lo in [10, 20, 30, 40, 50, 60]) {
      final x = (lo - 5) / 61 * s.width;
      canvas.drawLine(Offset(x, 0), Offset(x, s.height), grid);
    }
    for (final la in [15, 25, 35, 45]) {
      final y = (46 - la) / 34 * s.height;
      canvas.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    for (var i = 0; i < pts.length; i++) {
      final o = _xy(pts[i], s.width, s.height);
      canvas.drawCircle(o, i == sel ? 6.5 : 4.5, Paint()..color = i == sel ? accent : AsfarPalette.text);
      final tp = TextPainter(
        text: TextSpan(text: pts[i][0] as String, style: TextStyle(fontSize: 9.5, color: i == sel ? accent : AsfarPalette.muted, fontWeight: i == sel ? FontWeight.w800 : FontWeight.w500)),
        textDirection: TextDirection.rtl,
      )..layout();
      // Label to the right of the dot as in the page (RTL text, anchored at the dot).
      tp.paint(canvas, Offset(o.dx + 7 - 0, o.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.sel != sel || old.accent != accent;
}
