import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tracker_store.dart';
import 'tracking_models.dart';

/// What the screen shows about the visit in progress and the health of tracking.
@immutable
class TrackerState {
  const TrackerState({
    this.ready = false,
    this.visit,
    this.closing,
    this.pending = 0,
    this.discarded = 0,
    this.pingCount = 0,
    this.distance = 0,
    this.lastFix,
    this.lastRecordedAt,
    this.battery,
    this.net = const NetInfo('other'),
    this.gpsOn = true,
    this.perm = Perm.denied,
    this.lastSyncAt,
    this.syncing = false,
    this.error,
    this.background = false,
    this.trail = const [],
  });

  final bool ready;

  /// Route of the visit in progress, oldest first (what this phone has recorded or fetched).
  final List<TrailPoint> trail;

  /// The visit being tracked right now (null when none).
  final Map<String, dynamic>? visit;

  /// A finished visit whose end is still waiting to reach the server.
  final Map<String, dynamic>? closing;

  /// Samples and operations recorded on this phone that the server does not have yet.
  final int pending;
  final int discarded;
  final int pingCount;
  final double distance; // metres
  final Fix? lastFix;
  final DateTime? lastRecordedAt;
  final BatteryInfo? battery;
  final NetInfo net;
  final bool gpsOn;
  final Perm perm;
  final DateTime? lastSyncAt;
  final bool syncing;
  final String? error;
  final bool background;

  bool get active => visit != null;

  /// Why tracking may be losing data right now; empty when everything is fine.
  List<String> get problems => [
        if (active && !perm.granted) 'Location permission is off',
        if (active && !gpsOn) 'Location services are off',
        if (active && (battery?.level ?? 100) <= 5 && battery?.charging != true) 'Battery critically low',
      ];

  List<String> get warnings => [
        if (active && (battery?.level ?? 100) <= 20 && (battery?.level ?? 100) > 5 && battery?.charging != true) 'Battery low',
        if (active && !net.online) 'No internet: samples are being saved on this phone',
        if (active && perm == Perm.whileInUse && !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) 'Allow "Always" location so tracking continues in the background',
      ];

  TrackerState copy({
    bool? ready,
    Object? visit = _keep,
    Object? closing = _keep,
    int? pending,
    int? discarded,
    int? pingCount,
    double? distance,
    Fix? lastFix,
    DateTime? lastRecordedAt,
    BatteryInfo? battery,
    NetInfo? net,
    bool? gpsOn,
    Perm? perm,
    DateTime? lastSyncAt,
    bool? syncing,
    Object? error = _keep,
    bool? background,
    List<TrailPoint>? trail,
  }) =>
      TrackerState(
        trail: trail ?? this.trail,
        ready: ready ?? this.ready,
        visit: identical(visit, _keep) ? this.visit : visit as Map<String, dynamic>?,
        closing: identical(closing, _keep) ? this.closing : closing as Map<String, dynamic>?,
        pending: pending ?? this.pending,
        discarded: discarded ?? this.discarded,
        pingCount: pingCount ?? this.pingCount,
        distance: distance ?? this.distance,
        lastFix: lastFix ?? this.lastFix,
        lastRecordedAt: lastRecordedAt ?? this.lastRecordedAt,
        battery: battery ?? this.battery,
        net: net ?? this.net,
        gpsOn: gpsOn ?? this.gpsOn,
        perm: perm ?? this.perm,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
        syncing: syncing ?? this.syncing,
        error: identical(error, _keep) ? this.error : error as String?,
        background: background ?? this.background,
      );
}

const Object _keep = Object();

/// Records where the employee goes during a visit and gets it to the server,
/// whatever the signal does.
///
///  * Everything is written to durable storage the moment it happens (start, each
///    sample, end), so a dead battery or a killed app loses nothing already recorded.
///  * Each sample carries the state of the phone: battery level and charging, network,
///    GPS on/off, foreground/background, accuracy, speed, device. On top of the regular
///    samples, a sample marked with an `event` is written whenever something changes
///    (offline, GPS off, battery low, charger plugged ...) so a quiet stretch of the route
///    is explained rather than disputed.
///  * Samples are uploaded in order, in batches, when there is a connection; each has its
///    own uuid so re-sending after a dropped connection can never double-count.
///  * Starting and ending a visit also work offline: they sit in the same ordered queue.
class VisitTracker extends StateNotifier<TrackerState> {
  VisitTracker({required this.env, required this.store, required this.api, required this.employeeId, this.timerFactory = Timer.periodic, this.syncEvery = const Duration(seconds: 30)})
      : super(const TrackerState());

