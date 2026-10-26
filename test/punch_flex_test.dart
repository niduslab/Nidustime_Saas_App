import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/attendance/punch_card.dart';

class _FakeApi extends ApiClient {
  _FakeApi(this.settings) : super(baseUrl: 'http://x', tenant: 't');
  final Map<String, dynamic> settings;

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    if (path == 'employee/get-attendance') {
      return {
        'data': {
          'attendance': {
            'clock_in': '2026-10-26 08:48:08', // 18 min after the 08:30 start
            'clock_out': null,
            'status': 'late', // what was stamped at punch time
            'scheduled_clock_in': '2026-10-26 08:30:00',
            'shift': {'name': 'Day Shift', 'start_time': '08:30:00', 'end_time': '17:30:00', 'buffer_time': 0, 'flex_minutes': null},
          }
        }
      };
    }
    return {'data': {}};
  }

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == 'attendances/break-status') return {'data': {'on_break': false, 'break_minutes_today': 0}};
    if (path.startsWith('employee/profile/')) {
      return {
        'data': {
          'user': {'id': 7, 'name': 'Kazi', 'tenantSettings': settings}
        }
      };
    }
    return {'data': {}};
  }
}

class _FakeAuth extends AuthNotifier {
  _FakeAuth(this.settings);
  final Map<String, dynamic> settings;
  late final _api = _FakeApi(settings);
  @override
  ApiClient get client => _api;
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Outfit')..addFont(rootBundle.load('assets/fonts/Outfit.ttf'));
    await loader.load();
  });

  Future<void> pumpCard(WidgetTester t, Map<String, dynamic> settings) async {
    FlutterSecureStorage.setMockInitialValues({
      'baseUrl': 'http://x', 'tenant': 't', 'token': 'tok', 'userName': 'K', 'permissions': '', 'roles': '',
      'employeeId': '5', 'userId': '7', 'tenantTz': '+06:00', 'employeeTz': 'Asia/Bishkek',
    });
    t.view.physicalSize = const Size(400, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ProviderContainer(overrides: [authProvider.overrideWith((ref) => _FakeAuth(settings))]);
    addTearDown(c.dispose);
    c.read(authProvider);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: SingleChildScrollView(padding: EdgeInsets.all(16), child: PunchClockCard()))),
    ));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('flexible time: 18 min after start is on time, and the day ends 18 min later (05:48 PM)', (t) async {
    await pumpCard(t, {'shift_time_basis': 'schedule_with_flex', 'late_threshold_basis': 'flex', 'flex_time_minutes': 30});
    expect(find.text('08:48:08 AM'), findsOneWidget); // the stored punch, not shifted
    expect(find.text('On Time'), findsOneWidget);
    expect(find.text('Late Arrival'), findsNothing);
    expect(find.text('Day ends 05:48 PM · flex +18m'), findsOneWidget);
    expect(find.text('08:30 AM – 05:30 PM'), findsNothing); // pill sits inside the date line
    expect(find.textContaining('08:30 AM – 05:30 PM'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('fixed schedule: same punch is late', (t) async {
    await pumpCard(t, {'shift_time_basis': 'schedule', 'flex_time_minutes': 30});
    expect(find.text('08:48:08 AM'), findsOneWidget);
    expect(find.text('Late Arrival'), findsOneWidget);
    expect(find.textContaining('18m after your allowed start time'), findsOneWidget);
    expect(find.text('Late · 18 min'), findsOneWidget);
    expect(find.textContaining('Day ends 05:30 PM'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
