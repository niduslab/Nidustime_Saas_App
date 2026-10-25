import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/features/notifications/notifications.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/attendance/attendance_screen.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://x', tenant: 't');

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    if (path == 'employee/get-attendance') {
      return {
        'data': {
          'attendance': {
            'clock_in': '2026-10-24 08:59:59',
            'clock_out': null,
            'status': 'late',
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
    if (path.contains('work-arrangement')) return {'data': {'work_mode': 'office'}};
    if (path == 'employee/get-attendance-list') return {'data': {'data': [], 'pagination': {'last_page': 1}}};
    if (path == 'early-leave/mine') return {'data': []};
    return {'data': {}};
  }
}

class _FakeAuth extends AuthNotifier {
  final _api = _FakeApi();
  @override
  ApiClient get client => _api;
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'baseUrl': 'http://x',
      'tenant': 't',
      'token': 'tok',
      'userName': 'Tester',
      'permissions': '',
      'roles': '',
      'employeeId': '5',
      'shiftId': '1',
      'tenantTz': 'Asia/Dhaka',
      'employeeTz': '',
    });
  });

  for (final size in const [Size(400, 800), Size(1000, 700)]) {
    testWidgets('attendance screen renders without exceptions at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final container = ProviderContainer(overrides: [
      authProvider.overrideWith((ref) => _FakeAuth()),
      notificationsProvider.overrideWith((ref) => NotificationsController(null, null)),
    ]);
      addTearDown(container.dispose);
      container.read(authProvider); // start restoring the stored session
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      expect(container.read(authProvider).session, isNotNull);
      await t.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: AttendanceScreen())),
      ));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Time In'), findsOneWidget);
      expect(find.text('Meal Start'), findsOneWidget);
      expect(find.text('Tap to clock out'), findsOneWidget);
      expect(find.textContaining('Late'), findsWidgets);
      expect(t.takeException(), isNull);
      // History and early-leave tabs must open too.
      await t.tap(find.text('History'));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
      await t.tap(find.text('Early leave'));
      await t.pump(const Duration(milliseconds: 500));
      expect(t.takeException(), isNull);
    });
  }
}