  final TrackerEnv env;
  final TrackerStore store;
  final TrackerApi api;
  final int employeeId;
  final Timer Function(Duration, void Function(Timer)) timerFactory;
  final Duration syncEvery;

  // Tuning that does not need a setting.
  static const _lowBattery = 20;
  static const _criticalBattery = 5;
  static const _minGap = Duration(seconds: 10);
  static const _moveMeters = 50.0;
  static const _maxAccuracyForDistance = 100.0;

  final List<Map<String, dynamic>> _ops = [];
  Future<void> _io = Future.value();
  StreamSubscription<Fix>? _fixSub;
  StreamSubscription<bool>? _gpsSub;
  StreamSubscription<BatteryInfo>? _batSub;
  StreamSubscription<NetInfo>? _netSub;
  Timer? _beat;
  Timer? _syncTimer;
  bool _syncing = false;
  DateTime? _retryAt;
  int _failures = 0;
  bool _lowSent = false, _criticalSent = false;
  Fix? _lastRecordedFix;
  String _appState = 'foreground';
  bool _disposed = false;

  Duration get _interval => Duration(seconds: max(30, (state.visit?['interval'] as int?) ?? 120));
  int get _maxPerSync => (state.visit?['max_per_sync'] as int?) ?? ((state.closing?['max_per_sync'] as int?) ?? 500);

  // ------------------------------------------------------------------ restore

  /// Reads whatever was on disk and picks up where the phone left off: a visit still
  /// in progress resumes recording, queued operations resume uploading.
  Future<void> restore() async {
    final raw = await store.readState();
    final lines = await store.readOps();
    _ops
      ..clear()
      ..addAll([
        for (final l in lines)
          if (_tryDecode(l) case final m?) m,
      ]);

    Map<String, dynamic>? visit, closing;
    var pings = 0;
    var distance = 0.0;
    var discarded = 0;
    if (raw != null) {
      final s = _tryDecode(raw) ?? {};
      visit = (s['visit'] as Map?)?.cast<String, dynamic>();
      closing = (s['closing'] as Map?)?.cast<String, dynamic>();
      pings = (s['pings'] as int?) ?? 0;
      distance = ((s['distance'] as num?) ?? 0).toDouble();
      discarded = (s['discarded'] as int?) ?? 0;
    }
    final battery = await env.battery();
    final net = await env.network();
    final trail = visit == null
        ? <TrailPoint>[]
        : [
            for (final o in _ops)
              if (o['op'] == 'ping' && DateTime.tryParse('${o['recorded_at']}') != null)
                TrailPoint((o['latitude'] as num).toDouble(), (o['longitude'] as num).toDouble(), DateTime.parse('${o['recorded_at']}').toUtc(), event: o['event'] as String?),
          ];
    state = state.copy(
      ready: true,
      trail: trail,
      visit: visit,
      closing: closing,
      pingCount: pings,
      distance: distance,
      discarded: discarded,
      pending: _ops.length,
      battery: battery,
      net: net,
      gpsOn: await env.gpsEnabled(),
      perm: await env.permission(),
    );
    _netSub?.cancel();
    _netSub = env.networkChanges().listen(_onNet, onError: (_) {});
    if (visit != null) await _attach(resume: true);
    _startSyncTimer();
    unawaited(sync());
  }

  Map<String, dynamic>? _tryDecode(String l) {
    try {
      final d = jsonDecode(l);
      return d is Map ? d.cast<String, dynamic>() : null;
    } catch (_) {
      return null; // a torn last line after a crash is skipped, never fatal
    }
  }

  // -------------------------------------------------------------- start / end

