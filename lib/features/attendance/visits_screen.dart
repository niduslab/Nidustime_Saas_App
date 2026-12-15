import '../../core/ui/loader.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/json.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import '../visits/route_map.dart';
import '../visits/tracking_models.dart';
import '../visits/visit_detail_screen.dart';
import '../visits/visit_provider.dart';
import '../visits/visit_tracker.dart';
import '../visits/visit_widgets.dart';

/// My Visits. The tracker (see visit_tracker.dart) records the route and the phone's
/// state to local storage and uploads when there is a connection; this screen shows
/// what it is doing and the history from the server.
class VisitsScreen extends ConsumerStatefulWidget {
  const VisitsScreen({super.key});
  @override
  ConsumerState<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends ConsumerState<VisitsScreen> {
  Map<String, dynamic> _config = const {};
  bool _configLoaded = false;
  List<Map<String, dynamic>> _history = const [];
  bool _loading = true;
  String? _historyError;
  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int get _interval => _config['ping_interval_seconds'] == null ? 120 : asInt(_config['ping_interval_seconds']);
  int get _maxPerSync => asInt(_config['max_pings_per_sync']) == 0 ? 500 : asInt(_config['max_pings_per_sync']);

  Future<void> _load() async {
    final id = ref.session.employeeId;
    final tracker = ref.read(visitTrackerProvider.notifier);
    setState(() => _loading = true);
    // Each call stands alone: with no signal the screen still opens and works from what
    // is on the phone.
    try {
      _config = asMap(unwrap(await ref.api.get('visits/tracking-config')));
      _configLoaded = true;
    } catch (_) {}
    try {
      _history = parsePage(await ref.api.get('employee/$id/visits', query: {'per_page': 30})).rows;
      _historyError = null;
    } catch (e) {
      _historyError = '$e';
    }
    try {
      final st = ref.read(visitTrackerProvider);
      final active = asMap(asMap(unwrap(await ref.api.get('employee/$id/visits/active')))['visit']);
      if (active.isNotEmpty && !st.active && st.closing == null) {
        await tracker.adopt({...active, 'started_at': utcOf(active['started_at'], ref.session)?.toIso8601String()}, intervalSeconds: _interval, maxPerSync: _maxPerSync);
      }
      // Server closed it (auto-abandoned after the cutoff) but the phone still runs it: drop it.
      final local = ref.read(visitTrackerProvider).visit;
      if (local != null && local['server_id'] != null && (active.isEmpty || active['id'] != local['server_id'])) {
        await tracker.discardEnded();
        _seeded = false;
      }
      // Put the part of the route the server already has in front of what this phone holds.
      final now = ref.read(visitTrackerProvider);
      final sid = now.visit?['server_id'];
      if (!_seeded && sid != null && now.trail.length < now.pingCount + 1) {
        _seeded = true;
        final full = asMap(unwrap(await ref.api.get('visits/$sid')));
        tracker.seedTrail([
          for (final r in asList(full['route']).map(asMap))
            if (r['is_outlier'] != true && utcOf(r['recorded_at'], ref.session) != null) TrailPoint(asDouble(r['latitude']), asDouble(r['longitude']), utcOf(r['recorded_at'], ref.session)!, event: r['event'] as String?),
        ]);
      }
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  /// Play "prominent disclosure": shown before any location permission prompt, once until the user agrees.
  Future<bool> _locationDisclosure() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('visit_location_disclosure_ok') == true) return true;
    if (!mounted) return false;
    final agreed = await confirm(
      context,
      'NidusTime collects location data to record your route during an active visit, even when the app is closed or not in use. '
      'Tracking starts only when you tap Start tracking and stops when you end the visit. '
      'Your location is used only for your own visit records and is not shared with third parties or used for ads.',
      action: 'Agree',
    );
    if (agreed) await prefs.setBool('visit_location_disclosure_ok', true);
    return agreed;
  }

  Future<void> _start() async {
    if (!await _locationDisclosure()) return;
    final purpose = TextEditingController();
    final client = TextEditingController();
    final notes = TextEditingController();
    final tracker = ref.read(visitTrackerProvider.notifier);
    final ok = await showFormSheet(
      context,
      title: 'Start visit',
      submitLabel: 'Start tracking',
      fields: (_) => [
        TextField(controller: purpose, maxLength: 255, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Purpose of visit')),
        TextField(controller: client, decoration: const InputDecoration(labelText: 'Client / place (optional)')),
        TextField(controller: notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
        const _Explainer(),
      ],
      onSubmit: () async {
        if (purpose.text.trim().isEmpty) throw 'Purpose is required';
        final err = await tracker.start(purpose: purpose.text, client: client.text, notes: notes.text, intervalSeconds: _interval, maxPerSync: _maxPerSync);
        if (err != null) throw err;
      },
    );
    if (ok && mounted) toast(context, 'Visit started. Your route is being recorded.');
  }

  Future<void> _end() async {
    final st = ref.read(visitTrackerProvider);
    final offline = !st.net.online;
    if (!await confirm(context, offline ? 'End this visit? You are offline, so it will be saved on this phone and sent when the internet is back.' : 'End this visit?', action: 'End visit')) return;
    await ref.read(visitTrackerProvider.notifier).end();
    if (!mounted) return;
    toast(context, offline ? 'Visit ended and saved on this phone. It will upload automatically.' : 'Visit ended.');
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final st = ref.watch(visitTrackerProvider);
    // Refresh the history once an upload finishes (a visit that just synced shows up).
    ref.listen<int>(visitTrackerProvider.select((s) => s.pending), (prev, next) {
      if ((prev ?? 0) > 0 && next == 0) _load();
    });
    final enabled = !_configLoaded || _config['visit_tracking_enabled'] != false || st.active;

    return ScreenFrame(
      title: 'My Visits',
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 130), children: [
          if (!enabled)
            const GlassPanel(child: Text('Visit tracking is turned off for your company.', style: TextStyle(color: kMuted))),
          if (enabled) ...[
            FadeSlideIn(child: _HealthCard(st)),
            const SizedBox(height: 12),
            if (st.closing != null) FadeSlideIn(index: 1, child: _ClosingCard(st)),
            if (st.active) FadeSlideIn(index: 1, child: _ActiveCard(st, onEnd: _end)),
            if (!st.active && st.closing == null)
              FadeSlideIn(
                index: 1,
                child: Pressable(
                  onTap: _start,
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF2563EB), Color(0xFF4F8CFF)]), borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: kBlue.withValues(alpha: 0.32), blurRadius: 22, offset: const Offset(0, 10))]),
                    child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(Icons.play_arrow_rounded, color: Colors.white),
                      SizedBox(width: 8),
                      Text('Start visit', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 22),
          const SectionHeader('Visit history'),
          const SizedBox(height: 8),
          if (_loading && _history.isEmpty)
            const Padding(padding: EdgeInsets.all(28), child: Center(child: AppLoader()))
          else if (_history.isEmpty)
            GlassPanel(child: Center(child: Text(_historyError != null ? 'Cannot load history right now.\n$_historyError' : 'No visits yet', textAlign: TextAlign.center, style: const TextStyle(color: kMuted))))
          else
            for (var i = 0; i < _history.length; i++)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: FadeSlideIn(index: i.clamp(0, 6), child: _HistoryTile(_history[i]))),
        ]),
      ),
    );
  }
}

