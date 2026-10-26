import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api/api_client.dart';
import 'tracking_models.dart';

/// [TrackerEnv] on the real device sensors.
class PlatformTrackerEnv implements TrackerEnv {
  PlatformTrackerEnv() {
    _loadModel();
  }

  @override
  String deviceModel = 'unknown';

  Future<void> _loadModel() async {
    var model = 'unknown';
    try {
      final info = DeviceInfoPlugin();
      if (kIsWeb) {
        model = 'web';
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        final a = await info.androidInfo;
        model = '${a.manufacturer} ${a.model}';
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        final i = await info.iosInfo;
        model = i.utsname.machine;
      }
    } catch (_) {}
    deviceModel = model.length > 80 ? model.substring(0, 80) : model;
  }

  final _battery = Battery();

  @override
  DateTime now() => DateTime.now();

  Perm _perm(LocationPermission p) => switch (p) {
        LocationPermission.always => Perm.always,
        LocationPermission.whileInUse => Perm.whileInUse,
        LocationPermission.deniedForever => Perm.deniedForever,
        _ => Perm.denied,
      };

  @override
  Future<Perm> permission() async {
    try {
      return _perm(await Geolocator.checkPermission());
    } catch (_) {
      return Perm.denied;
    }
  }

  @override
  Future<Perm> requestPermission() async {
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      // Android only shows the "all the time" choice after while-in-use was granted.
      if (p == LocationPermission.whileInUse && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final upgraded = await Geolocator.requestPermission();
        if (upgraded == LocationPermission.always) p = upgraded;
      }
      return _perm(p);
    } catch (_) {
      return Perm.denied;
    }
  }

  @override
  Future<bool> gpsEnabled() async {
    try {
      return await Geolocator.isLocationServiceEnabled();
    } catch (_) {
      return true;
    }
  }

  @override
  Stream<bool> gpsChanges() {
    if (kIsWeb) return const Stream.empty();
    return Geolocator.getServiceStatusStream().map((s) => s == ServiceStatus.enabled);
  }

  Fix _fix(Position p) => Fix(
        latitude: p.latitude,
        longitude: p.longitude,
        time: p.timestamp.toUtc(),
        accuracy: p.accuracy,
        altitude: p.altitude,
        speed: p.speed,
        heading: p.heading,
        isMock: p.isMocked,
      );

  @override
  Future<Fix?> currentFix() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return _fix(p);
    } catch (_) {
      try {
        final p = await Geolocator.getLastKnownPosition();
        return p == null ? null : _fix(p);
      } catch (_) {
        return null; // unsupported on web
      }
    }
  }

  @override
  Stream<Fix> fixes(Duration interval) {
    final LocationSettings settings;
    if (kIsWeb) {
      settings = const LocationSettings(accuracy: LocationAccuracy.high);
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
        intervalDuration: const Duration(seconds: 15),
        // The ongoing notification is what lets Android keep sampling with the app closed.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'NidusTime visit in progress',
          notificationText: 'Your route is being recorded for this visit.',
          notificationChannelName: 'Visit tracking',
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      settings = AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.otherNavigation,
        distanceFilter: 10,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    } else {
      settings = const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10);
    }
    return Geolocator.getPositionStream(locationSettings: settings).map(_fix);
  }

  @override
  Future<BatteryInfo> battery() async {
    try {
      final level = await _battery.batteryLevel;
      final st = await _battery.batteryState;
      return BatteryInfo(level: level, charging: _charging(st));
    } catch (_) {
      return const BatteryInfo(); // browsers and some emulators have no battery
    }
  }

  bool? _charging(BatteryState s) => switch (s) {
        BatteryState.charging || BatteryState.full || BatteryState.connectedNotCharging => true,
        BatteryState.discharging => false,
        _ => null,
      };

  /// The plugin pushes charger changes but not the percentage, so also check once a minute.
  @override
  Stream<BatteryInfo> batteryChanges() {
    final c = StreamController<BatteryInfo>();
    StreamSubscription<BatteryState>? sub;
    Timer? poll;
    c.onListen = () {
      try {
        sub = _battery.onBatteryStateChanged.listen((_) async => c.add(await battery()), onError: (_) {});
      } catch (_) {}
      poll = Timer.periodic(const Duration(seconds: 60), (_) async => c.add(await battery()));
    };
    c.onCancel = () async {
      poll?.cancel();
      await sub?.cancel();
    };
    return c.stream;
  }

  NetInfo _net(List<ConnectivityResult> r) {
    if (r.isEmpty || r.every((e) => e == ConnectivityResult.none)) return const NetInfo('none');
    if (r.contains(ConnectivityResult.wifi)) return const NetInfo('wifi');
    if (r.contains(ConnectivityResult.mobile)) return const NetInfo('mobile');
    if (r.contains(ConnectivityResult.ethernet)) return const NetInfo('ethernet');
    return const NetInfo('other');
  }

  @override
  Future<NetInfo> network() async {
    try {
      return _net(await Connectivity().checkConnectivity());
    } catch (_) {
      return const NetInfo('other');
    }
  }

  @override
  Stream<NetInfo> networkChanges() => Connectivity().onConnectivityChanged.map(_net);
}

/// [TrackerApi] over the app's signed-in client. Maps failures to what the tracker
/// needs to decide between "try later" and "drop it".
class ClientTrackerApi implements TrackerApi {
  ClientTrackerApi(this._client);
  final ApiClient Function() _client;

  Never _rethrow(ApiException e) => throw TrackerApiError(
        e.message,
        // "Cannot reach server" is thrown without a status: that is the offline case.
        status: e.statusCode,
        data: e.errors,
      );

  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    try {
      return await _client().post(path, body: body);
    } on ApiException catch (e) {
      _rethrow(e);
    }
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    try {
      return await _client().get(path, query: query);
    } on ApiException catch (e) {
      _rethrow(e);
    }
  }
}