  /// Begin a visit. Works with no signal: the start is queued and uploaded later.
  /// Returns an error message, or null on success.
  Future<String?> start({required String purpose, String? client, String? notes, int intervalSeconds = 120, int maxPerSync = 500}) async {
    if (state.active) return 'A visit is already in progress.';
    if (state.closing != null) return 'The last visit is still being uploaded. Connect to the internet to finish it, then start a new one.';
    var perm = await env.permission();
    if (!perm.granted) perm = await env.requestPermission();
    if (!perm.granted) return 'Allow location access to track a visit.';
    if (!await env.gpsEnabled()) return 'Turn on location services to track a visit.';

    final fix = await env.currentFix();
    final uuid = newUuid();
    final startedAt = env.now().toUtc();
    final visit = <String, dynamic>{
      'uuid': uuid,
      'server_id': null,
      'purpose': purpose.trim(),
      'client_name': (client ?? '').trim(),
      'notes': (notes ?? '').trim(),
      'started_at': startedAt.toIso8601String(),
      'interval': intervalSeconds,
      'max_per_sync': maxPerSync,
    };
    _ops.clear(); // nothing older can be pending: a visit cannot start while one is closing
    await _writeOps();
    state = state.copy(visit: visit, pingCount: 0, distance: 0, pending: 0, perm: perm, lastFix: fix, error: null, trail: const []);
    _lastRecordedFix = null;
    await _addOp({
      'op': 'start',
      'client_uuid': uuid,
      'purpose': visit['purpose'],
      if ((visit['client_name'] as String).isNotEmpty) 'client_name': visit['client_name'],
      if ((visit['notes'] as String).isNotEmpty) 'notes': visit['notes'],
      'started_at': visit['started_at'],
      if (fix != null) 'location': {'latitude': fix.latitude, 'longitude': fix.longitude},
    });
    await _saveState();
    await _attach();
    await _record(event: 'start', fix: fix);
    unawaited(sync(force: true));
    return null;
  }

  /// Finish the visit. Works with no signal as well; the end is queued behind the samples.
  Future<void> end({String? notes}) async {
    final v = state.visit;
    if (v == null) return;
    final fix = await env.currentFix() ?? state.lastFix;
    await _record(event: 'end', fix: fix);
    await _detach();
    final endedAt = env.now().toUtc();
    await _addOp({
      'op': 'end',
      'ended_at': endedAt.toIso8601String(),
      'expected_ping_count': state.pingCount,
      if ((notes ?? '').trim().isNotEmpty) 'notes': notes!.trim(),
      if (fix != null) 'location': {'latitude': fix.latitude, 'longitude': fix.longitude},
    });
    state = state.copy(visit: null, closing: {...v, 'ended_at': endedAt.toIso8601String()}, trail: const []);
    await _saveState();
    unawaited(sync(force: true));
  }

  /// A visit already running on the server (started on another device, or after a reinstall).
  Future<void> adopt(Map<String, dynamic> serverVisit, {int intervalSeconds = 120, int maxPerSync = 500}) async {
    if (state.active || state.closing != null) return;
    final visit = <String, dynamic>{
      'uuid': serverVisit['client_uuid'] ?? newUuid(),
      'server_id': serverVisit['id'],
      'purpose': serverVisit['purpose'] ?? '',
      'client_name': serverVisit['client_name'] ?? '',
      'notes': serverVisit['notes'] ?? '',
      'started_at': _asUtcIso(serverVisit['started_at']),
      'interval': intervalSeconds,
      'max_per_sync': maxPerSync,
    };
    state = state.copy(visit: visit, error: null);
    await _saveState();
    await _attach();
    await _record(event: 'tracking_resumed', fix: await env.currentFix());
  }

  /// The server no longer has this visit open (auto-closed as abandoned, or ended elsewhere).
  /// Stops recording and clears it, otherwise the phone keeps timing and pinging a dead visit.
  Future<void> discardEnded() async {
    final v = state.visit;
    if (v == null || v['server_id'] == null) return; // never uploaded: the start is still queued
    await _detach();
    _ops.clear();
    await _writeOps();
    state = state.copy(visit: null, pingCount: 0, distance: 0, pending: 0, trail: const []);
    _lastRecordedFix = null;
    await _saveState();
  }

  String _asUtcIso(dynamic v) => DateTime.tryParse('${v ?? ''}')?.toUtc().toIso8601String() ?? env.now().toUtc().toIso8601String();

  // ---------------------------------------------------------------- listening

  Future<void> _attach({bool resume = false}) async {
    await _detach();
    _fixSub = env.fixes(_interval).listen(_onFix, onError: (_) {});
    _gpsSub = env.gpsChanges().listen(_onGps, onError: (_) {});
    _batSub = env.batteryChanges().listen(_onBattery, onError: (_) {});
    _beat = timerFactory(_interval, (_) => unawaited(_heartbeat()));
    if (resume) await _record(event: 'tracking_resumed', fix: await env.currentFix() ?? state.lastFix);
  }

