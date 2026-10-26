import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/ui/fx.dart';

/// A marker on the route: start, end, or something that happened on the device.
class RouteMark {
  const RouteMark(this.point, this.icon, this.color, {this.label});
  final LatLng point;
  final IconData icon;
  final Color color;
  final String? label;
}

/// The route as a line on an OpenStreetMap base. The line and markers are drawn by the
/// app, so with no signal the map tiles go blank but the route is still shown.
class RouteMap extends StatefulWidget {
  const RouteMap({super.key, required this.points, this.marks = const [], this.live = false, this.height = 240});
  final List<LatLng> points;
  final List<RouteMark> marks;

  /// Follow the newest point and show the pulsing "you are here" dot.
  final bool live;
  final double height;

  @override
  State<RouteMap> createState() => _RouteMapState();
}

class _RouteMapState extends State<RouteMap> {
  final _controller = MapController();
  bool _ready = false;

  @override
  void didUpdateWidget(RouteMap old) {
    super.didUpdateWidget(old);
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
    final MapOptions options;
    if (pts.length >= 2 && !widget.live) {
      options = MapOptions(
        initialCameraFit: CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(36), maxZoom: 18),
        onMapReady: () => _ready = true,
      );
    } else {
      options = MapOptions(initialCenter: pts.isEmpty ? const LatLng(23.8103, 90.4125) : pts.last, initialZoom: pts.isEmpty ? 4 : 16.5, onMapReady: () => _ready = true);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: widget.height,
        child: Stack(children: [
          FlutterMap(
            mapController: _controller,
            options: options,
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.niduslab.nidustime'),
              if (pts.length >= 2) PolylineLayer(polylines: [Polyline(points: pts, strokeWidth: 5, color: kBlue, borderStrokeWidth: 2, borderColor: Colors.white)]),
              MarkerLayer(markers: [
                for (final m in widget.marks)
                  Marker(
                    point: m.point,
                    width: 30,
                    height: 30,
                    child: Container(
                      decoration: BoxDecoration(color: m.color, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)]),
                      child: Icon(m.icon, size: 15, color: Colors.white),
                    ),
                  ),
                if (widget.live && pts.isNotEmpty) Marker(point: pts.last, width: 44, height: 44, child: const _Pulse()),
              ]),
              const SimpleAttributionWidget(source: Text('© OpenStreetMap')),
            ],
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
