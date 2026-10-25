import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/features/notifications/notifications.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/requests/leave_screen.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://x', tenant: 't');

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == 'leave-types') {
      return {
        'data': [
          {'id': 1, 'name': 'Annual Leave', 'types': 'annual_leave'},
          {'id': 2, 'name': 'Excused Leave', 'types': 'excused_leave', 'paid': true},
        ]
      };
    }
    if (path.startsWith('time-wallet-balances')) {
      return {
        'data': [
          {'id': 10, 'type': 'annual_leave', 'balance': 3918, 'currency_type': 'minute'},
          {'id': 11, 'type': 'sick_leave', 'balance': 768, 'currency_type': 'minute'},
        ]
      };
    }
    if (path.startsWith('employees/') && !path.contains('leave-requests')) {
      return {
        'data': {
          'employeeInfo': {
            'current_shift': {'start_time': '08:30:00', 'end_time': '17:30:00'}
          }
        }
      };
    }
    return {'data': {'data': [], 'pagination': {'last_page': 1}}};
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

  testWidgets('leave form: wallet auto-pick, paid leave hides wallet, web labels', (t) async {
    t.view.physicalSize = const Size(420, 1000);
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
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: LeaveScreen())),
    ));
    await t.pump(const Duration(milliseconds: 400));

    // Wallet chips on the list use hours, not raw minutes.
    expect(find.text('65.3h'), findsOneWidget);

    await t.tap(find.text('New'));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('New Leave Request'), findsOneWidget);
    expect(find.text('Select Wallet'), findsOneWidget);
    expect(find.text('Start Time (Optional)'), findsOneWidget);
    expect(find.textContaining('Shift hours: 8:30 AM'), findsOneWidget);

    // Annual leave: wallet section is titled for the type and the matching wallet is shown.
    await t.tap(find.text('Select Leave Type'));
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Annual Leave').last);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Choose Annual Leave Balance'), findsOneWidget);
    expect(find.text('Time-based'), findsWidgets);

    // Paid / excused leave: wallet section replaced by the paid-leave notice.
    await t.tap(find.text('Annual Leave').first);
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Excused Leave').last);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('This is a paid leave'), findsOneWidget);
    expect(find.text('Choose Annual Leave Balance'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
