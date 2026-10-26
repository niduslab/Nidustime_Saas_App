import 'dart:math';

/// RFC 4122 v4 id. Every recorded sample, and every visit, gets one so the server can
/// recognise a replay of something it already has.
String newUuid() {
  final r = Random.secure();
  String h(int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
  return '${h(8)}-${h(4)}-4${h(3)}-${'89ab'[r.nextInt(4)]}${h(3)}-${h(12)}';
}

enum Perm { denied, deniedForever, whileInUse, always }

extension PermX on Perm {
  bool get granted => this == Perm.whileInUse || this == Perm.always;
}

/// One GPS reading.
class Fix {
  const Fix({required this.latitude, required this.longitude, required this.time, this.accuracy, this.altitude, this.speed, this.heading, this.isMock = false});
  final double latitude, longitude;
  final DateTime time; // UTC
  final double? accuracy, altitude, speed, heading;
  final bool isMock;
}

/// One point of the route drawn on the map.
class TrailPoint {
  const TrailPoint(this.latitude, this.longitude, this.time, {this.event});
  final double latitude, longitude;
  final DateTime time; // UTC
  final String? event;
}

/// Battery state at a moment.
class BatteryInfo {
  const BatteryInfo({this.level, this.charging});
  final int? level; // 0..100
  final bool? charging;

  String get state => charging == null ? 'unknown' : (charging! ? ((level ?? 0) >= 100 ? 'full' : 'charging') : 'discharging');
}

/// Connectivity: `wifi`, `mobile`, `ethernet`, `other`, or `none`.
class NetInfo {
  const NetInfo(this.type);
  final String type;
  bool get online => type != 'none';
}

/// Everything the tracker needs from the device. The real implementation sits on
/// geolocator / battery_plus / connectivity_plus; tests supply a scripted one.
abstract class TrackerEnv {
  DateTime now();
  String get deviceModel;

  Future<Perm> permission();
  Future<Perm> requestPermission();
  Future<bool> gpsEnabled();
  Stream<bool> gpsChanges();

  /// One fresh reading, or null when none could be had in time.
  Future<Fix?> currentFix();

  /// Continuous readings; on Android this runs inside a foreground service so it keeps going with the app in the background.
  Stream<Fix> fixes(Duration interval);

  Future<BatteryInfo> battery();
  Stream<BatteryInfo> batteryChanges();

  Future<NetInfo> network();
  Stream<NetInfo> networkChanges();
}

/// The few server calls the tracker makes, so tests can stand in for the network.
abstract class TrackerApi {
  Future<dynamic> post(String path, Map<String, dynamic> body);
  Future<dynamic> get(String path, {Map<String, dynamic>? query});
}

/// Thrown by a [TrackerApi] for a non-success answer. [status] is null when the request never reached the server.
class TrackerApiError implements Exception {
  TrackerApiError(this.message, {this.status, this.data});
  final String message;
  final int? status;
  final Map<String, dynamic>? data;
  bool get offline => status == null;
  @override
  String toString() => message;
}

/// Mean-radius haversine, metres.
double distanceMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  double rad(double d) => d * pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final a = pow(sin(dLat / 2), 2) + cos(rad(lat1)) * cos(rad(lat2)) * pow(sin(dLon / 2), 2);
  return 2 * r * asin(min(1, sqrt(a)));
}
