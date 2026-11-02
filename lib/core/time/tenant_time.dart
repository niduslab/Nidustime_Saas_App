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

/// The tenant timezone is usually saved as a fixed offset (`+06:00`, set in
/// Business settings), while an employee override is an IANA name
/// (`Asia/Bishkek`). Both must work, so offsets are recognised here instead of
/// being sent to the IANA database (which would silently fall back to UTC).
Duration? _fixedOffset(String name) {
  final m = RegExp(r'^(?:UTC|GMT)?\s*([+-])(\d{1,2})(?::?(\d{2}))?$', caseSensitive: false).firstMatch(name.trim());
  if (m == null) return null;
  final mins = int.parse(m[2]!) * 60 + int.parse(m[3] ?? '0');
  return Duration(minutes: m[1] == '-' ? -mins : mins);
}

DateTime _fields(DateTime d) => DateTime(d.year, d.month, d.day, d.hour, d.minute, d.second);

/// A wall clock (fields only, no zone) as read in [zone] -> the real UTC instant.
DateTime _wallToUtc(DateTime wall, String zone) {
  final off = _fixedOffset(zone);
  if (off != null) return DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute, wall.second).subtract(off);
  return tz.TZDateTime(_loc(zone), wall.year, wall.month, wall.day, wall.hour, wall.minute, wall.second).toUtc();
}

/// A real instant as the wall clock in [zone].
DateTime _utcToWall(DateTime utc, String zone) {
  final off = _fixedOffset(zone);
  if (off != null) return _fields(utc.toUtc().add(off));
  return _fields(tz.TZDateTime.from(utc.toUtc(), _loc(zone)));
}

String two(int n) => n.toString().padLeft(2, '0');
String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// "Now" as a wall clock in the tenant timezone. Never use device-local time
/// for attendance dates: the tenant timezone is authoritative.
DateTime tenantNow(Session s) => _utcToWall(DateTime.now().toUtc(), s.tenantTimezone);

String tenantToday(Session s) => ymd(tenantNow(s));

DateTime? _parseWall(String? wall) {
  if (wall == null || wall.length < 16) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2})(?::(\d{2}))?').firstMatch(wall);
  if (m == null) return null;
  return DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6] ?? '0'));
}

/// Attendance (clock in/out, meal), scheduled times and shift times are stored as
/// the tenant's wall clock and shown exactly as stored, the same as the web
/// dashboard and reports. The employee's own timezone never shifts them: the
/// server stamps every punch in the tenant zone.
DateTime? tenantWall(String? wall) => _parseWall(wall);

/// Meeting start times are also tenant wall clock, but are re-expressed for the
/// viewer: the employee's timezone override when set, else the tenant's.
DateTime? displayWall(String? wall, Session s) {
  final w = _parseWall(wall);
  if (w == null) return null;
  final target = s.employeeTimezone;
  if (target == null || target.isEmpty || target == s.tenantTimezone) return w;
  return _utcToWall(_wallToUtc(w, s.tenantTimezone), target);
}

/// A wall clock in [from] re-expressed as the wall clock in [to] (both offset or IANA).
DateTime? convertWall(String? wall, String from, String to) {
  final w = _parseWall(wall);
  if (w == null) return null;
  if (to.isEmpty || from == to) return w;
  return _utcToWall(_wallToUtc(w, from), to);
}

/// A server wall-clock string stamped in [zone] -> the real UTC instant.
DateTime? wallToInstant(String? wall, String zone) {
  final w = _parseWall(wall);
  return w == null ? null : _wallToUtc(w, zone.isEmpty ? 'UTC' : zone);
}

/// "Now" as a wall clock in [zone].
DateTime nowInZone(String zone) => _utcToWall(DateTime.now().toUtc(), zone.isEmpty ? 'UTC' : zone);

/// Short label for the zone times are shown in.
String zoneLabel(String zone) => _fixedOffset(zone) != null && !RegExp(r'^(UTC|GMT)', caseSensitive: false).hasMatch(zone) ? 'UTC$zone' : zone;

String hm(DateTime? d) => d == null ? '--:--' : '${two(d.hour)}:${two(d.minute)}';

/// 12-hour clock text, e.g. `03:16 PM` (or `03:16:35 PM` with seconds).
String hm12(DateTime d, {bool seconds = false}) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${two(h)}:${two(d.minute)}${seconds ? ':${two(d.second)}' : ''} ${d.hour < 12 ? 'AM' : 'PM'}';
}

/// A real instant (UTC) shown as wall clock in [zone]; offsets and IANA names both work.
DateTime instantInZone(DateTime utc, String zone) => _utcToWall(utc, zone.isEmpty ? 'UTC' : zone);
