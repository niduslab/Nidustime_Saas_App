import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/ui/fx.dart';
import 'tile_cache.dart';
import 'tracking_models.dart';

/// A marker on the route: start, end, or something that happened on the device.
class RouteMark {
  const RouteMark(this.point, this.icon, this.color, {this.label});
  final LatLng point;
  final IconData icon;
  final Color color;
  final String? label;
}

/// One place the employee stayed for a while.
class RouteStop {
  const RouteStop(this.point, this.from, this.to);
  final LatLng point;
  final DateTime from, to;
  Duration get length => to.difference(from);
}

/// Places where the phone stayed within [radius] metres for at least [minStay].
List<RouteStop> findStops(List<TrailPoint> trail, {double radius = 60, Duration minStay = const Duration(minutes: 3)}) {
  final stops = <RouteStop>[];
  var i = 0;
  while (i < trail.length) {
    var j = i + 1;
    while (j < trail.length && distanceMeters(trail[i].latitude, trail[i].longitude, trail[j].latitude, trail[j].longitude) <= radius) {
      j++;
    }
    final last = trail[j - 1];
    if (j - i >= 2 && last.time.difference(trail[i].time) >= minStay) {
      var la = 0.0, lo = 0.0;
      for (var k = i; k < j; k++) {
        la += trail[k].latitude;
        lo += trail[k].longitude;
      }
      stops.add(RouteStop(LatLng(la / (j - i), lo / (j - i)), trail[i].time, last.time));
      i = j;
    } else {
      i++;
    }
  }
  return stops;
}

String _len(Duration d) => d.inHours > 0 ? '${d.inHours}h ${d.inMinutes % 60}m' : '${d.inMinutes}m';

/// The route on a clean base map. The line, stops and time stamps are drawn by the app;
/// tiles seen before are kept on the phone, so with no signal the map still shows.
class RouteMap extends StatefulWidget {
  const RouteMap({super.key, required this.points, this.marks = const [], this.trail = const [], this.fmt, this.live = false, this.height = 240});
  final List<LatLng> points;
  final List<RouteMark> marks;

  /// Same route with times: enables stop markers and tap-for-time stamps.
  final List<TrailPoint> trail;

  /// Formats an instant for display in the employee's clock (e.g. `06:12 PM`).
  final String Function(DateTime utc)? fmt;

  /// Follow the newest point and show the pulsing "you are here" dot.
  final bool live;
  final double height;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  final _controller = MapController();
  final _client = openTileClient();
  bool _ready = false;
  ({LatLng at, String title, String sub})? _picked;

  @override
  void initState() {
    super.initState();
    _warm();
  }

  void _warm() {
    if (widget.points.isEmpty) return;
    // Live: keep the area around the phone available offline.
    if (widget.live) prefetchTiles(widget.points.last);
  }