class _Explainer extends StatelessWidget {
  const _Explainer();
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: kBlue.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14)),
        child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.shield_rounded, size: 18, color: kBlue),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'While the visit runs, this phone records your location, battery level, charging, signal and GPS status. Everything is saved on the phone first and uploaded when there is internet.',
              style: TextStyle(fontSize: 12.5, color: kInk, height: 1.35),
            ),
          ),
        ]),
      );
}

/// Two tiles per row, each row as tall as its tallest tile, no extra spacing.
Widget _tilePairs(List<Widget> tiles) => Column(children: [
      for (var i = 0; i < tiles.length; i += 2)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: 8),
              Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink()),
            ]),
          ),
        ),
    ]);

/// Whether tracking can be trusted right now, so a gap can be explained before it happens.
class _HealthCard extends ConsumerWidget {
  const _HealthCard(this.st);
  final TrackerState st;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = st.battery;
    final level = b?.level;
    final permText = switch (st.perm) {
      Perm.always => 'Always allowed',
      Perm.whileInUse => 'While using app',
      Perm.deniedForever => 'Blocked in settings',
      Perm.denied => 'Not allowed',
    };
    final bad = st.problems;
    final warn = st.warnings;
    return GlassPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(shape: BoxShape.circle, color: bad.isNotEmpty ? kRed : (warn.isNotEmpty ? kAmber : kGreen)),
          ),
          const SizedBox(width: 8),
          Text(st.active ? (bad.isNotEmpty ? 'Tracking has a problem' : 'Tracking is working') : 'Phone check', style: const TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 15)),
          const Spacer(),
          if (st.syncing) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 10),
        // Tiles size to their content (a fixed-ratio grid overflowed and left gaps).
        _tilePairs([
            StatTile(icon: batteryIcon(level, b?.charging), label: 'Battery', value: level == null ? 'Unknown' : '$level%', sub: b?.charging == true ? 'Charging' : (b?.charging == false ? 'On battery' : null), color: batteryColor(level, b?.charging)),
            StatTile(icon: st.gpsOn ? Icons.location_on_rounded : Icons.location_off_rounded, label: 'Location', value: st.gpsOn ? 'On' : 'Off', sub: permText, color: st.gpsOn && st.perm.granted ? kGreen : kRed),
            StatTile(icon: st.net.online ? Icons.wifi_rounded : Icons.wifi_off_rounded, label: 'Internet', value: st.net.online ? st.net.type : 'Offline', sub: st.net.online ? null : 'Saving on phone', color: st.net.online ? kGreen : kAmber),
            StatTile(
              icon: st.pending == 0 ? Icons.cloud_done_rounded : Icons.cloud_upload_rounded,
              label: 'Upload',
              value: st.pending == 0 ? 'Up to date' : '${st.pending} waiting',
              sub: st.lastSyncAt == null ? null : 'Last ${clock(st.lastSyncAt!.toUtc(), ref.session)}',
              color: st.pending == 0 ? kGreen : kAmber,
            ),
        ]),
        for (final t in [...bad, ...warn])
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Icon(bad.contains(t) ? Icons.error_rounded : Icons.warning_amber_rounded, size: 16, color: bad.contains(t) ? kRed : kAmber),
              const SizedBox(width: 6),
              Expanded(child: Text(t, style: const TextStyle(fontSize: 12.5, color: kInk, fontWeight: FontWeight.w600))),
            ]),
          ),
        if (st.error != null && st.pending > 0)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(st.error!, style: const TextStyle(fontSize: 12, color: kMuted))),
      ]),
    );
  }
}

