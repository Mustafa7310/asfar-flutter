import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/light_menu.dart';
import '../core/theme.dart';
import '../data/timeline_data.dart';
import '../core/log.dart';

// حدود الخريطة (خط الطول -10..70 والعرض 10..53: تشمل إسبانيا والمغرب والحبشة والهند الغربية) بإسقاط Web Mercator لتطابق البلاطات.
const _lon0 = -10.0, _lon1 = 70.0, _lat0 = 10.0, _lat1 = 53.0, _tzBase = 4, _tzMax = 10;

double _ym(double lat) => math.log(math.tan(math.pi / 4 + lat * math.pi / 360));
final _yTop = _ym(_lat1), _yBot = _ym(_lat0);

/// نسبة ارتفاع الخريطة إلى عرضها بعد الإسقاط.
double get tlMapAspect => (_yTop - _yBot) / (2 * math.pi) * 360 / (_lon1 - _lon0);

Offset tlMapXy(TlItem p, double w, double h) => Offset(((p.lon ?? 0) - _lon0) / (_lon1 - _lon0) * w, (_yTop - _ym(p.lat ?? 0)) / (_yTop - _yBot) * h);

const _ua = 'AsfarApp/1.0 (Android; study app; contact via app store listing)';
const _maxCacheBytes = 40 * 1024 * 1024;

/// كاش بلاطات صغير على الجهاز (لا يزيد حجم التطبيق): يُقصّ تلقائيًا بحد أقصى ٤٠ ميجا.
class TileCache {
  static Directory? _dir;
  static final _mem = <String, Future<File?>>{};
  static var _pruned = false;

  static Future<Directory> _d() async {
    if (_dir != null) return _dir!;
    final base = await getTemporaryDirectory();
    final d = Directory('${base.path}/tl_tiles');
    if (!d.existsSync()) d.createSync(recursive: true);
    _dir = d;
    if (!_pruned) { _pruned = true; _prune(d); }
    return d;
  }

  static void _prune(Directory d) {
    try {
      final files = d.listSync().whereType<File>().toList();
      var total = files.fold<int>(0, (a, f) => a + f.lengthSync());
      if (total <= _maxCacheBytes) return;
      files.sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
      for (final f in files) {
        if (total <= _maxCacheBytes * 0.7) break;
        total -= f.lengthSync();
        f.deleteSync();
      }
    } catch (e) { quietCatch(e); }
  }

  /// OpenTopoMap أساسي ثم OpenStreetMap بديل؛ null عند عدم توفر إنترنت.
  static Future<File?> tile(int z, int x, int y) => _mem.putIfAbsent('$z/$x/$y', () async {
        try {
          final d = await _d();
          final f = File('${d.path}/${z}_${x}_$y.png');
          if (f.existsSync() && f.lengthSync() > 100) return f;
          for (final u in ['https://tile.opentopomap.org/$z/$x/$y.png', 'https://tile.openstreetmap.org/$z/$x/$y.png']) {
            try {
              final r = await http.get(Uri.parse(u), headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 10));
              if (r.statusCode == 200 && r.bodyBytes.length > 100) {
                await f.writeAsBytes(r.bodyBytes);
                return f;
              }
            } catch (e) { quietCatch(e); }
          }
        } catch (e) { quietCatch(e); }
        _mem.remove('$z/$x/$y');
        return null;
      });
}

class _TileLayer extends StatelessWidget {
  final double w, h, vw, vh;
  final TransformationController tc;
  const _TileLayer({required this.w, required this.h, required this.vw, required this.vh, required this.tc});

