import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/time/shift_rules.dart';
import 'package:nidustime_saas_app/core/time/tenant_time.dart';

Session _s({String tenant = 'Asia/Dhaka', String? emp}) => Session(
      baseUrl: 'x',
      tenant: 't',
      token: 'x',
      userName: 'n',
      permissions: const {},
      roles: const [],
      tenantTimezone: tenant,
      employeeTimezone: emp,
    );

void main() {
  group('attendance wall clock', () {
    test('tenantWall shows punches exactly as stored, whatever the employee timezone', () {
      expect(hm(tenantWall('2026-10-26 08:48:08')), '08:48');
      expect(hm(tenantWall('2026-10-26T08:48:08.000000Z')), '08:48'); // a trailing Z is not a shift
    });

    test('invalid input returns null', () {
      expect(tenantWall(null), isNull);
      expect(tenantWall('garbage'), isNull);
      expect(displayWall(null, _s()), isNull);
      expect(displayWall('garbage', _s()), isNull);
    });
  });

  group('timezones: tenant offset and employee IANA', () {
    test('tenant "+06:00" (how Business settings stores it) is understood, not treated as UTC', () {
      final s = _s(tenant: '+06:00');
      final now = tenantNow(s);
      final utc = DateTime.now().toUtc();
      final diff = DateTime(now.year, now.month, now.day, now.hour, now.minute).difference(DateTime(utc.year, utc.month, utc.day, utc.hour, utc.minute));
      expect(diff.inMinutes, closeTo(360, 1));
    });

    test('offset spellings', () {
      for (final z in ['+06:00', '+0600', '+6', 'UTC+06:00', 'GMT+6']) {
        final d = instantInZone(DateTime.utc(2026, 3, 10, 3, 30), z);
        expect(hm(d), '09:30', reason: z);
      }
      expect(hm(instantInZone(DateTime.utc(2026, 3, 10, 3, 30), '-05:30')), '22:00');
    });

    test('meeting time: no override shows tenant wall clock', () {
      expect(hm(displayWall('2026-03-10 09:30:00', _s(tenant: '+06:00'))), '09:30');
    });

    test('meeting time: tenant offset to employee IANA override', () {
      // 09:30 at +06:00 is 03:30 UTC. Kolkata is UTC+5:30 -> 09:00.
      expect(hm(displayWall('2026-03-10 09:30:00', _s(tenant: '+06:00', emp: 'Asia/Kolkata'))), '09:00');
      // Bishkek is UTC+6, the same as the tenant: unchanged.
      expect(hm(displayWall('2026-10-26 08:48:08', _s(tenant: '+06:00', emp: 'Asia/Bishkek'))), '08:48');
      // New York in March (EDT, UTC-4): 03:30 UTC -> 23:30 the evening before.
      final d = displayWall('2026-03-10 09:30:00', _s(tenant: '+06:00', emp: 'America/New_York'))!;
      expect(hm(d), '23:30');
      expect(d.day, 9);
    });

    test('IANA tenant zones still work', () {
      expect(hm(displayWall('2026-03-10 09:30:00', _s(emp: 'Asia/Kolkata'))), '09:00');
    });

    test('zone label', () {
      expect(zoneLabel('+06:00'), 'UTC+06:00');
      expect(zoneLabel('Asia/Dhaka'), 'Asia/Dhaka');
    });
  });

  group('flexible shift time (tenant settings)', () {
    final start = DateTime(2026, 10, 26, 8, 30);
    DateTime at(int h, int m, [int s = 0]) => DateTime(2026, 10, 26, h, m, s);

    test('fixed schedule: late after start + shift buffer only', () {
      final r = ShiftRules.fromSettings({'shift_time_basis': 'schedule', 'flex_time_minutes': 30});
      expect(r.lateMinutes(schedStart: start, clockIn: at(8, 48, 8), buffer: 0), 18);
      expect(r.lateMinutes(schedStart: start, clockIn: at(8, 48, 8), buffer: 20), 0);
      expect(r.extension(schedStart: start, clockIn: at(8, 48, 8)), 0); // flex ignored entirely
    });

    test('schedule_with_flex + late threshold on flex: inside the window is on time and the day ends later', () {
      final r = ShiftRules.fromSettings({'shift_time_basis': 'schedule_with_flex', 'late_threshold_basis': 'flex', 'flex_time_minutes': 30});
      expect(r.lateMinutes(schedStart: start, clockIn: at(8, 48, 8)), 0);
      expect(r.extension(schedStart: start, clockIn: at(8, 48, 8)), 18);
      // Arrive 09:05: 35 min after start, 5 past the 30 min window.
      expect(r.lateMinutes(schedStart: start, clockIn: at(9, 5)), 5);
      expect(r.extension(schedStart: start, clockIn: at(9, 5)), 30); // capped at the window
    });

    test('flex window but late still judged on the shift buffer', () {
      final r = ShiftRules.fromSettings({'shift_time_basis': 'schedule_with_flex', 'late_threshold_basis': 'buffer', 'flex_time_minutes': 30});
      expect(r.lateMinutes(schedStart: start, clockIn: at(8, 48, 8), buffer: 5), 13);
      expect(r.extension(schedStart: start, clockIn: at(8, 48, 8)), 18);
    });

    test('display late counts from shift start, flagged only past the flex window', () {
      final r = ShiftRules.fromSettings({'shift_time_basis': 'schedule_with_flex', 'late_threshold_basis': 'flex', 'flex_time_minutes': 30});
      expect(r.lateMinutesFromStart(schedStart: start, clockIn: at(8, 50)), 0); // inside flex: on time
      expect(r.lateMinutesFromStart(schedStart: start, clockIn: at(9, 15)), 45); // 8:30 start, not 15 from 9:00
    });

    test('a shift can override the tenant flex window', () {
      final r = ShiftRules.fromSettings({'shift_time_basis': 'schedule_with_flex', 'late_threshold_basis': 'flex', 'flex_time_minutes': 30});
      expect(r.lateMinutes(schedStart: start, clockIn: at(8, 48), shiftFlex: 10), 8);
      expect(r.flexWindow(null), 30);
      expect(r.flexWindow(10), 10);
    });

    test('make-up covers the whole delay up to its cap', () {
      final r = ShiftRules.fromSettings({'shift_time_basis': 'schedule', 'late_makeup_enabled': 1, 'late_makeup_cap_minutes': 45});
      expect(r.extension(schedStart: start, clockIn: at(9, 30)), 45);
      expect(r.extension(schedStart: start, clockIn: at(8, 50)), 20);
    });

    test('older flex_time_enabled switch counts only while basis was never set', () {
      expect(ShiftRules.fromSettings({'flex_time_enabled': true, 'flex_time_minutes': 20}).flexEnabled, isTrue);
      expect(ShiftRules.fromSettings({'shift_time_basis': 'schedule', 'flex_time_enabled': true}).flexEnabled, isFalse);
    });
  });
}
