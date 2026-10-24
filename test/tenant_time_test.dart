import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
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
  test('wall clock shown as-is without employee override', () {
    final d = displayWall('2026-03-10 09:30:00', _s());
    expect(hm(d), '09:30');
  });

  test('wall clock converted tenant tz to employee override tz', () {
    // Dhaka UTC+6, Kolkata UTC+5:30 -> 09:30 becomes 09:00
    final d = displayWall('2026-03-10 09:30:00', _s(emp: 'Asia/Kolkata'));
    expect(hm(d), '09:00');
  });

  test('invalid input returns null', () {
    expect(displayWall(null, _s()), isNull);
    expect(displayWall('garbage', _s()), isNull);
  });
}