  Future<void> _detach() async {
    await _fixSub?.cancel();
    await _gpsSub?.cancel();
    await _batSub?.cancel();
    _fixSub = _gpsSub = _batSub = null;
    _beat?.cancel();
    _beat = null;
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = timerFactory(syncEvery, (_) {
      if (_ops.isNotEmpty || state.closing != null) unawaited(sync());
    });
  }

  /// After a restart the phone only remembers what it has not uploaded; the points the
  /// server already has are fetched and put in front so the map shows the whole route.
  void seedTrail(List<TrailPoint> earlier) {
    if (earlier.isEmpty) return;
    final first = state.trail.isEmpty ? null : state.trail.first.time;
    final head = [for (final p in earlier) if (first == null || p.time.isBefore(first)) p];
    if (head.isEmpty) return;
    _emit((s) => s.copy(trail: [...head, ...s.trail]));
  }

  /// Stops the streams without touching saved data (sign-out, app teardown).
  Future<void> suspend() async {
    await _detach();
    await _netSub?.cancel(); // watched for the life of the tracker: a finished visit still has uploads to make
    _netSub = null;
    _syncTimer?.cancel();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(suspend());
    super.dispose();
  }

  void _emit(TrackerState Function(TrackerState) f) {
    if (!_disposed && mounted) state = f(state);
  }

  // -------------------------------------------------------------------- events

  void _onFix(Fix f) {
    _emit((s) => s.copy(lastFix: f));
    if (!state.active) return;
    final last = state.lastRecordedAt;
    final moved = _lastRecordedFix == null ? double.infinity : distanceMeters(_lastRecordedFix!.latitude, _lastRecordedFix!.longitude, f.latitude, f.longitude);
    final since = last == null ? const Duration(days: 1) : env.now().difference(last);
    if (since >= _interval || (moved >= _moveMeters && since >= _minGap)) unawaited(_record(fix: f));
  }

  Future<void> _heartbeat() async {
    if (!state.active) return;
    final last = state.lastRecordedAt;
    if (last != null && env.now().difference(last) < _interval * 0.9) return;
    final fix = await env.currentFix() ?? state.lastFix;
    await _record(event: 'heartbeat', fix: fix);
  }

  void _onGps(bool on) {
    if (on == state.gpsOn) return;
    _emit((s) => s.copy(gpsOn: on));
    if (state.active) unawaited(_record(event: on ? 'gps_on' : 'gps_off'));
  }

  void _onBattery(BatteryInfo b) {
    final prev = state.battery;
    _emit((s) => s.copy(battery: b));
    if (!state.active) return;
    final level = b.level ?? 100;
    if (b.charging == true || level > _lowBattery + 5) {
      _lowSent = false;
      _criticalSent = false;
    }
    if (prev?.charging != null && b.charging != null && prev!.charging != b.charging) {
      unawaited(_record(event: b.charging! ? 'charging_started' : 'charging_stopped'));
    }
    if (b.charging != true && level <= _criticalBattery && !_criticalSent) {
      _criticalSent = true;
      _lowSent = true;
      unawaited(_record(event: 'battery_critical'));
    } else if (b.charging != true && level <= _lowBattery && !_lowSent) {
      _lowSent = true;
      unawaited(_record(event: 'battery_low'));
    }
  }

  void _onNet(NetInfo n) {
    final was = state.net;
    _emit((s) => s.copy(net: n));
    if (was.online == n.online) return;
    if (state.active) unawaited(_record(event: n.online ? 'online' : 'offline'));
    if (n.online) {
      _failures = 0;
      _retryAt = null;
      unawaited(sync(force: true));
    }
  }

  /// Wire to the app lifecycle.
  Future<void> onLifecycle(AppLifecycleState s) async {
    final bg = s == AppLifecycleState.paused || s == AppLifecycleState.hidden || s == AppLifecycleState.detached;
    final fg = s == AppLifecycleState.resumed;
    if (!bg && !fg) return;
    final next = bg ? 'background' : 'foreground';
    if (next == _appState) return;
    _appState = next;
    _emit((st) => st.copy(background: bg));
    if (!state.active) return;
    if (fg) {
      // Permission or GPS may have been changed in system settings while away.
      final perm = await env.permission();
      final gps = await env.gpsEnabled();
      final regained = !state.perm.granted && perm.granted;
      final lost = state.perm.granted && !perm.granted;
      _emit((st) => st.copy(perm: perm, gpsOn: gps));
      if (lost) await _record(event: 'permission_denied');
      if (regained) await _record(event: 'permission_granted');
      unawaited(sync());
    }
    await _record(event: bg ? 'app_background' : 'app_foreground');
  }

