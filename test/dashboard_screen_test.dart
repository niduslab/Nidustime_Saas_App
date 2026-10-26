import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/dashboard/dashboard_screen.dart';
import 'package:nidustime_saas_app/features/notifications/notifications.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://x', tenant: 't');

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    if (path == 'employee/get-attendance') {
      return {
        'data': {
          'attendance': {
            'clock_in': '2026-10-24 08:03:41',
            'clock_out': null,
            'meal_start': '2026-10-24 12:00:10',
            'status': 'present',
            'scheduled_clock_in': '2026-10-24 08:30:00',
            'shift': {'name': 'Day Shift', 'start_time': '08:30:00', 'end_time': '17:30:00'},
          }
        }
      };
    }
    return {'data': {}};
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == 'attendances/break-status') return {'data': {'on_break': false, 'break_minutes_today': 0}};
    if (path == 'dashboard/employee-dashboard') {
      return {
        'data': {
          'request_summary': {
            'leave_requests': {'pending': 2},
            'punch_requests': {'pending': 0},
            'overtime_requests': {'pending': 1},
          },
          'work_hours_weekly': {
            'days': [
              for (final (i, l) in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].indexed)
                {'date': '2026-10-${19 + i}', 'label': l, 'regular_minutes': i < 5 ? 480 : 0, 'extra_minutes': 0}
            ],
          },
          'annual_leave_usage': {'leave_type': 'Annual Leave', 'entitlement_days': 20, 'used_days': 7.5},
          'wallets': [
            {'type': 'Overtime Wallet', 'balance': '12.5', 'currency_type': 'hours'},
            {'type': 'Comp-off', 'balance': '3', 'currency_type': 'days'},
          ],
          'recent_tasks': [
            {'title': 'Home Page Design Nidustime With A Very Long Title That Wraps', 'status': 'completed', 'due_date': '2026-10-25', 'project': {'name': 'Web'}},
            {'title': 'Inventory Audit Prep', 'status': 'todo', 'due_date': '2026-04-25', 'project': {'name': 'Ops'}},
          ],
          'meeting_schedules': [
            {'title': 'UI/UX Discussion with client', 'start_time': '2026-10-24 13:30:00', 'duration': 30, 'meeting_link': 'https://meet.example/x', 'attendee_count': 6},
          ],
          'notices': [
            {'title': 'Office closed Friday', 'type': 'notice', 'date': '2026-10-26'},
            {'title': 'Annual dinner', 'type': 'event', 'date': '2026-11-02'},
          ],
          'attendance_calendar': {
            for (var d = 1; d <= 25; d++) '2026-10-${d.toString().padLeft(2, '0')}': d % 7 == 0 ? 'absent' : (d % 5 == 0 ? 'late' : (d % 11 == 0 ? 'on_leave' : 'present')),
          },
          'computed_schedule_calendar': {
            '2026-10-26': {'day_status': 'holiday', 'source': 'holiday'},
          },
          'yearly_calendar': {
            'year': 2026,
            'weekly_off_days': ['Friday', 'Saturday'],
            'holidays_by_month': {
              'October': [
                {'date': '2026-10-26', 'name': 'Victory Day'}
              ],
            },
          },
          'recent_projects': [
            {'name': 'Mobile App', 'progress': 40}
          ],
          'recent_notes': [
            {'title': 'Standup notes', 'type': 'note'}
          ],
        }
      };
    }
    return {'data': {}};
  }
}

class _FakeAuth extends AuthNotifier {
  final _api = _FakeApi();
  @override
  ApiClient get client => _api;
}

void main() {
  setUpAll(() async {
    // Real font metrics: the default test font (Ahem) is far wider than Outfit and fakes overflows.
    final loader = FontLoader('Outfit')..addFont(rootBundle.load('assets/fonts/Outfit.ttf'));
    await loader.load();
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'baseUrl': 'http://x',
      'tenant': 't',
      'token': 'tok',
      'userName': 'Alex Carry',
      'permissions': '',
      'roles': '',
      'employeeId': '5',
      'shiftId': '1',
      'tenantTz': 'Asia/Dhaka',
      'employeeTz': '',
    });
  });

  for (final size in const [Size(360, 740), Size(430, 932)]) {
    testWidgets('dashboard renders every section without exceptions at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final container = ProviderContainer(overrides: [
        authProvider.overrideWith((ref) => _FakeAuth()),
        notificationsProvider.overrideWith((ref) => NotificationsController(null, null)),
      ]);
      addTearDown(container.dispose);
      container.read(authProvider);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: DashboardScreen())),
      ));
      await t.pump(const Duration(seconds: 2));
      expect(find.text('Hello Alex Carry'), findsOneWidget);
      for (final s in ['Time In', 'Time Out', 'Meal Start', 'Meal End']) {
        expect(find.text(s), findsOneWidget);
      }
      expect(find.text('Meal Start'), findsOneWidget);
      expect(find.text('Started'), findsOneWidget);
      expect(find.text('Tap to end'), findsOneWidget);
      // Scroll to the bottom so every lazily built section is laid out.
      await t.drag(find.byType(ListView).first, const Offset(0, -4000));
      await t.pump(const Duration(seconds: 1));
      for (final s in ['Quick Action', 'Attendance Calendar', 'Announcements', 'Recent Activities']) {
        expect(find.text(s), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });
  }
}