  static double _latOf(int ty, int n) => math.atan(_sinh(math.pi * (1 - 2 * ty / n))) * 180 / math.pi;
  static int _tyOf(double lat, int n) {
    final r = lat * math.pi / 180;
    return ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n).floor();
  }

  List<Widget> _tiles(int z, double lonA, double lonB, double latA, double latB) {
    final n = 1 << z;
    final tx0 = ((lonA + 180) / 360 * n).floor().clamp(0, n - 1), tx1 = ((lonB + 180) / 360 * n).floor().clamp(0, n - 1);
    final ty0 = _tyOf(latB.clamp(-80.0, 80.0), n).clamp(0, n - 1), ty1 = _tyOf(latA.clamp(-80.0, 80.0), n).clamp(0, n - 1);
    if ((tx1 - tx0 + 1) * (ty1 - ty0 + 1) > 80) return const [];
    final kids = <Widget>[];
    for (var tx = tx0; tx <= tx1; tx++) {
      for (var ty = ty0; ty <= ty1; ty++) {
        final lonL = tx / n * 360 - 180, lonR = (tx + 1) / n * 360 - 180;
        final left = (lonL - _lon0) / (_lon1 - _lon0) * w;
        final right = (lonR - _lon0) / (_lon1 - _lon0) * w;
        final top = (_yTop - _ym(_latOf(ty, n))) / (_yTop - _yBot) * h;
        final bottom = (_yTop - _ym(_latOf(ty + 1, n))) / (_yTop - _yBot) * h;
        kids.add(Positioned(
          key: ValueKey('$z/$tx/$ty'),
          left: left, top: top, width: right - left + .5, height: bottom - top + .5,
          child: FutureBuilder<File?>(
            future: TileCache.tile(z, tx, ty),
            builder: (c, s) => s.data == null ? const SizedBox.shrink() : Image.file(s.data!, fit: BoxFit.fill, gaplessPlayback: true),
          ),
        ));
      }
    }
    return kids;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: tc,
        builder: (c, _) {
          final sc = tc.value.getMaxScaleOnAxis();
          // مستوى البلاطات يتبع التكبير كما في خرائط جوجل (البلاطة ≈ ٢٥٦ نقطة على الشاشة).
          final z = math.log(sc * w * 360 / ((_lon1 - _lon0) * 256)) / math.ln2;
          final zi = z.round().clamp(_tzBase, _tzMax);
          final kids = <Widget>[..._tiles(_tzBase, _lon0, _lon1, _lat0, _lat1)];
          if (zi > _tzBase) {
            final tl = tc.toScene(Offset.zero), br = tc.toScene(Offset(vw, vh));
            double lonOf(double x) => _lon0 + x / w * (_lon1 - _lon0);
            double latOfY(double y) => math.atan(_sinh(_yTop - y / h * (_yTop - _yBot))) * 180 / math.pi;
            kids.addAll(_tiles(zi, lonOf(math.min(tl.dx, br.dx)), lonOf(math.max(tl.dx, br.dx)), latOfY(math.max(tl.dy, br.dy)), latOfY(math.min(tl.dy, br.dy))));
          }
          return Stack(clipBehavior: Clip.hardEdge, children: kids);
        },
      );
}

double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;

/// خريطة النقاط: خلفية بلاطات أونلاين (OpenTopoMap/OSM) مع كاش، ونقاط تعمل بدونها؛
/// التقاط النقطة بنصف قطر ثابت على الشاشة (~٢٢ نقطة) والأسبقية للأقرب ثم الأعلى رسمًا،
/// وعند تداخل عدة نقاط تظهر قائمة خفيفة للاختيار.
class TlMapView extends StatefulWidget {
  final List<TlItem> pts;
  final int sel;
  final void Function(int) onSel;
  final double? height;
  final Widget? corner;
  const TlMapView({super.key, required this.pts, required this.sel, required this.onSel, this.height, this.corner});
  @override
  State<TlMapView> createState() => _TlMapViewState();
}