  // ------------------------------------------------------------------ recording

  /// Writes one sample to disk and queues it for upload. [event] marks why it exists
  /// (null for a plain position sample). Without a fix of its own it reuses the last
  /// known position, because a sample needs coordinates to be stored.
  Future<void> _record({String? event, Fix? fix}) async {
    final f = fix ?? state.lastFix ?? await env.currentFix();
    if (f == null) return; // never seen a position yet: nothing meaningful to store
    final now = env.now().toUtc();
    final battery = state.battery ?? await env.battery();
    final isMock = f.isMock;
    final ping = <String, dynamic>{
      'op': 'ping',
      'client_uuid': newUuid(),
      'latitude': f.latitude,
      'longitude': f.longitude,
      'recorded_at': now.toIso8601String(),
      if (f.accuracy != null) 'accuracy': _r(f.accuracy!),
      if (f.altitude != null) 'altitude': _r(f.altitude!),
      if (f.speed != null && f.speed! >= 0) 'speed': _r(f.speed!),
      if (f.heading != null && f.heading! >= 0) 'heading': _r(f.heading!),
      if (battery.level != null) 'battery_level': battery.level!.clamp(0, 100),
      if (battery.charging != null) 'is_charging': battery.charging,
      'battery_state': battery.state,
      'network_type': state.net.type,
      'gps_enabled': state.gpsOn,
      'app_state': _appState,
      'device_model': env.deviceModel,
      if (isMock) 'is_mock_location': true,
      if (event != null) 'event': event,
    };

    var distance = state.distance;
    final prev = _lastRecordedFix;
    final useForDistance = (f.accuracy ?? 0) <= _maxAccuracyForDistance;
    if (prev != null && useForDistance) {
      final d = distanceMeters(prev.latitude, prev.longitude, f.latitude, f.longitude);
      if (d < 5000) distance += d; // a bigger jump is a bad fix, not walking
    }
    if (useForDistance) _lastRecordedFix = f;

    await _addOp(ping);
    final trail = [...state.trail, TrailPoint(f.latitude, f.longitude, now, event: event)];
    if (trail.length > 3000) trail.removeRange(0, trail.length - 3000);
    _emit((s) => s.copy(pingCount: s.pingCount + 1, distance: distance, lastRecordedAt: now, lastFix: f, trail: trail));
    await _saveState();
    if (state.net.online && _ops.length >= 5) unawaited(sync());
  }

  double _r(double v) => (v * 100).round() / 100;

  // ------------------------------------------------------------------ persistence

  Future<void> _addOp(Map<String, dynamic> op) {
    _ops.add(op);
    _emit((s) => s.copy(pending: _ops.length));
    return _enqueueIo(() => store.appendOp(encodeOp(op)));
  }

  Future<void> _writeOps() => _enqueueIo(() => store.writeOps([for (final o in _ops) encodeOp(o)]));

  Future<void> _saveState() => _enqueueIo(() => store.writeState(
        state.visit == null && state.closing == null
            ? null
            : jsonEncode({'visit': state.visit, 'closing': state.closing, 'pings': state.pingCount, 'distance': state.distance, 'discarded': state.discarded}),
      ));

  /// All disk writes run one after another so an append can never interleave with a rewrite.
  Future<void> _enqueueIo(Future<void> Function() job) {
    _io = _io.then((_) => job()).catchError((Object e) {
      if (kDebugMode) debugPrint('TRACKER store error: $e');
    });
    return _io;
  }

  // ------------------------------------------------------------------------- sync

