import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/light_menu.dart';
import '../core/theme.dart';
import '../data/timeline_data.dart';

// حدود الخريطة (خط الطول 5..66 والعرض 12..46) بإسقاط Web Mercator لتطابق البلاطات.
const _lon0 = 5.0, _lon1 = 66.0, _lat0 = 12.0, _lat1 = 46.0, _tz = 5;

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
    } catch (_) {}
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
            } catch (_) {}
          }
        } catch (_) {}
        _mem.remove('$z/$x/$y');
        return null;
      });
}

class _TileLayer extends StatelessWidget {
  final double w, h;
  const _TileLayer({required this.w, required this.h});

  @override
  Widget build(BuildContext context) {
    const n = 1 << _tz;
    final tx0 = ((_lon0 + 180) / 360 * n).floor(), tx1 = ((_lon1 + 180) / 360 * n).floor();
    double latOf(int ty) => math.atan(_sinh(math.pi * (1 - 2 * ty / n))) * 180 / math.pi;
    final ty0 = ((1 - math.log(math.tan(_lat1 * math.pi / 180) + 1 / math.cos(_lat1 * math.pi / 180)) / math.pi) / 2 * n).floor();
    final ty1 = ((1 - math.log(math.tan(_lat0 * math.pi / 180) + 1 / math.cos(_lat0 * math.pi / 180)) / math.pi) / 2 * n).floor();
    final kids = <Widget>[];
    for (var tx = tx0; tx <= tx1; tx++) {
      for (var ty = ty0; ty <= ty1; ty++) {
        final lonL = tx / n * 360 - 180, lonR = (tx + 1) / n * 360 - 180;
        final left = (lonL - _lon0) / (_lon1 - _lon0) * w;
        final right = (lonR - _lon0) / (_lon1 - _lon0) * w;
        final top = (_yTop - _ym(latOf(ty))) / (_yTop - _yBot) * h;
        final bottom = (_yTop - _ym(latOf(ty + 1))) / (_yTop - _yBot) * h;
        kids.add(Positioned(
          left: left, top: top, width: right - left + .5, height: bottom - top + .5,
          child: FutureBuilder<File?>(
            future: TileCache.tile(_tz, tx, ty),
            builder: (c, s) => s.data == null ? const SizedBox.shrink() : Image.file(s.data!, fit: BoxFit.fill, gaplessPlayback: true),
          ),
        ));
      }
    }
    return Stack(clipBehavior: Clip.hardEdge, children: kids);
  }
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

class _TlMapViewState extends State<TlMapView> {
  final tc = TransformationController();

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  Future<void> _tap(Offset local, double w, double h, BuildContext anchor) async {
    final scale = tc.value.getMaxScaleOnAxis();
    final radius = 22 / scale;
    final c = <(int, double)>[];
    for (var i = 0; i < widget.pts.length; i++) {
      final d = (tlMapXy(widget.pts[i], w, h) - local).distance;
      if (d <= radius) c.add((i, d));
    }
    if (c.isEmpty) return;
    c.sort((a, b) {
      final k = a.$2.compareTo(b.$2);
      return k != 0 ? k : b.$1.compareTo(a.$1);
    });
    final close = c.where((x) => x.$2 - c.first.$2 < 8 / scale).toList();
    if (close.length == 1) { widget.onSel(close.first.$1); return; }
    final pick = await showLightMenu<int>(anchor, [for (final x in close.take(8)) (widget.pts[x.$1].name, x.$1)], width: 240);
    if (pick != null) widget.onSel(pick);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, k) {
        final w = k.maxWidth, h = widget.height ?? w * tlMapAspect;
        final cw = w * 2.2, ch = cw * tlMapAspect;
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: w, height: h,
            child: Stack(children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: tc,
                  minScale: .5, maxScale: 10, constrained: false, panEnabled: true, scaleEnabled: true,
                  child: GestureDetector(
                    onTapUp: (t) => _tap(t.localPosition, cw, ch, context),
                    child: Container(
                      width: cw, height: ch, color: AsfarPalette.inset,
                      child: Stack(children: [
                        Positioned.fill(child: _TileLayer(w: cw, h: ch)),
                        Positioned.fill(child: CustomPaint(painter: _MapPainter(widget.pts, widget.sel))),
                      ]),
                    ),
                  ),
                ),
              ),
              if (widget.corner != null) PositionedDirectional(top: 6, start: 6, child: widget.corner!),
            ]),
          ),
        );
      });
}

class _MapPainter extends CustomPainter {
  final List<TlItem> pts;
  final int sel;
  _MapPainter(this.pts, this.sel);
  @override
  void paint(Canvas canvas, Size s) {
    for (var i = 0; i < pts.length; i++) {
      final o = tlMapXy(pts[i], s.width, s.height);
      final c = tlColorOf(pts[i].src);
      canvas.drawCircle(o, i == sel ? 7.5 : 5.5, Paint()..color = Colors.white);
      canvas.drawCircle(o, i == sel ? 6 : 4.5, Paint()..color = i == sel ? AsfarPalette.accent : c);
      if (i == sel || pts.length <= 60) {
        final tp = TextPainter(
          text: TextSpan(text: pts[i].name, style: TextStyle(fontSize: 9.5, color: i == sel ? AsfarPalette.accentText : const Color(0xFF222222), fontWeight: i == sel ? FontWeight.w800 : FontWeight.w600, backgroundColor: const Color(0x99FFFFFF))),
          textDirection: TextDirection.rtl,
        )..layout();
        tp.paint(canvas, Offset(o.dx + 8, o.dy - tp.height / 2));
      }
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
