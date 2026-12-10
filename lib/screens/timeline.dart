import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../core/light_menu.dart';
import 'package:flutter/services.dart';
import '../core/theme.dart';
import '../data/quran_repo.dart' show arabicDigits;
import '../data/refs.dart';
import '../data/timeline_data.dart';
import 'pc_widgets.dart';
import 'timeline_map.dart';

const _min = -4100, _max = 2000;

/// وسم «تحت التطوير» للخط الزمني والخريطة.
class DevBadge extends StatelessWidget {
  const DevBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(20), border: Border.all(color: AsfarPalette.accentText)),
        child: Text('تحت التطوير', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
      );
}
String _yr(int y) => y < 0 ? '${-y} ق.م.' : '$y م';

/// الخط الزمني والخريطة: فلترة بالمصدر والنوع، لون ثابت لكل مصدر، خط زمني مدمج يتحرك يمينًا وشمالًا، وخريطة نقاط قابلة للسحب والتكبير.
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
  int sel = -1, selMerged = -1;
  String query = '';
  Set<String> srcSet = {};
  String typeFilter = '';
  bool merged = false;

  @override
  void initState() {
    super.initState();
    TimelineStore.load().then((_) { if (mounted) setState(() {}); });
  }

  Widget _hdrBtn(String t, VoidCallback f) => GestureDetector(
        onTap: f,
        child: IntrinsicWidth(child: Container(
          height: 32, padding: const EdgeInsets.symmetric(horizontal: 12), alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: Text(t, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AsfarPalette.text)),
        )),
      );

  Widget _rowBtn(String t, bool on, VoidCallback f, {Key? k}) => Expanded(
        key: k,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 4),
          child: GestureDetector(
            onTap: f,
            child: Container(
              height: 34, padding: const EdgeInsets.symmetric(horizontal: 4), alignment: Alignment.center,
              decoration: BoxDecoration(color: on ? pcAccent : AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: on ? AsfarPalette.onAccent : AsfarPalette.text))),
            ),
          ),
        ),
      );

  /// تصنيف المصدر (بند ١٥-٢): «كل المصادر» وبجانبه زر اختيار متعدد لعرض أكثر من مصدر معًا.
  final _srcKey = GlobalKey();

  Future<void> _chooseSources() async {
    var multi = srcSet.length > 1;
    final cur = {...srcSet};
    final box = _srcKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final topLeft = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.of(context).size;
    const width = 240.0;
    final left = (topLeft.dx + box.size.width - width).clamp(8.0, screen.width - width - 8);
    final top = topLeft.dy + box.size.height + 6;
    final done = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'إغلاق',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (c, _, __) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(builder: (c, set) => Stack(children: [
          Positioned(
            top: top, left: left, width: width,
            child: Material(
              color: AsfarPalette.card, elevation: 8, borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: AsfarPalette.border)),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: screen.height - top - 16),
                  child: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: Row(children: [
                          Expanded(child: Text('تصنيف المصدر', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
                          GestureDetector(
                            onTap: () => set(() => multi = !multi),
                            child: IntrinsicWidth(child: Container(
                              height: 28, padding: const EdgeInsets.symmetric(horizontal: 10), alignment: Alignment.center,
                              decoration: BoxDecoration(color: multi ? pcAccent : AsfarPalette.inset, borderRadius: BorderRadius.circular(9)),
                              child: Text('اختيار متعدد', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: multi ? AsfarPalette.onAccent : AsfarPalette.text)),
                            )),
                          ),
                        ]),
                      ),
                      InkWell(
                        onTap: () { cur.clear(); Navigator.pop(c, true); },
                        child: Container(
                          height: 44, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: AlignmentDirectional.centerStart,
                          child: Row(children: [
                            Expanded(child: Text('كل المصادر', style: TextStyle(fontSize: 14, color: AsfarPalette.text, fontWeight: cur.isEmpty ? FontWeight.w800 : FontWeight.w600))),
                            if (cur.isEmpty) Icon(Icons.check, size: 18, color: pcAccent),
                          ]),
                        ),
                      ),
                      for (final o in tlSources)
                        InkWell(
                          onTap: () {
                            if (!multi) { cur..clear()..add(o.id); Navigator.pop(c, true); return; }
                            set(() { if (!cur.remove(o.id)) cur.add(o.id); });
                          },
                          child: Container(
                            height: 44, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: AlignmentDirectional.centerStart,
                            child: Row(children: [
                              Expanded(child: Text(o.label, style: TextStyle(fontSize: 14, color: AsfarPalette.text, fontWeight: cur.contains(o.id) ? FontWeight.w800 : FontWeight.w600))),
                              if (cur.contains(o.id)) Icon(Icons.check, size: 18, color: pcAccent),
                            ]),
                          ),
                        ),
                      if (multi)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                          child: GestureDetector(
                            onTap: () => Navigator.pop(c, true),
                            child: Container(
                              height: 38, alignment: Alignment.center,
                              decoration: BoxDecoration(color: pcAccent, borderRadius: BorderRadius.circular(12)),
                              child: Text('تم', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AsfarPalette.onAccent)),
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ])),
      ),
    );
    if (done == true) setState(() { srcSet = cur; sel = -1; selMerged = -1; });
  }

  void _ref(String r) {
    final it = parseRef(r);
    if (it != null) widget.onOpenRef?.call(it);
  }

  /// منتقي مخصص (لا قوائم نظام): قائمة خيارات في نافذة سفلية.
  Future<void> _choose(String title, List<MapEntry<String, String>> options, String current, void Function(String) onPick) async {
    final v = await showLightMenuAtTap<String>(context, [for (final o in options) (o.value, o.key)], selected: current);
    if (v != null) setState(() => onPick(v));
  }

  List<TlItem> get _events => TimelineStore.filtered(src: '', type: typeFilter, query: query).where((x) => x.type != 'place' && (srcSet.isEmpty || srcSet.contains(x.src))).toList();
  List<TlItem> get _places => TimelineStore.filtered(src: '', query: query).where((x) => x.type == 'place' && (srcSet.isEmpty || srcSet.contains(x.src))).toList();

  @override
  Widget build(BuildContext context) {
    final events = _events;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 23, 16, 20), children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _hdrBtn('رجوع', widget.onClose),
        Text('الخط الزمني والخريطة', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AsfarPalette.text)),
        const DevBadge(),
      ]),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(14)),
        child: Text('تنبيه: بيانات الخط الزمني مُجمَّع من المعرفة الأكاديمية العامة ويحتاج مراجعة متخصص. التواريخ الخلافية تظهر كنطاق مع الآراء، وتأريخ الأحداث الكتابية يتبع مذهبًا حسابيًا واحدًا (اجتهادي). النطاق لا يعني أن الحدث استغرق هذه المدة.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.8)),
      ),
      const SizedBox(height: 8),
      // شريط بحث بالاسم: يصفّي الأحداث والشخصيات في الخط الزمني، والأماكن في الخريطة.
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(12), border: Border.all(color: AsfarPalette.border)),
        child: TextField(
          onChanged: (v) => setState(() { query = v.trim(); sel = -1; selMerged = -1; }),
          style: TextStyle(color: AsfarPalette.text, fontSize: 14),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: map ? 'ابحث عن مكان بالاسم...' : 'ابحث عن حدث تاريخي أو شخصية بالاسم...',
            hintStyle: TextStyle(color: AsfarPalette.muted),
            prefixIcon: Icon(Icons.search, size: 20, color: AsfarPalette.muted),
          ),
        ),
      ),
      const SizedBox(height: 8),
      // بند ١٥ (١): أزرار العرض الثلاثة والفلاتر في سطر واحد داخل حدود الصفحة.
      Row(children: [
        _rowBtn('الخط الزمني', !map, () => setState(() => map = false)),
        _rowBtn('الخريطة', map, () => setState(() => map = true)),
        _rowBtn(srcSet.isEmpty ? 'المصدر' : 'المصدر (${arabicDigits(srcSet.length)})', srcSet.isNotEmpty, _chooseSources, k: _srcKey),
        if (!map) _rowBtn(typeFilter.isEmpty ? 'النوع' : (typeFilter == 'event' ? 'حدث' : 'شخصية'), typeFilter.isNotEmpty, () => _choose('تصنيف النوع', const [MapEntry('', 'الكل'), MapEntry('event', 'حدث تاريخي'), MapEntry('person', 'شخصية تاريخية')], typeFilter, (v) => typeFilter = v)),
        if (!map) _rowBtn('مدمج', merged, () => setState(() { merged = !merged; selMerged = -1; })),
      ]),
      const SizedBox(height: 6),
      // وسيلة إيضاح الألوان.
      Wrap(spacing: 10, runSpacing: 6, children: [
        for (final s in tlSources)
          if (srcSet.isEmpty || srcSet.contains(s.id))
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(color: Color(s.color), shape: BoxShape.circle)),
              const SizedBox(width: 4),
              Text(s.label, style: TextStyle(fontSize: 11, color: AsfarPalette.muted)),
            ]),
      ]),
      const SizedBox(height: 4),
      if (!map) ...[
        if (!merged)
          for (final t in ParallelsData.instance.tracks) ...[
            if (events.where((x) => (_trackSrcName(x)) == t[0]).isNotEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(0, 18, 0, 8), child: Text(t[1] as String, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
            for (final e in events.where((x) => (_trackSrcName(x)) == t[0])) _event(e),
          ]
        else
          _mergedAxis(events),
        if (events.isEmpty)
          Padding(padding: const EdgeInsets.all(24), child: Text('لا نتائج مطابقة.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AsfarPalette.muted))),
      ] else
        _map(_places),
    ]);
  }

  /// اسم المجموعة القديمة التي ينتمي إليها العنصر (للعرض المجمّع بالمسارات).
  String _trackSrcName(TlItem it) => const {'bible': 'nt', 'quran': 'qur', 'sunnah': 'had', 'jewish': 'tal', 'church': 'cou'}[it.src] ?? 'nt';

  Widget _srcChip(TlItem e) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: tlColorOf(e.src).withValues(alpha: .12), borderRadius: BorderRadius.circular(999), border: Border.all(color: tlColorOf(e.src).withValues(alpha: .4))),
        child: Text(tlSourceOf(e.src).label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: tlColorOf(e.src))),
      );

  Widget _event(TlItem e) {
    final a = e.y1, b = e.y2;
    return Container(
      margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(14), width: double.infinity, decoration: pcCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(e.name, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AsfarPalette.text))),
          _srcChip(e),
        ]),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (c, k) {
          final w = k.maxWidth;
          final l = (a - _min) / (_max - _min), bw = ((b - a) / (_max - _min)).clamp(0.006, 1.0);
          return Container(
            height: 8, width: w,
            decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(999)),
            child: Stack(children: [
              Positioned(right: w * l, width: w * bw, top: 0, bottom: 0, child: Container(decoration: BoxDecoration(color: tlColorOf(e.src), borderRadius: BorderRadius.circular(999)))),
            ]),
          );
        }),
        const SizedBox(height: 8),
        Text(a == b ? _yr(a) : '${_yr(a)} إلى ${_yr(b)}', style: TextStyle(fontSize: 12, color: AsfarPalette.muted)),
        if (e.note.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(e.note, style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.8)),
        ],
        if (e.refs.isNotEmpty || e.extra != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in e.refs) PcBtn('افتح ${r.replaceFirst(RegExp(r'^q '), 'قرآن ').replaceAllMapped(RegExp(r'(\d):(\d)'), (m) => '${m[1]} : ${m[2]}')}', () => _ref(r)),
              if (e.extra != null) PcBtn('افتح في قارئ الحديث', () => widget.onOpenRef?.call(Ref('hadith', bi: (int.tryParse(e.extra!.split(':')[1]) ?? 0), n: 1, label: hadithNames[(int.tryParse(e.extra!.split(':')[1]) ?? 0)]))),
            ]),
          ),
      ]),
    );
  }

  /// الخط الزمني المدمج: محور واحد يتحرك يمينًا وشمالًا بنقاط ملوّنة حسب المصدر.
  double axisZoom = 1;

  Widget _zoomBtn(Widget child, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Container(
          width: 34, height: 32, alignment: Alignment.center,
          decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)),
          child: child,
        ),
      );

  Widget _mergedAxis(List<TlItem> events) {
    final sorted = [...events]..sort((a, b) => a.y1.compareTo(b.y1));
    if (sorted.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 8),
      // بند ١٦: الأحجام ثابتة والتكبير يوسّع المسافات بين الأحداث فقط؛ أيقونة الشاشة الكاملة فوق الشمال.
      Row(children: [
        _zoomBtn(Text('−', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)), () => setState(() => axisZoom = (axisZoom / 1.5).clamp(1.0, _kMaxZoom))),
        const SizedBox(width: 6),
        _zoomBtn(Text('+', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text)), () => setState(() => axisZoom = (axisZoom * 1.5).clamp(1.0, _kMaxZoom))),
        const Spacer(),
        _zoomBtn(Icon(Icons.fullscreen, size: 20, color: AsfarPalette.text), () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _FullAxis(items: sorted, zoom: axisZoom, event: (e) => _event(e))));
          if (mounted) setState(() {});
        }),
      ]),
      const SizedBox(height: 6),
      Container(
        decoration: pcCardDeco(),
        clipBehavior: Clip.hardEdge,
        child: _AxisScroller(items: sorted, zoom: axisZoom, onZoom: (z) => setState(() => axisZoom = z), height: 300, sel: selMerged, onSel: (i) => setState(() => selMerged = i)),
      ),
      const SizedBox(height: 6),
      Text('اسحب الخط يمينًا وشمالًا، كبّر بزر + أو بإصبعين لتتباعد الأحداث، واضغط على نقطة لعرضها. لون النقطة يدل على المصدر.', style: TextStyle(fontSize: 12, color: AsfarPalette.muted, height: 1.8)),
      if (selMerged >= 0 && selMerged < sorted.length) Padding(padding: const EdgeInsets.only(top: 8), child: _event(sorted[selMerged])),
    ]);
  }


  Widget _map(List<TlItem> pts) {
    return Container(
      padding: const EdgeInsets.all(14), decoration: pcCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TlMapView(
          pts: pts, sel: sel, onSel: (i) => setState(() => sel = i),
          corner: GestureDetector(
            onTap: () async {
              final r = await Navigator.of(context).push<int>(MaterialPageRoute(builder: (_) => TlFullMap(pts: pts, sel: sel)));
              if (mounted && r != null) setState(() => sel = r);
            },
            child: Container(width: 36, height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: AsfarPalette.border)), child: Icon(Icons.fullscreen, size: 20, color: AsfarPalette.text)),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          sel >= 0 && sel < pts.length ? '${pts[sel].name}: خط العرض ${pts[sel].lat}، خط الطول ${pts[sel].lon} (تقريبي).' : (pts.isEmpty ? 'لا نتائج مطابقة.' : 'اسحب بإصبع للتحريك وضمّ/باعد إصبعين للتكبير، واضغط على نقطة (عند تداخل نقاط تظهر قائمة للاختيار). الخلفية تُجلب من الإنترنت وتُخزَّن مؤقتًا، وبدونه تبقى النقاط على خلفية سادة. المواقع القديمة المختلف عليها تقريبية أو تقليدية.'),
          style: TextStyle(fontSize: 12.5, color: AsfarPalette.muted, height: 1.8),
        ),
      ]),
    );
  }
}