  /// Upload what is waiting, oldest first. Safe to call at any time; only one run happens at once.
  Future<void> sync({bool force = false}) async {
    if (_syncing || _disposed) return;
    if (_ops.isEmpty && state.closing == null) return;
    if (!force && _retryAt != null && env.now().isBefore(_retryAt!)) return;
    if (!state.net.online && !force) return;

    _syncing = true;
    _emit((s) => s.copy(syncing: true));
    try {
      while (_ops.isNotEmpty) {
        final head = _ops.first;
        switch (head['op']) {
          case 'start':
            await _sendStart(head);
          case 'end':
            await _sendEnd(head);
          default:
            await _sendPings();
        }
        await _writeOps();
        _emit((s) => s.copy(pending: _ops.length));
      }
      _failures = 0;
      _retryAt = null;
      _emit((s) => s.copy(lastSyncAt: env.now(), error: null));
    } on TrackerApiError catch (e) {
      _failures++;
      // 2, 4, 8 ... capped at 5 minutes. A restored connection clears this at once.
      _retryAt = env.now().add(Duration(seconds: min(300, 2 << min(_failures, 7))));
      _emit((s) => s.copy(error: e.offline ? 'Waiting for internet' : e.message));
    } catch (e) {
      _failures++;
      _retryAt = env.now().add(Duration(seconds: min(300, 2 << min(_failures, 7))));
      _emit((s) => s.copy(error: '$e'));
    } finally {
      _syncing = false;
      _emit((s) => s.copy(syncing: false));
    }
  }

  Future<void> _sendStart(Map<String, dynamic> op) async {
    final body = {...op}..remove('op');
    try {
      final res = await api.post('visits/start', {'employee_id': employeeId, ...body});
      _setServerId(_idFrom(res));
    } on TrackerApiError catch (e) {
      if (e.status == 409) {
        // The server already has an active visit for this employee (a retry whose answer
        // was lost, or one started elsewhere): carry on under that one.
        _setServerId(e.data?['active_visit_id']);
      } else {
        rethrow;
      }
    }
    _ops.removeAt(0);
  }

  Future<void> _sendEnd(Map<String, dynamic> op) async {
    final id = _currentServerId();
    if (id == null) {
      // The start never reached the server (the visit has no id): nothing to close.
      throw TrackerApiError('Waiting for the visit to be created on the server');
    }
    final body = {...op}..remove('op');
    try {
      await api.post('visits/$id/end', body);
    } on TrackerApiError catch (e) {
      if (e.status != 404 && e.status != 422) rethrow; // already ended / gone: treat as done
    }
    _ops.removeAt(0);
    _emit((s) => s.copy(closing: null));
    await _saveState();
  }

  Future<void> _sendPings() async {
    final id = _currentServerId();
    final batch = <Map<String, dynamic>>[];
    for (final o in _ops) {
      if (o['op'] != 'ping') break;
      batch.add(o);
      if (batch.length >= _maxPerSync) break;
    }
    if (batch.isEmpty) {
      _ops.removeAt(0); // an unknown op kind must never block the queue
      return;
    }
    final now = env.now().toUtc();
    List<Map<String, dynamic>> payload(List<Map<String, dynamic>> src) => [
          for (final o in src)
            {
              ...o,
              // Arrived in a replay rather than live: more than a minute after it was recorded.
              'is_offline_sync': now.difference(DateTime.tryParse('${o['recorded_at']}') ?? now).inSeconds > 90,
            }..remove('op'),
        ];

    Future<void> send(List<Map<String, dynamic>> src) async {
      try {
        await api.post('visits/sync-pings', {'employee_id': employeeId, if (id != null) 'visit_id': id, 'pings': payload(src)});
      } on TrackerApiError catch (e) {
        if (e.status == 422) {
          // The server rejected something in this batch. Find it, drop only it, keep the rest.
          if (src.length == 1) {
            _emit((s) => s.copy(discarded: s.discarded + 1));
            return;
          }
          final mid = src.length ~/ 2;
          await send(src.sublist(0, mid));
          await send(src.sublist(mid));
          return;
        }
        rethrow;
      }
    }

    await send(batch);
    _ops.removeRange(0, batch.length);
    await _saveState();
  }

  dynamic _idFrom(dynamic res) {
    final d = res is Map ? (res['data'] ?? res) : null;
    return d is Map ? d['id'] : null;
  }

  dynamic _currentServerId() => state.visit?['server_id'] ?? state.closing?['server_id'];

  void _setServerId(dynamic id) {
    if (id == null) return;
    final key = state.visit != null ? 'visit' : 'closing';
    final v = {...?(key == 'visit' ? state.visit : state.closing), 'server_id': id};
    _emit((s) => key == 'visit' ? s.copy(visit: v) : s.copy(closing: v));
  }
}
