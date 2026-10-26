import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../auth/auth_state.dart';

bool _ready = false;
void _ensure() {
  if (_ready) return;
  tzdata.initializeTimeZones();
  _ready = true;
}

tz.Location _loc(String name) {
  _ensure();
  try {
    return tz.getLocation(name);
  } catch (_) {
    return tz.UTC;
  }
}

String two(int n) => n.toString().padLeft(2, '0');
String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// "Now" as a wall clock in the tenant timezone. Never use device-local time
/// for attendance dates: the tenant timezone is authoritative.
DateTime tenantNow(Session s) {
  final n = tz.TZDateTime.now(_loc(s.tenantTimezone));
  return DateTime(n.year, n.month, n.day, n.hour, n.minute, n.second);
}

String tenantToday(Session s) => ymd(tenantNow(s));

/// Attendance stores tenant-local wall clock. Re-parse it in the tenant zone
/// (never `toLocal`), then convert to the employee's override zone for display.
DateTime? displayWall(String? wall, Session s) {
  if (wall == null || wall.length < 16) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})(?::(\d{2}))?').firstMatch(wall);
  if (m == null) return null;
  final src = tz.TZDateTime(_loc(s.tenantTimezone), int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!),
      int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6] ?? '0'));
  final dst = s.employeeTimezone == null ? src : tz.TZDateTime.from(src, _loc(s.employeeTimezone!));
  return DateTime(dst.year, dst.month, dst.day, dst.hour, dst.minute, dst.second);
}

String hm(DateTime? d) => d == null ? '--:--' : '${two(d.hour)}:${two(d.minute)}';

/// 12-hour clock text, e.g. `03:16 PM` (or `03:16:35 PM` with seconds).
String hm12(DateTime d, {bool seconds = false}) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${two(h)}:${two(d.minute)}${seconds ? ':${two(d.second)}' : ''} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// A real instant (UTC) shown as wall clock in [zone]; falls back to UTC for unknown zones.
DateTime instantInZone(DateTime utc, String zone) {
  final d = tz.TZDateTime.from(utc.toUtc(), zone.isEmpty ? tz.UTC : _loc(zone));
  return DateTime(d.year, d.month, d.day, d.hour, d.minute, d.second);
}