  @override
  void didUpdateWidget(RouteMap old) {
    super.didUpdateWidget(old);
    if (old.points.isEmpty && widget.points.isNotEmpty) _warm();
    if (_ready && widget.live && widget.points.isNotEmpty && (old.points.isEmpty || old.points.last != widget.points.last)) {
      _controller.move(widget.points.last, _controller.camera.zoom);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pts = widget.points;
    final fmt = widget.fmt;
    final trail = widget.trail;
    final stops = fmt == null ? const <RouteStop>[] : findStops(trail);
    // A few evenly spaced time stamps along the way (skipping the ends).
    final stamps = <TrailPoint>[];
    if (fmt != null && trail.length > 6) {
      const want = 6;
      for (var k = 1; k <= want; k++) {
        stamps.add(trail[(trail.length - 1) * k ~/ (want + 1)]);
      }
    }

    final MapOptions options;
    if (pts.length >= 2 && !widget.live) {
      options = MapOptions(
        initialCameraFit: CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(44), maxZoom: 17),
        onMapReady: () => _ready = true,
        onTap: (_, _) => setState(() => _picked = null),
      );
    } else {
      options = MapOptions(
        initialCenter: pts.isEmpty ? const LatLng(23.8103, 90.4125) : pts.last,
        initialZoom: pts.isEmpty ? 4 : 16.5,
        onMapReady: () => _ready = true,
        onTap: (_, _) => setState(() => _picked = null),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: SizedBox(
        height: widget.height,
        child: Stack(children: [
          FlutterMap(
            mapController: _controller,
            options: options,
            children: [
              TileLayer(
                urlTemplate: tileUrl,
                userAgentPackageName: 'com.niduslab.nidustime',
                maxNativeZoom: 19,
                tileProvider: NetworkTileProvider(httpClient: _client),
                // Never let a missing tile (offline) leave a hole in the map.
                errorTileCallback: (_, _, _) {},
              ),
              if (pts.length >= 2)
                PolylineLayer(polylines: [
                  Polyline(points: pts, strokeWidth: 8, color: Colors.white, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                  Polyline(points: pts, strokeWidth: 5, color: kBlue, strokeCap: StrokeCap.round, strokeJoin: StrokeJoin.round),
                ]),
              MarkerLayer(markers: [
                // Small time stamps along the path.
                for (final p in stamps)
                  Marker(
                    point: LatLng(p.latitude, p.longitude),
                    width: 70,
                    height: 40,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _picked = (at: LatLng(p.latitude, p.longitude), title: fmt(p.time), sub: 'Passed here')),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)]),
                          child: Text(fmt!(p.time), style: const TextStyle(color: kInk, fontSize: 10, fontWeight: FontWeight.w700)),
                        ),
                        Container(width: 8, height: 8, margin: const EdgeInsets.only(top: 2), decoration: BoxDecoration(color: kBlue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5))),
                      ]),
                    ),
                  ),
                // Where the employee stayed, and for how long.
                for (final s in stops)
                  Marker(
                    point: s.point,
                    width: 74,
                    height: 56,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _picked = (at: s.point, title: 'Stayed ${_len(s.length)}', sub: '${fmt!(s.from)} – ${fmt(s.to)}')),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(color: kAmber, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white, width: 1.5), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5)]),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.schedule_rounded, size: 11, color: Colors.white),
                            const SizedBox(width: 3),
                            Text(_len(s.length), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                          ]),
                        ),
                        const Icon(Icons.arrow_drop_down_rounded, color: kAmber, size: 20),
                      ]),
                    ),
                  ),
                for (final m in widget.marks)
                  Marker(
                    point: m.point,
                    width: 34,
                    height: 34,
                    child: Container(
                      decoration: BoxDecoration(color: m.color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5), boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 7)]),
                      child: Icon(m.icon, size: 17, color: Colors.white),
                    ),
                  ),
                if (widget.live && pts.isNotEmpty) Marker(point: pts.last, width: 44, height: 44, child: const _Pulse()),
              ]),
              const RichAttributionWidget(
                alignment: AttributionAlignment.bottomLeft,
                showFlutterMapAttribution: false,
                attributions: [TextSourceAttribution(tileAttribution)],
              ),
            ],
          ),
          if (_picked != null)
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.96), borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10)]),
                child: Row(children: [
                  const Icon(Icons.place_rounded, color: kBlue, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(_picked!.title, style: const TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 14)),
                      Text(_picked!.sub, style: const TextStyle(color: kMuted, fontSize: 12)),
                    ]),
                  ),
                ]),
              ),
            ),
          Positioned(
            right: 10,
            bottom: 26,
            child: _RoundBtn(
              icon: Icons.my_location_rounded,
              onTap: () {
                if (pts.length >= 2 && !widget.live) {
                  _controller.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(44), maxZoom: 17));
                } else if (pts.isNotEmpty) {
                  _controller.move(pts.last, 16.5);
                }
              },
            ),
          ),
          if (pts.isEmpty)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0xE6FFFFFF),
                child: Center(child: Text('Waiting for the first location…', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600))),
              ),
            ),
        ]),
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)]),
          child: Icon(icon, size: 20, color: kInk),
        ),
      );
}

class _Pulse extends StatefulWidget {
  const _Pulse();
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(alignment: Alignment.center, children: [
          Container(width: 16 + 28 * _c.value, height: 16 + 28 * _c.value, decoration: BoxDecoration(shape: BoxShape.circle, color: kBlue.withValues(alpha: 0.28 * (1 - _c.value)))),
          Container(width: 16, height: 16, decoration: BoxDecoration(color: kBlue, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 3))),
        ]),
      );
}
