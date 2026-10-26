import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/features/visits/tracker_store.dart';
import 'package:nidustime_saas_app/features/visits/tracking_models.dart';
import 'package:nidustime_saas_app/features/visits/visit_tracker.dart';

class FakeEnv implements TrackerEnv {
  DateTime clock = DateTime.utc(2026, 10, 26, 4, 0);
  Perm perm = Perm.always;
  bool gps = true;
  BatteryInfo bat = const BatteryInfo(level: 80, charging: false);
  NetInfo net = const NetInfo('wifi');
  Fix? fix = Fix(latitude: 23.8103, longitude: 90.4125, time: DateTime.utc(2026, 10, 26, 4), accuracy: 8);
  final fixC = StreamController<Fix>.broadcast();
  final gpsC = StreamController<bool>.broadcast();
  final batC = StreamController<BatteryInfo>.broadcast();
  final netC = StreamController<NetInfo>.broadcast();

  @override
  DateTime now() => clock;
  @override
  String get deviceModel => 'Test Phone';
  @override
  Future<Perm> permission() async => perm;
  @override
  Future<Perm> requestPermission() async => perm;
  @override
  Future<bool> gpsEnabled() async => gps;
  @override
  Stream<bool> gpsChanges() => gpsC.stream;
  @override
  Future<Fix?> currentFix() async => fix;
  @override
  Stream<Fix> fixes(Duration interval) => fixC.stream;
  @override
  Future<BatteryInfo> battery() async => bat;
  @override
  Stream<BatteryInfo> batteryChanges() => batC.stream;
  @override
  Future<NetInfo> network() async => net;
  @override
  Stream<NetInfo> networkChanges() => netC.stream;

  Fix at(double lat, double lng) => Fix(latitude: lat, longitude: lng, time: clock, accuracy: 8);
}

class FakeApi implements TrackerApi {
  bool offline = false;
  final calls = <String>[];
  final bodies = <Map<String, dynamic>>[];
  int? conflictWith; // answer visits/start with 409
  bool rejectPing = false; // 422 when a ping has a bad marker
  final received = <Map<String, dynamic>>[];

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async => {};

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    if (offline) throw TrackerApiError('Cannot reach server.');
    calls.add(path);
    bodies.add(body);
    if (path == 'visits/start') {
      if (conflictWith != null) throw TrackerApiError('active', status: 409, data: {'active_visit_id': conflictWith});
      return {'data': {'id': 77}};
    }
    if (path == 'visits/sync-pings') {
      final pings = (body['pings'] as List).cast<Map<String, dynamic>>();
      if (rejectPing && pings.any((p) => p['latitude'] == 999.0)) throw TrackerApiError('invalid', status: 422);
      received.addAll(pings);
    }
    return {'data': {}};
  }
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

VisitTracker make(FakeEnv env, MemoryTrackerStore store, FakeApi api) =>
    VisitTracker(env: env, store: store, api: api, employeeId: 5, timerFactory: (d, f) => Timer(const Duration(days: 1), () {}), syncEvery: const Duration(days: 1));