class _ActiveCard extends ConsumerWidget {
  const _ActiveCard(this.st, {required this.onEnd});
  final TrackerState st;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.session;
    final v = st.visit!;
    final started = DateTime.tryParse('${v['started_at']}')?.toUtc();
    final pts = [for (final p in st.trail) LatLng(p.latitude, p.longitude)];
    return GlassPanel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const StatusChip('active'),
          const Spacer(),
          if (!st.net.online) const Icon(Icons.wifi_off_rounded, size: 16, color: kAmber),
        ]),
        const SizedBox(height: 8),
        Text(asStr(v['purpose']), style: const TextStyle(color: kInk, fontSize: 18, fontWeight: FontWeight.w800)),
        if (asStr(v['client_name']).isNotEmpty) Text(asStr(v['client_name']), style: const TextStyle(color: kMuted, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text('Started ${clock(started, s)}', style: const TextStyle(color: kMuted, fontSize: 13)),
        const SizedBox(height: 10),
        StreamBuilder<int>(
          stream: Stream.periodic(const Duration(seconds: 1), (i) => i),
          builder: (_, _) {
            final d = started == null ? Duration.zero : DateTime.now().toUtc().difference(started);
            String p(int n) => n.toString().padLeft(2, '0');
            return Text('${p(d.inHours)}:${p(d.inMinutes % 60)}:${p(d.inSeconds % 60)}', style: const TextStyle(color: kBlue, fontSize: 34, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]));
          },
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: StatTile(icon: Icons.route_rounded, label: 'Distance', value: distanceLabel(st.distance), color: kBlue)),
          const SizedBox(width: 8),
          Expanded(child: StatTile(icon: Icons.pin_drop_rounded, label: 'Points saved', value: '${st.pingCount}', sub: st.lastRecordedAt == null ? null : 'Last ${clock(st.lastRecordedAt!.toUtc(), s)}')),
        ]),
        const SizedBox(height: 12),
        RouteMap(points: pts, trail: st.trail, fmt: (t) => clock(t, s), live: true, height: 260, marks: [if (pts.isNotEmpty) RouteMark(pts.first, Icons.play_arrow_rounded, kGreen)]),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: kRed, minimumSize: const Size.fromHeight(50)),
          onPressed: onEnd,
          icon: const Icon(Icons.stop_rounded),
          label: const Text('End visit'),
        ),
      ]),
    );
  }
}

class _ClosingCard extends ConsumerWidget {
  const _ClosingCard(this.st);
  final TrackerState st;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GlassPanel(
      tint: kAmber.withValues(alpha: 0.08),
      child: Row(children: [
        const Icon(Icons.cloud_upload_rounded, color: kAmber),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('"${asStr(st.closing!['purpose'])}" finished', style: const TextStyle(color: kInk, fontWeight: FontWeight.w800)),
            Text(st.net.online ? 'Uploading ${st.pending} items…' : 'Saved on this phone. It will upload when the internet is back.', style: const TextStyle(color: kMuted, fontSize: 12.5)),
          ]),
        ),
        TextButton(onPressed: () => ref.read(visitTrackerProvider.notifier).sync(force: true), child: const Text('Retry')),
      ]),
    );
  }
}

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile(this.v);
  final Map<String, dynamic> v;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.session;
    final started = utcOf(v['started_at'], s);
    final ended = utcOf(v['ended_at'], s);
    final id = asInt(v['id']);
    // Old rows saved a wrong 0m; the real length is always end minus start.
    final mins = started != null && ended != null ? ended.difference(started).inMinutes : v['duration_minutes'];
    return Pressable(
      onTap: id == 0 ? null : () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => VisitDetailScreen(visitId: id, title: asStr(v['purpose'])))),
      child: GlassPanel(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: kBlue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
            child: const Icon(Icons.place_rounded, color: kBlue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asStr(v['purpose']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 2),
              Text(
                '${dayLabel(started, s)}  ·  ${clock(started, s)}${ended == null ? '' : ' – ${clock(ended, s)}'}${mins == null ? '' : '  ·  ${durationLabel(Duration(minutes: asInt(mins)))}'}',
                style: const TextStyle(color: kMuted, fontSize: 12),
              ),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            StatusChip(asStr(v['status'])),
            const SizedBox(height: 6),
            const Icon(Icons.chevron_right_rounded, color: kMuted, size: 20),
          ]),
        ]),
      ),
    );
  }
}