class _TlMapViewState extends State<TlMapView> with SingleTickerProviderStateMixin {
  final tc = TransformationController();
  bool _initCam = false;
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));

  void _zoomTo(Offset c, double target, double vw, double vh) {
    final m = tc.value;
    final s0 = m.getMaxScaleOnAxis(), tx0 = m.storage[12], ty0 = m.storage[13];
    final tx1 = vw / 2 - target * c.dx, ty1 = vh / 2 - target * c.dy;
    _anim.reset();
    void tick() {
      final t = Curves.easeInOut.transform(_anim.value);
      final sc = s0 + (target - s0) * t;
      tc.value = Matrix4.identity()..translate(tx0 + (tx1 - tx0) * t, ty0 + (ty1 - ty0) * t)..scale(sc);
    }
    _anim.removeListener(tick);
    _anim.addListener(tick);
    _anim.forward();
  }

  @override
  void dispose() {
    _anim.dispose();
    tc.dispose();
    super.dispose();
  }

  Future<void> _tap(Offset local, double w, double h, BuildContext anchor, double vw, double vh) async {
    final scale = tc.value.getMaxScaleOnAxis();
    final radius = 22 / scale;
    final cl = _cluster(widget.pts, w, h, scale);
    _Cl? best;
    var bd = double.infinity;
    for (final c in cl) {
      final d = (c.o - local).distance;
      if (d <= radius && d < bd) { bd = d; best = c; }
    }
    if (best == null) return;
    if (best.ids.length == 1) { widget.onSel(best.ids.first); return; }
    // مجموعة: نكبّر عليها حتى تتفرق النقاط؛ وإن كانت النقاط متطابقة تقريبًا تظهر قائمة للاختيار.
    final pts = [for (final i in best.ids) tlMapXy(widget.pts[i], w, h)];
    var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) { minX = math.min(minX, p.dx); maxX = math.max(maxX, p.dx); minY = math.min(minY, p.dy); maxY = math.max(maxY, p.dy); }
    final spanPx = math.max(maxX - minX, maxY - minY) * scale;
    if (spanPx > 6 && scale < 59) {
      final fit = math.min(vw / math.max(maxX - minX, 1e-6), vh / math.max(maxY - minY, 1e-6)) * .6;
      _zoomTo(Offset((minX + maxX) / 2, (minY + maxY) / 2), fit.clamp(scale * 1.8, 60.0), vw, vh);
      return;
    }
    final pick = await showLightMenu<int>(anchor, [for (final i in best.ids.take(10)) (widget.pts[i].name, i)], width: 240);
    if (pick != null) widget.onSel(pick);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, k) {
        final w = k.maxWidth, h = widget.height ?? w * tlMapAspect;
        final cw = w * 2.2, ch = cw * tlMapAspect;
        if (!_initCam) {
          // الكاميرا الابتدائية صريحة: الشرق الأوسط (خط عرض ٣٠، خط طول ٤٠) في منتصف العرض بدل أوروبا.
          _initCam = true;
          final cx = (40 - _lon0) / (_lon1 - _lon0) * cw;
          final cy = (_yTop - _ym(30)) / (_yTop - _yBot) * ch;
          final sc = 1.6;
          tc.value = Matrix4.identity()..translate(w / 2 - sc * cx, h / 2 - sc * cy)..scale(sc);
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: w, height: h,
            child: Stack(children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: tc,
                  minScale: .5, maxScale: 60, constrained: false, panEnabled: true, scaleEnabled: true,
                  child: GestureDetector(
                    onTapUp: (t) => _tap(t.localPosition, cw, ch, context, w, h),
                    child: Container(
                      width: cw, height: ch, color: AsfarPalette.inset,
                      child: Stack(children: [
                        Positioned.fill(child: _TileLayer(w: cw, h: ch, vw: w, vh: h, tc: tc)),
                        Positioned.fill(child: CustomPaint(painter: _MapPainter(widget.pts, widget.sel, tc))),
                      ]),
                    ),
                  ),
                ),
              ),
              if (widget.corner != null) PositionedDirectional(top: 6, start: 6, child: widget.corner!),
              // إسناد الخلفية على الخريطة نفسها في الوضعين (شرط سياسة البلاط): مساهمو OpenStreetMap وOpenTopoMap.
              PositionedDirectional(
                bottom: 4, end: 4,
                child: IgnorePointer(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: w - 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: AsfarPalette.card.withValues(alpha: .85), borderRadius: BorderRadius.circular(6)),
                      child: FittedBox(fit: BoxFit.scaleDown, child: Text('© مساهمو OpenStreetMap · OpenTopoMap', style: TextStyle(fontSize: 10, color: AsfarPalette.muted))),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        );
      });
}

class _Cl {
  final List<int> ids;
  Offset o;
  _Cl(this.ids, this.o);
}

/// تجميع النقاط حسب مستوى التكبير (خلية ≈ ٣٠ نقطة على الشاشة): كل ما كبّرت تتفرق النقاط.
List<_Cl> _cluster(List<TlItem> pts, double w, double h, double scale) {
  final cell = 30 / scale;
  final m = <int, _Cl>{};
  final sums = <int, Offset>{};
  for (var i = 0; i < pts.length; i++) {
    final o = tlMapXy(pts[i], w, h);
    final k = (o.dx / cell).floor() * 100003 + (o.dy / cell).floor();
    final c = m.putIfAbsent(k, () => _Cl([], o));
    c.ids.add(i);
    sums[k] = (sums[k] ?? Offset.zero) + o;
  }
  for (final e in m.entries) { e.value.o = sums[e.key]! / e.value.ids.length.toDouble(); }
  return m.values.toList();
}