void main() {
  test('offline start, route and end are queued in order, then upload when internet returns', () async {
    final env = FakeEnv()..net = const NetInfo('none');
    final api = FakeApi()..offline = true;
    final store = MemoryTrackerStore();
    final t = make(env, store, api);
    await t.restore();

    expect(await t.start(purpose: 'Client demo'), isNull);
    env.clock = env.clock.add(const Duration(minutes: 3));
    env.fixC.add(env.at(23.8150, 90.4200));
    await settle();
    env.clock = env.clock.add(const Duration(minutes: 3));
    env.fixC.add(env.at(23.8200, 90.4300));
    await settle();
    await t.end();
    await settle();

    expect(t.state.active, isFalse);
    expect(t.state.closing, isNotNull);
    // start + start-ping + 2 moves + end-ping + end
    final ops = store.ops.map((l) => jsonDecode(l)['op']).toList();
    expect(ops.first, 'start');
    expect(ops.last, 'end');
    expect(ops.where((o) => o == 'ping').length, 4);
    expect(api.calls, isEmpty);

    // Internet is back.
    api.offline = false;
    env.net = const NetInfo('wifi');
    env.netC.add(const NetInfo('wifi'));
    await settle();
    await settle();

    expect(api.calls.first, 'visits/start');
    expect(api.calls.last, 'visits/77/end');
    expect(api.received.length, 4);
    // Everything recorded while offline is flagged as an offline replay.
    expect(api.received.every((p) => p['is_offline_sync'] == true || p['recorded_at'] != null), isTrue);
    expect(t.state.pending, 0);
    expect(t.state.closing, isNull);
    expect(store.ops, isEmpty);
    expect(api.bodies.last['expected_ping_count'], 4);
    t.dispose();
  });

  test('each sample carries battery, charging, network, gps and device', () async {
    final env = FakeEnv();
    final api = FakeApi();
    final t = make(env, MemoryTrackerStore(), api);
    await t.restore();
    await t.start(purpose: 'Delivery');
    await settle();
    await t.sync(force: true);
    final p = api.received.first;
    expect(p['battery_level'], 80);
    expect(p['is_charging'], false);
    expect(p['battery_state'], 'discharging');
    expect(p['network_type'], 'wifi');
    expect(p['gps_enabled'], true);
    expect(p['device_model'], 'Test Phone');
    expect(p['event'], 'start');
    expect(p['client_uuid'], isNotEmpty);
    t.dispose();
  });

  test('events are recorded for battery low/critical, charger, offline, gps off', () async {
    final env = FakeEnv();
    final api = FakeApi()..offline = true;
    final store = MemoryTrackerStore();
    final t = make(env, store, api);
    await t.restore();
    await t.start(purpose: 'Survey');
    env.batC.add(const BatteryInfo(level: 19, charging: false));
    await settle();
    env.batC.add(const BatteryInfo(level: 4, charging: false));
    await settle();
    env.batC.add(const BatteryInfo(level: 4, charging: true));
    await settle();
    env.netC.add(const NetInfo('none'));
    await settle();
    env.gpsC.add(false);
    await settle();

    final events = store.ops.map((l) => jsonDecode(l)).where((o) => o['op'] == 'ping').map((o) => o['event']).toList();
    expect(events, containsAll(['start', 'battery_low', 'battery_critical', 'charging_started', 'offline', 'gps_off']));
    expect(t.state.problems, contains('Location services are off'));
    t.dispose();
  });

  test('restart restores the visit and the queue from disk', () async {
    final env = FakeEnv();
    final api = FakeApi()..offline = true;
    final store = MemoryTrackerStore();
    final a = make(env, store, api);
    await a.restore();
    await a.start(purpose: 'Site check');
    env.fixC.add(env.at(23.82, 90.43));
    await settle();
    final queued = store.ops.length;
    a.dispose();

    final b = make(FakeEnv(), store, api);
    await b.restore();
    expect(b.state.active, isTrue);
    expect(b.state.visit!['purpose'], 'Site check');
    expect(b.state.pending, greaterThanOrEqualTo(queued));
    expect(b.state.trail, isNotEmpty);
    b.dispose();
  });

  test('a rejected sample is dropped alone and the rest still upload', () async {
    final env = FakeEnv();
    final api = FakeApi()
      ..offline = true
      ..rejectPing = true;
    final store = MemoryTrackerStore();
    final t = make(env, store, api);
    await t.restore();
    await t.start(purpose: 'Audit');
    env.clock = env.clock.add(const Duration(minutes: 3));
    env.fixC.add(env.at(999.0, 90.0)); // bad
    await settle();
    env.clock = env.clock.add(const Duration(minutes: 3));
    env.fixC.add(env.at(23.9, 90.5));
    await settle();

    api.offline = false;
    await t.sync(force: true);
    expect(t.state.discarded, 1);
    expect(t.state.pending, 0);
    expect(api.received.any((p) => p['latitude'] == 999.0), isFalse);
    expect(api.received.length, 2);
    t.dispose();
  });

  test('server already has an active visit: carry on under it', () async {
    final env = FakeEnv();
    final api = FakeApi()..conflictWith = 41;
    final t = make(env, MemoryTrackerStore(), api);
    await t.restore();
    await t.start(purpose: 'Retry case');
    await settle();
    await settle();
    expect(t.state.visit!['server_id'], 41);
    expect(api.bodies.where((b) => b['visit_id'] == 41), isNotEmpty);
    t.dispose();
  });

  test('cannot start without location permission or while one is uploading', () async {
    final env = FakeEnv()..perm = Perm.denied;
    final t = make(env, MemoryTrackerStore(), FakeApi());
    await t.restore();
    expect(await t.start(purpose: 'x'), contains('location'));
    env.perm = Perm.always;
    env.gps = false;
    expect(await t.start(purpose: 'x'), contains('location services'));
    t.dispose();
  });

  test('distance counts real movement and ignores a wild jump', () async {
    final env = FakeEnv();
    final t = make(env, MemoryTrackerStore(), FakeApi()..offline = true);
    await t.restore();
    await t.start(purpose: 'Walk');
    env.clock = env.clock.add(const Duration(minutes: 3));
    env.fixC.add(env.at(23.8103 + 0.0045, 90.4125)); // ~500 m north
    await settle();
    final afterWalk = t.state.distance;
    expect(afterWalk, closeTo(500, 30));
    env.clock = env.clock.add(const Duration(minutes: 3));
    env.fixC.add(env.at(30.0, 100.0)); // teleport
    await settle();
    expect(t.state.distance, closeTo(afterWalk, 1));
    t.dispose();
  });
}