/// تخطيط النقاط والأسماء: كل نقطة تختار الجهة (فوق/تحت) ذات المساحة الأكبر، والاسم يُكتب فقط إن لم يزاحم اسمًا قبله
/// في الجهة نفسها (الأسماء رأسية فعرضها نحو ١١px)؛ المزدحم يظهر نقطة بلا اسم حتى يُكبَّر الخط فيتباعد.
class _AxisSlot {
  final double x;
  final bool up, labeled;
  const _AxisSlot(this.x, this.up, this.labeled);
}

List<_AxisSlot> _axisLayout(List<TlItem> items, double w, int sel) {
  const gap = 12.0;
  var lastUp = -1e9, lastDown = -1e9;
  final out = <_AxisSlot>[];
  for (var i = 0; i < items.length; i++) {
    final x = ((items[i].y1 - _min) / (_max - _min)) * (w - 80) + 40;
    final up = lastUp <= lastDown; // الجهة التي آخر اسم فيها أبعد
    final gapOnSide = x - (up ? lastUp : lastDown);
    final labeled = gapOnSide >= gap || i == sel;
    if (labeled) {
      if (up) { lastUp = x; } else { lastDown = x; }
    }
    out.add(_AxisSlot(x, up, labeled));
  }
  return out;
}

class _AxisPainter extends CustomPainter {
  final List<TlItem> items;
  final int sel;
  _AxisPainter(this.items, this.sel);
  @override
  void paint(Canvas canvas, Size s) {
    final mid = s.height / 2;
    final line = Paint()..color = const Color(0x60808080)..strokeWidth = 2;
    canvas.drawLine(Offset(0, mid), Offset(s.width, mid), line);
    for (var y = -4000; y <= _max; y += 500) {
      final x = ((y - _min) / (_max - _min)) * (s.width - 80) + 40;
      canvas.drawLine(Offset(x, mid - 5), Offset(x, mid + 5), line);
      final tp = TextPainter(text: TextSpan(text: _yr(y), style: TextStyle(fontSize: 9, color: AsfarPalette.muted)), textDirection: TextDirection.rtl)..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, mid + 8));
    }
    final slots = _axisLayout(items, s.width, sel);
    for (var i = 0; i < items.length; i++) {
      final e = items[i];
      final x = slots[i].x;
      final up = slots[i].up;
      final y = mid + (up ? -34 : 34);
      final c = tlColorOf(e.src);
      canvas.drawLine(Offset(x, mid), Offset(x, y + (up ? 5 : -5)), Paint()..color = c..strokeWidth = 1);
      canvas.drawCircle(Offset(x, y), i == sel ? 6.5 : 4.5, Paint()..color = i == sel ? AsfarPalette.accent : c);
      if (!slots[i].labeled) continue;
      final tp = TextPainter(
        text: TextSpan(text: e.name, style: TextStyle(fontSize: 9, color: i == sel ? AsfarPalette.accentText : AsfarPalette.text, fontWeight: i == sel ? FontWeight.w800 : FontWeight.w400)),
        textDirection: TextDirection.rtl, maxLines: 1, ellipsis: '…',
      )..layout(maxWidth: (mid - 34 - 14).clamp(40.0, 150.0));
      // بند ١٦: الاسم يُكتب رأسيًا (مدوَّرًا) بدل الأفقي لمنع التداخل.
      canvas.save();
      canvas.translate(x, y + (up ? -7 : 7));
      canvas.rotate(up ? -math.pi / 2 : math.pi / 2);
      tp.paint(canvas, Offset(0, -tp.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_AxisPainter old) => old.sel != sel || old.items != items;
}

Offset _axisXy(TlItem e, double w, double h, int i, [List<_AxisSlot>? slots]) {
  final x = ((e.y1 - _min) / (_max - _min)) * (w - 80) + 40;
  final up = slots != null ? slots[i].up : i.isEven;
  return Offset(x, h / 2 + (up ? -34 : 34));
}

/// شريط الخط الزمني المدمج: سحب بإصبع للتحريك، وضمّ/مباعدة إصبعين لتكبير حر حول موضع الأصابع (بلا سقف عملي)،
/// والنقر على نقطة يحددها. أزرار +/− تبقى كما هي وتتشارك قيمة التكبير [zoom].
class _AxisScroller extends StatefulWidget {
  final List<TlItem> items;
  final double zoom, height;
  final ValueChanged<double> onZoom;
  final int sel;
  final void Function(int) onSel;
  const _AxisScroller({required this.items, required this.zoom, required this.onZoom, required this.height, required this.sel, required this.onSel});
  @override
  State<_AxisScroller> createState() => _AxisScrollerState();
}

const _kBaseW = 2600.0, _kMaxZoom = 1000.0;

class _AxisScrollerState extends State<_AxisScroller> {
  final sc = ScrollController();
  double _z0 = 1, _off0 = 0, _vw = 0;
  Offset _f0 = Offset.zero;
  double _lastZoom = 1;
  double? _pendingOff;

  @override
  void dispose() {
    sc.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_AxisScroller o) {
    super.didUpdateWidget(o);
    if (_pendingOff != null) {
      final off = _pendingOff!;
      _pendingOff = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (sc.hasClients) sc.jumpTo(off.clamp(0.0, sc.position.maxScrollExtent));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = _kBaseW * widget.zoom;
    final slots = _axisLayout(widget.items, width, widget.sel);
    return LayoutBuilder(builder: (c, k) {
      _vw = k.maxWidth;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: (d) {
          _z0 = widget.zoom;
          _off0 = sc.hasClients ? sc.offset : 0;
          _f0 = d.localFocalPoint;
        },
        onScaleUpdate: (d) {
          if (!sc.hasClients) return;
          if (d.pointerCount >= 2 && (d.scale - 1).abs() > 0.01) {
            final nz = (_z0 * d.scale).clamp(1.0, _kMaxZoom);
            final r = nz / _z0;
            // موضع الأصابع بالنسبة لحافة اليمين (الخط يبدأ من اليمين): نُبقي النقطة تحت الأصابع ثابتة.
            final rx = _off0 + (_vw - _f0.dx);
            _pendingOff = rx * r - (_vw - d.localFocalPoint.dx);
            if (nz != widget.zoom) widget.onZoom(nz);
          } else {
            // تحريك بإصبع واحد: الخط معكوس (الأقدم يمينًا) فالسحب يمينًا يزيد الإزاحة.
            sc.jumpTo((sc.offset + d.focalPointDelta.dx).clamp(0.0, sc.position.maxScrollExtent));
          }
        },
        onTapUp: (t) {
          final off = sc.hasClients ? sc.offset : 0.0;
          // موضع اللمسة داخل المحتوى: المحتوى يبدأ من اليمين مع reverse.
          final cx = width - (off + (_vw - t.localPosition.dx));
          final cy = t.localPosition.dy;
          var best = -1;
          var bd = 24.0;
          for (var i = 0; i < widget.items.length; i++) {
            final o = _axisXy(widget.items[i], width, widget.height, i, slots);
            final dist = (o - Offset(cx, cy)).distance;
            if (dist < bd) { bd = dist; best = i; }
          }
          if (best >= 0) widget.onSel(best);
        },
        child: SizedBox(
          height: widget.height,
          child: SingleChildScrollView(
            controller: sc,
            scrollDirection: Axis.horizontal,
            reverse: true,
            physics: const NeverScrollableScrollPhysics(),
            child: SizedBox(width: width, height: widget.height, child: CustomPaint(painter: _AxisPainter(widget.items, widget.sel))),
          ),
        ),
      );
    });
  }
}

/// الشاشة الكاملة بالعرض: تدوّر الشاشة وتعرض الخط الزمني ملء الشاشة؛ الخروج يعيد الوضع الرأسي.
class _FullAxis extends StatefulWidget {
  final List<TlItem> items;
  final double zoom;
  final Widget Function(TlItem) event;
  const _FullAxis({required this.items, required this.zoom, required this.event});
  @override
  State<_FullAxis> createState() => _FullAxisState();
}

class _FullAxisState extends State<_FullAxis> {
  late double zoom = widget.zoom;
  int sel = -1;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations(const []);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AsfarPalette.bg,
        body: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Row(children: [
                GestureDetector(
                  onTap: () => setState(() => zoom = (zoom / 1.5).clamp(1.0, _kMaxZoom)),
                  child: Container(width: 36, height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)), child: Text('−', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                ),
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => setState(() => zoom = (zoom * 1.5).clamp(1.0, _kMaxZoom)),
                  child: Container(width: 36, height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)), child: Text('+', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AsfarPalette.text))),
                ),
                const Spacer(),
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(width: 36, height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.inset, borderRadius: BorderRadius.circular(10)), child: Icon(Icons.fullscreen_exit, size: 20, color: AsfarPalette.text)),
                ),
              ]),
            ),
            Expanded(
              child: Center(
                child: _AxisScroller(items: widget.items, zoom: zoom, onZoom: (z) => setState(() => zoom = z), height: (h * .85).clamp(250.0, 420.0), sel: sel, onSel: (i) => setState(() => sel = i)),
              ),
            ),
            if (sel >= 0 && sel < widget.items.length)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text('${widget.items[sel].name} · ${_yr(widget.items[sel].y1)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AsfarPalette.accentText)),
              ),
          ]),
        ),
      ),
    );
  }
}