class _MapPainter extends CustomPainter {
  final List<TlItem> pts;
  final int sel;
  final TransformationController tc;
  _MapPainter(this.pts, this.sel, this.tc) : super(repaint: tc);
  @override
  void paint(Canvas canvas, Size s) {
    final sc = tc.value.getMaxScaleOnAxis();
    final cl = _cluster(pts, s.width, s.height, sc);
    final taken = <Rect>[];
    // النقاط المحددة تُرسم آخرًا لتبقى فوق.
    cl.sort((a, b) => (a.ids.contains(sel) ? 1 : 0).compareTo(b.ids.contains(sel) ? 1 : 0));
    for (final c in cl) {
      final isSel = c.ids.contains(sel);
      canvas.save();
      canvas.translate(c.o.dx, c.o.dy);
      canvas.scale(1 / sc);
      if (c.ids.length == 1) {
        final i = c.ids.first;
        final col = tlColorOf(pts[i].src);
        canvas.drawCircle(Offset.zero, isSel ? 7.5 : 5.5, Paint()..color = Colors.white);
        canvas.drawCircle(Offset.zero, isSel ? 6 : 4.5, Paint()..color = isSel ? AsfarPalette.accent : col);
        if (isSel || pts.length <= 60 || sc >= 3) {
          final tp = TextPainter(
            text: TextSpan(text: pts[i].name, style: TextStyle(fontSize: 9.5, color: isSel ? AsfarPalette.accentText : const Color(0xFF222222), fontWeight: isSel ? FontWeight.w800 : FontWeight.w600, backgroundColor: const Color(0x99FFFFFF))),
            textDirection: TextDirection.rtl,
          )..layout();
          final r = Rect.fromLTWH(c.o.dx * sc + 8, c.o.dy * sc - tp.height / 2, tp.width, tp.height);
          if (isSel || !taken.any((t) => t.overlaps(r))) {
            taken.add(r);
            tp.paint(canvas, Offset(8, -tp.height / 2));
          }
        }
      } else {
        final r = c.ids.length < 10 ? 11.0 : (c.ids.length < 100 ? 13.0 : 15.0);
        canvas.drawCircle(Offset.zero, r + 2, Paint()..color = Colors.white);
        canvas.drawCircle(Offset.zero, r, Paint()..color = isSel ? AsfarPalette.accent : const Color(0xFF3B6FB6));
        final tp = TextPainter(
          text: TextSpan(text: '${c.ids.length}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_MapPainter old) => old.sel != sel || old.pts != pts;
}

/// ملء الشاشة بالعرض؛ الخروج بنفس الأيقونة ويعيد الوضع الرأسي.
class TlFullMap extends StatefulWidget {
  final List<TlItem> pts;
  final int sel;
  const TlFullMap({super.key, required this.pts, required this.sel});
  @override
  State<TlFullMap> createState() => _TlFullMapState();
}

class _TlFullMapState extends State<TlFullMap> {
  late int sel = widget.sel;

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
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AsfarPalette.bg,
          body: SafeArea(
            child: LayoutBuilder(builder: (c, k) => Column(children: [
              Expanded(
                child: TlMapView(
                  pts: widget.pts, sel: sel, onSel: (i) => setState(() => sel = i), height: k.maxHeight - 28,
                  corner: GestureDetector(
                    onTap: () => Navigator.of(context).pop(sel),
                    child: Container(width: 36, height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: AsfarPalette.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: AsfarPalette.border)), child: Icon(Icons.fullscreen_exit, size: 20, color: AsfarPalette.text)),
                  ),
                ),
              ),
              SizedBox(height: 28, child: Center(child: Text(sel >= 0 && sel < widget.pts.length ? widget.pts[sel].name : 'تحت التطوير · © مساهمو OpenStreetMap · OpenTopoMap (CC-BY-SA)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AsfarPalette.muted)))),
            ])),
          ),
        ),
      );
}
