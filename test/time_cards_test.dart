import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/api/json.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/dashboard/time_requests_card.dart';
import 'package:nidustime_saas_app/features/dashboard/work_hours_card.dart';

class _FakeAuth extends AuthNotifier {
  final _api = ApiClient(baseUrl: 'http://x', tenant: 't');
  @override
  ApiClient get client => _api;
}

Map<String, dynamic> _day(String date, String label, {int worked = 0, int required = 480, String? inAt, String? outAt, bool scheduled = true, bool holiday = false, int shortfall = 0, int ext = 0, String? endsAt}) => {
      'date': date, 'label': label,
      'worked_minutes': worked, 'required_minutes': required,
      'regular_minutes': worked < required ? worked : required, 'extra_minutes': worked > required ? worked - required : 0,
      'shortfall_minutes': outAt == null ? null : shortfall,
      'clock_in': inAt, 'clock_out': outAt, 'extension_minutes': ext, 'expected_end': endsAt,
      'is_scheduled': scheduled, 'is_holiday': holiday, 'holiday_name': holiday ? 'Victory Day' : null, 'on_leave': false,
    };

void main() {
  setUpAll(() async {
    final loader = FontLoader('Outfit')..addFont(rootBundle.load('assets/fonts/Outfit.ttf'));
    await loader.load();
  });

  test('fmtDuration renders minutes as hours', () {
    expect(fmtDuration(0), '0h');
    expect(fmtDuration(45), '45m');
    expect(fmtDuration(60), '1h');
    expect(fmtDuration(510), '8h 30m');
    expect(fmtDuration(5220), '87h');
    expect(fmtDuration(-135), '-2h 15m');
    expect(fmtDuration(59.6), '1h');
  });

  Future<void> pumpIn(WidgetTester t, Widget child, {String employeeTz = ''}) async {
    FlutterSecureStorage.setMockInitialValues({
      'baseUrl': 'http://x', 'tenant': 't', 'token': 'tok', 'userName': 'K', 'permissions': '', 'roles': '',
      'employeeId': '5', 'tenantTz': 'Asia/Dhaka', 'employeeTz': employeeTz,
    });
    t.view.physicalSize = const Size(390, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ProviderContainer(overrides: [authProvider.overrideWith((ref) => _FakeAuth())]);
    addTearDown(c.dispose);
    c.read(authProvider);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child))),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('time balance & requests: hours, total, and approved / pending / rejected', (t) async {
    await pumpIn(
      t,
      const TimeRequestsCard(data: {
        'wallets': [
          {'id': 1, 'type': 'annual_leave', 'balance': '5220.00', 'monthly_allocation': '120.00', 'currency_type': 'minute'},
          {'id': 2, 'type': 'sick_leave', 'balance': '-810.00', 'monthly_allocation': '0'},
          {'id': 3, 'type': 'comp_time', 'balance': '90.00'},
        ],
        'annual_leave_usage': {'leave_type': 'Annual Leave', 'entitlement_days': 20, 'used_days': 7.5},
        'request_summary': {
          'leave_requests': {'approved': 4, 'pending': 2, 'disapproved': 1},
          'punch_requests': {'approved': 9, 'pending': 0, 'disapproved': 3},
          'overtime_requests': {'approved': 1, 'pending': 5, 'disapproved': 0},
        },
      }),
    );
    expect(find.text('Time Balance & Requests'), findsOneWidget);
    expect(find.text('Total Balance'), findsOneWidget);
    expect(find.text('75h'), findsOneWidget); // 5220 - 810 + 90 = 4500 min
    expect(find.text('87h'), findsOneWidget);
    expect(find.text('-13h 30m'), findsOneWidget);
    expect(find.text('1h 30m'), findsOneWidget);
    expect(find.text('+2h / month'), findsOneWidget);
    expect(find.textContaining('pending'), findsNothing); // no more bare "pending" tiles
    for (final s in ['Leave Requests', 'Punch Requests', 'Overtime Requests']) {
      expect(find.text(s), findsOneWidget);
    }
    expect(find.text('Approved'), findsNWidgets(3));
    expect(find.text('Pending'), findsNWidgets(3));
    expect(find.text('Rejected'), findsNWidgets(3));
    expect(find.text('7.5 / 20 days'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('work hours: start/end, net hours vs shift requirement, flex, holiday', (t) async {
    await pumpIn(
      t,
      WorkHoursCard(week: {
        'week_start': '2026-10-19', 'week_end': '2026-10-25',
        'shift': {'start': '09:00', 'end': '18:00', 'latest_end': '18:30', 'flex_minutes': 30, 'basis': 'schedule_with_flex', 'required_minutes': 480, 'name': 'Day'},
        'totals': {'worked_minutes': 1010, 'required_minutes': 1920, 'difference_minutes': -910},
        'days': [
          _day('2026-10-19', 'Mon', worked: 530, inAt: '2026-10-19 09:12:05', outAt: '2026-10-19 18:03:10', ext: 12, endsAt: '2026-10-19 18:12:00'),
          _day('2026-10-20', 'Tue', worked: 465, inAt: '2026-10-20 09:00:00', outAt: '2026-10-20 17:20:00', shortfall: 15),
          _day('2026-10-21', 'Wed', holiday: true, scheduled: false),
          _day('2026-10-22', 'Thu', inAt: '2026-10-22 09:05:00'),
          _day('2026-10-23', 'Fri', scheduled: false),
          _day('2026-10-24', 'Sat'),
          _day('2026-10-25', 'Sun'),
        ],
      }),
    );
    expect(find.text('Work Hours'), findsOneWidget);
    expect(find.textContaining('Last week · 19 Oct – 25 Oct'), findsOneWidget);
    expect(find.text('09:00 AM – 06:00 PM'), findsOneWidget);
    expect(find.textContaining('required / day'), findsNothing); // the requirement is the shift window, not a bare 8h
    expect(find.text('Flex up to 30m'), findsOneWidget);
    expect(find.text('16h 50m'), findsOneWidget); // worked total
    expect(find.text('32h'), findsOneWidget); // required total
    expect(find.text('-15h 10m'), findsOneWidget);
    expect(find.text('09:12 AM – 06:03 PM'), findsOneWidget);
    expect(find.text('Ends 06:12 PM · incl. flex +12m'), findsOneWidget); // shift end + the flex taken
    expect(find.text('8h 50m'), findsOneWidget);
    expect(find.text('+50m'), findsOneWidget);
    expect(find.text('-15m'), findsOneWidget);
    expect(find.textContaining('Holiday · Victory Day'), findsOneWidget);
    expect(find.text('09:05 AM – no clock-out'), findsOneWidget);
    expect(find.text('Weekly off'), findsOneWidget);
    expect(find.textContaining('Clock-in to clock-out · times in Asia/Dhaka'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('punch and shift times stay on the tenant clock: an employee timezone override never shifts them', (t) async {
    await pumpIn(
      t,
      WorkHoursCard(week: {
        'week_start': '2026-10-19', 'week_end': '2026-10-25',
        'shift': {'start': '09:00', 'end': '18:00', 'latest_end': '18:00', 'flex_minutes': 0, 'basis': 'schedule', 'required_minutes': 480},
        'totals': {'worked_minutes': 530, 'required_minutes': 480},
        'days': [_day('2026-10-19', 'Mon', worked: 530, inAt: '2026-10-19 09:12:05', outAt: '2026-10-19 18:03:10')],
      }),
      employeeTz: 'Asia/Tokyo', // 3 hours ahead of the tenant's Asia/Dhaka
    );
    // The server stamps every punch in the tenant zone and the web shows them as stored.
    expect(find.text('09:00 AM – 06:00 PM'), findsOneWidget);
    expect(find.text('09:12 AM – 06:03 PM'), findsOneWidget);
    expect(find.textContaining('times in Asia/Dhaka'), findsOneWidget);
    expect(find.text('Fixed hours'), findsOneWidget);
  });
}
