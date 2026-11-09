import '../api/json.dart';

/// Port of the backend's ShiftTimeRules / DepartureCalculator so the app judges
/// "late" and "when does my day end" exactly as the tenant configured it
/// (Settings > Employee Management > Early Leave & Flexible Time):
///
///  * `shift_time_basis`   schedule | schedule_with_flex
///  * `late_threshold_basis` buffer | flex
///  * `flex_time_minutes`  tenant flex window (a shift's own `flex_minutes` overrides it)
///  * `late_makeup_enabled` / `late_makeup_cap_minutes`
///
/// All times are tenant wall clocks; nothing here touches a timezone.
class ShiftRules {
  const ShiftRules({required this.flexEnabled, required this.lateOnFlex, required this.flexMinutes, required this.makeupEnabled, this.makeupCap});

  final bool flexEnabled;
  final bool lateOnFlex;
  final int flexMinutes;
  final bool makeupEnabled;
  final int? makeupCap;

  static bool _truthy(dynamic v) => v == true || v == 1 || '$v' == '1' || '$v'.toLowerCase() == 'true';

  /// From the `tenantSettings` object the API returns with the profile.
  factory ShiftRules.fromSettings(Map<String, dynamic> s) {
    final basisRaw = asStr(s['shift_time_basis']);
    // The older flex_time_enabled switch only counts while the basis was never set.
    final basis = basisRaw.isNotEmpty ? basisRaw : (_truthy(s['flex_time_enabled']) ? 'schedule_with_flex' : 'schedule');
    final cap = s['late_makeup_cap_minutes'];
    return ShiftRules(
      flexEnabled: basis == 'schedule_with_flex',
      lateOnFlex: asStr(s['late_threshold_basis']) == 'flex',
      flexMinutes: asInt(s['flex_time_minutes']).clamp(0, 100000),
      makeupEnabled: _truthy(s['late_makeup_enabled']),
      makeupCap: cap == null || '$cap'.isEmpty ? null : asInt(cap),
    );
  }

  /// Flex window for a shift: 0 unless the tenant basis is schedule_with_flex.
  int flexWindow(int? shiftFlex) => flexEnabled ? (shiftFlex ?? flexMinutes).clamp(0, 100000) : 0;

  /// Minutes after the scheduled start that still count as on time.
  int lateAllowance(int buffer, int? shiftFlex) => flexEnabled && lateOnFlex ? flexWindow(shiftFlex) : buffer.clamp(0, 100000);

  /// Whole minutes past the allowance (0 when on time).
  int lateMinutes({required DateTime schedStart, required DateTime clockIn, int buffer = 0, int? shiftFlex}) {
    final allowed = schedStart.add(Duration(minutes: lateAllowance(buffer, shiftFlex)));
    return clockIn.isAfter(allowed) ? clockIn.difference(allowed).inMinutes : 0;
  }

  /// Late display: still flagged late only past the allowance (so flex is
  /// respected), but the amount counts from the shift's scheduled start, e.g.
  /// start 09:00, flex 30, in at 09:45 -> 45 min (not 15). 0 when on time.
  int lateMinutesFromStart({required DateTime schedStart, required DateTime clockIn, int buffer = 0, int? shiftFlex}) {
    if (lateMinutes(schedStart: schedStart, clockIn: clockIn, buffer: buffer, shiftFlex: shiftFlex) <= 0) return 0;
    return clockIn.difference(schedStart).inMinutes;
  }

  /// Minutes the expected end moves later because of a late arrival: flex covers
  /// min(delay, window); make-up (when enabled) can cover the whole delay up to its cap.
  int extension({required DateTime schedStart, required DateTime clockIn, int? shiftFlex}) {
    final delay = clockIn.isAfter(schedStart) ? clockIn.difference(schedStart).inMinutes : 0;
    var ext = flexEnabled ? (delay < flexWindow(shiftFlex) ? delay : flexWindow(shiftFlex)) : 0;
    if (makeupEnabled) {
      final m = makeupCap == null ? delay : (delay < makeupCap!.clamp(0, 100000) ? delay : makeupCap!.clamp(0, 100000));
      if (m > ext) ext = m;
    }
    return ext;
  }
}

/// Today's `HH:mm[:ss]` shift time on [date] (tenant wall), rolled to the next
/// day for an overnight end.
DateTime? shiftAt(DateTime date, String hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hhmm);
  if (m == null) return null;
  return DateTime(date.year, date.month, date.day, int.parse(m[1]!), int.parse(m[2]!));
}
