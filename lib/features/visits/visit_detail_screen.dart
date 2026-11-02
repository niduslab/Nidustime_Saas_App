import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import 'route_map.dart';
import 'tracking_models.dart';
import 'visit_widgets.dart';

/// One finished (or running) visit: the route on a map, distance and time, the phone's
/// battery from start to end, and everything that happened on the device on the way.
class VisitDetailScreen extends ConsumerStatefulWidget {
  const VisitDetailScreen({super.key, required this.visitId, this.title});
  final int visitId;
  final String? title;
  @override
  ConsumerState<VisitDetailScreen> createState() => _VisitDetailScreenState();
}

class _VisitDetailScreenState extends ConsumerState<VisitDetailScreen> {
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('visits/${widget.visitId}')));

  @override
  Widget build(BuildContext context) {
    // Pushed above the app shell, so it needs its own backdrop (it was drawing on black).
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title ?? 'Visit details')),
        body: AsyncBody<Map<String, dynamic>>(
          future: _future,
          onRetry: () => setState(() => _future = _load()),
          builder: (context, d) => _Body(d),
        ),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.d);
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.session;
    final v = asMap(d['visit']);
    final route = asList(d['route']).map(asMap).toList();
    final sum = asMap(d['summary']);
    final bat = asMap(sum['battery']);
    final started = utcOf(v['started_at'], s);
    final ended = utcOf(v['ended_at'], s);
    final minutes = started == null
        ? 0
        : (ended ?? DateTime.now().toUtc()).difference(started).inMinutes.clamp(0, 1 << 30);
    final good = route.where((r) => r['is_outlier'] != true).toList();
    final points = [for (final r in good) LatLng(asDouble(r['latitude']), asDouble(r['longitude']))];
    final trail = [
      for (final r in good)
        if (utcOf(r['recorded_at'], s) != null) TrailPoint(asDouble(r['latitude']), asDouble(r['longitude']), utcOf(r['recorded_at'], s)!),
    ];
    final events = asList(sum['events']).map(asMap).toList();
    final marks = <RouteMark>[
      if (points.isNotEmpty) RouteMark(points.first, Icons.play_arrow_rounded, kGreen),
      if (points.length > 1 && ended != null) RouteMark(points.last, Icons.flag_rounded, kInk),
      for (final e in events)
        if (!{'start', 'end'}.contains(e['event']) && e['latitude'] != null)
          RouteMark(LatLng(asDouble(e['latitude']), asDouble(e['longitude'])), eventInfo('${e['event']}').icon, eventInfo('${e['event']}').color),
    ];
    final offline = asInt(sum['offline_pings']);
    final pings = asInt(d['ping_count']);
    final missing = d['has_missing_pings'] == true;

    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
      FadeSlideIn(
        child: GlassPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(asStr(v['purpose']), style: const TextStyle(color: kInk, fontSize: 18, fontWeight: FontWeight.w800))),
              StatusChip(asStr(v['status'])),
            ]),
            if (asStr(v['client_name']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(asStr(v['client_name']), style: const TextStyle(color: kMuted, fontWeight: FontWeight.w600))),
            const SizedBox(height: 4),
            Text('${dayLabel(started, s)}  ·  ${clock(started, s)} – ${ended == null ? 'now' : clock(ended, s)}', style: const TextStyle(color: kMuted, fontSize: 13)),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      FadeSlideIn(index: 1, child: RouteMap(points: points, marks: marks, trail: trail, fmt: (t) => clock(t, s), height: 340)),
      const SizedBox(height: 12),
      FadeSlideIn(
        index: 2,
        child: GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.5,
          children: [
            StatTile(icon: Icons.timer_rounded, label: 'Duration', value: durationLabel(Duration(minutes: minutes)), color: kBlue),
            StatTile(icon: Icons.route_rounded, label: 'Distance', value: distanceLabel(asInt(sum['distance_meters'])), color: kBlue),
            StatTile(
              icon: batteryIcon(bat['end'] == null ? null : asInt(bat['end']), null),
              label: 'Battery',
              value: bat['start'] == null ? '--' : '${bat['start']}% → ${bat['end']}%',
              sub: bat['min'] == null ? null : 'lowest ${bat['min']}%',
              color: batteryColor(bat['min'] == null ? null : asInt(bat['min']), null),
            ),
            StatTile(icon: Icons.pin_drop_rounded, label: 'Location points', value: '$pings', sub: offline > 0 ? '$offline recorded offline' : 'all sent live', color: kInk),
          ],
        ),
      ),
      if (missing)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _Note(Icons.info_rounded, kAmber, 'Some samples never reached the server (${asInt(d['expected_ping_count']) - pings} missing), so parts of this route may be incomplete.'),
        )
      else if (offline > 0)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _Note(Icons.cloud_done_rounded, kGreen, '$offline points were recorded with no internet and uploaded later with their original time.'),
        ),
      const SizedBox(height: 18),
      const SectionHeader('Timeline', subtitle: 'What happened on the phone'),
      const SizedBox(height: 8),
      if (events.isEmpty)
        const GlassPanel(child: Text('Nothing unusual: no signal loss, battery warnings or location changes.', style: TextStyle(color: kMuted)))
      else
        GlassPanel(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
          child: Column(children: [
            for (var i = 0; i < events.length; i++) _EventRow(events[i], s, last: i == events.length - 1),
          ]),
        ),
    ]);
  }
}

class _Note extends StatelessWidget {
  const _Note(this.icon, this.color, this.text);
  final IconData icon;
  final Color color;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(color: kInk, fontSize: 12.5, height: 1.35))),
        ]),
      );
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.e, this.s, {required this.last});
  final Map<String, dynamic> e;
  final Session s;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final info = eventInfo(asStr(e['event']));
    final at = utcOf(e['recorded_at'], s);
    final bits = [
      if (e['battery_level'] != null) '${e['battery_level']}%${e['is_charging'] == true ? ' charging' : ''}',
      if (asStr(e['network_type']).isNotEmpty) asStr(e['network_type']) == 'none' ? 'no internet' : asStr(e['network_type']),
    ];
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 34,
          child: Column(children: [
            const SizedBox(height: 8),
            Container(width: 26, height: 26, decoration: BoxDecoration(color: info.color.withValues(alpha: 0.14), shape: BoxShape.circle), child: Icon(info.icon, size: 15, color: info.color)),
            if (!last) Expanded(child: Container(width: 2, margin: const EdgeInsets.only(top: 4), color: kTileBorder)),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(info.label, style: const TextStyle(color: kInk, fontWeight: FontWeight.w700, fontSize: 14)),
              Text([clock(at, s, seconds: true), ...bits].join('  ·  '), style: const TextStyle(color: kMuted, fontSize: 12)),
            ]),
          ),
        ),
      ]),
    );
  }
}
