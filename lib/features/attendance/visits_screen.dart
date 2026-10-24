import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

String _uuid() {
  final r = Random.secure();
  String h(int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${h(8)}-${h(4)}-4${h(3)}-${'89ab'[r.nextInt(4)]}${h(3)}-${h(12)}';
}

/// Visit tracking. Pings are collected while the app is in the foreground and
/// batched to `visits/sync-pings` (replaying a batch is safe: the server drops
/// duplicate client_uuid). Background tracking is NOT implemented yet.
class VisitsScreen extends ConsumerStatefulWidget {
  const VisitsScreen({super.key});
  @override
  ConsumerState<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends ConsumerState<VisitsScreen> {
  late Future<_VisitsData> _future = _load();
  Timer? _timer;
  final _queue = <Map<String, dynamic>>[];
  int _pingCount = 0;

  Future<_VisitsData> _load() async {
    final id = ref.session.employeeId;
    final cfg = asMap(unwrap(await ref.api.get('visits/tracking-config')));
    final active = asMap(asMap(unwrap(await ref.api.get('employee/$id/visits/active')))['visit']);
    final list = parsePage(await ref.api.get('employee/$id/visits', query: {'per_page': 30})).rows;
    final d = _VisitsData(cfg, active.isEmpty ? null : active, list);
    if (d.active != null) _startPinging(d);
    return d;
  }

  void _reload() => setState(() { _future = _load(); });

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startPinging(_VisitsData d) {
    _timer?.cancel();
    final every = max(30, d.config['ping_interval_seconds'] == null ? 120 : asInt(d.config['ping_interval_seconds']));
    _timer = Timer.periodic(Duration(seconds: every), (_) => _ping(d));
  }

  Future<void> _ping(_VisitsData d) async {
    try {
      final p = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      _queue.add({
        'client_uuid': _uuid(),
        'latitude': p.latitude,
        'longitude': p.longitude,
        'accuracy': p.accuracy,
        'speed': p.speed,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      });
      _pingCount++;
      if (_queue.length >= 5) await _sync(d);
    } catch (_) {
      // Missed ping: route will have a gap; end() reports the expected count.
    }
  }

  Future<void> _sync(_VisitsData d) async {
    final max = asInt(d.config['max_pings_per_sync']) == 0 ? 500 : asInt(d.config['max_pings_per_sync']);
    while (_queue.isNotEmpty) {
      final batch = _queue.take(max).toList();
      await ref.api.post('visits/sync-pings', body: {'employee_id': ref.session.employeeId, 'visit_id': d.active!['id'], 'pings': batch});
      _queue.removeRange(0, batch.length);
    }
  }

  Future<Map<String, double>?> _where() async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
      return {'latitude': pos.latitude, 'longitude': pos.longitude};
    } catch (_) {
      return null;
    }
  }

  Future<void> _start(BuildContext context) async {
    final purpose = TextEditingController();
    final client = TextEditingController();
    final ok = await showFormSheet(
      context,
      title: 'Start visit',
      fields: (_) => [
        TextField(controller: purpose, maxLength: 255, decoration: const InputDecoration(labelText: 'Purpose')),
        TextField(controller: client, decoration: const InputDecoration(labelText: 'Client (optional)')),
      ],
      submitLabel: 'Start',
      onSubmit: () async {
        if (purpose.text.trim().isEmpty) throw 'Purpose is required';
        final loc = await _where();
        await ref.api.post('visits/start', body: {
          'employee_id': ref.session.employeeId,
          'purpose': purpose.text.trim(),
          if (client.text.trim().isNotEmpty) 'client_name': client.text.trim(),
          'client_uuid': _uuid(),
          'location': ?loc,
        });
      },
    );
    if (ok) {
      _pingCount = 0;
      _reload();
    }
  }

  Future<void> _end(_VisitsData d) async {
    if (!await confirm(context, 'End this visit?', action: 'End visit')) return;
    try {
      _timer?.cancel();
      final loc = await _where();
      await _sync(d);
      await ref.api.post('visits/${d.active!['id']}/end', body: {
        'expected_ping_count': _pingCount,
        'location': ?loc,
      });
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
      _startPinging(d);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.session;
    return ScreenFrame(
      title: 'My Visits',
      child: AsyncBody<_VisitsData>(
        future: _future,
        onRetry: _reload,
        builder: (context, d) {
          final enabled = d.config['visit_tracking_enabled'] == true;
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
              if (!enabled) const GlassCard(child: Text('Visit tracking is turned off for your company.')),
              if (enabled && d.active != null)
                GlassCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const StatusChip('active'),
                    const SizedBox(height: 8),
                    Text(asStr(d.active!['purpose']), style: Theme.of(context).textTheme.titleMedium),
                    Text('Started ${hm(displayWall(asStr(d.active!['started_at']), s))}'),
                    const SizedBox(height: 4),
                    Text('Location is recorded while this app is open.', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 12),
                    FilledButton.icon(onPressed: () => _end(d), icon: const Icon(Icons.stop_rounded), label: const Text('End visit')),
                  ]),
                ),
              if (enabled && d.active == null)
                FilledButton.icon(onPressed: () => _start(context), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Start visit')),
              const SizedBox(height: 16),
              Text('History', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (d.history.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No visits yet'))),
              for (final v in d.history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(asStr(v['purpose']), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${asStr(v['started_at']).split(RegExp('[ T]')).first} · ${v['duration_minutes'] == null ? '--' : fmtMinutes(asInt(v['duration_minutes']))}',
                              style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ),
                      StatusChip(asStr(v['status'])),
                    ]),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}

class _VisitsData {
  _VisitsData(this.config, this.active, this.history);
  final Map<String, dynamic> config;
  final Map<String, dynamic>? active;
  final List<Map<String, dynamic>> history;
}
