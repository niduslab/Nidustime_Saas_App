import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/help/guide_screen.dart';
import 'package:nidustime_saas_app/features/help/incidents_screen.dart';
import 'package:nidustime_saas_app/features/help/support_screen.dart';
import 'package:nidustime_saas_app/features/notifications/notifications.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://x', tenant: 't');

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    switch (path) {
      case 'employee/incidents':
        return {
          'data': [
            {'id': 1, 'title': 'Unsafe wiring near the pantry that keeps sparking', 'status': 'under_review', 'severity': 'high', 'category': {'name': 'Safety'}, 'created_at': '2026-10-20T08:00:00.000000Z', 'resolution_notes': 'Electrician scheduled.'},
          ]
        };
      case 'my-support/tickets':
        return {
          'data': {
            'data': [
              {'id': 9, 'subject': 'Cannot see my payslip for September', 'ticket_number': 'TKT-0009', 'status': 'waiting_on_customer', 'priority': 'high', 'unread_for_reporter': 2, 'category': {'name': 'Payroll'}, 'created_at': '2026-10-20T08:00:00.000000Z'},
            ]
          }
        };
      case 'my-support/statistics':
        return {'data': {'total': 4, 'unresolved': 2, 'resolved': 2, 'unread': 1}};
      case 'my-support/tickets/9':
        return {
          'data': {
            'id': 9,
            'subject': 'Cannot see my payslip for September',
            'ticket_number': 'TKT-0009',
            'status': 'waiting_on_customer',
            'priority': 'high',
            'description': 'The September payslip is missing from my list.',
            'created_at': '2026-10-20T08:00:00.000000Z',
            'user': {'name': 'Kazi'},
            'replies': [
              {'id': 1, 'message': 'Looking into it.', 'author_type': 'staff', 'user': {'name': 'Support Agent'}, 'created_at': '2026-10-21T08:00:00.000000Z'},
              {'id': 2, 'message': 'Status changed', 'is_system': true, 'created_at': '2026-10-21T09:00:00.000000Z'},
            ],
            'attachments': [],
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

Future<void> _pump(WidgetTester t, Size size, Widget screen) async {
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
    child: MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: screen)),
  ));
  await t.pump(const Duration(seconds: 1));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Outfit')..addFont(rootBundle.load('assets/fonts/Outfit.ttf'));
    await loader.load();
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({
      'baseUrl': 'http://x',
      'tenant': 't',
      'token': 'tok',
      'userName': 'Kazi',
      'permissions': '',
      'roles': '',
      'employeeId': '5',
      'userId': '7',
      'tenantTz': 'Asia/Dhaka',
      'employeeTz': '',
    });
  });

  for (final size in const [Size(360, 740), Size(430, 932)]) {
    testWidgets('incident reports list renders at $size', (t) async {
      await _pump(t, size, const IncidentsScreen());
      expect(find.text('My Reports'), findsOneWidget);
      expect(find.textContaining('Unsafe wiring'), findsOneWidget);
      expect(find.text('Under Review'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('help & feedback list and ticket thread render at $size', (t) async {
      await _pump(t, size, const SupportScreen());
      expect(find.text('Help & Feedback'), findsOneWidget);
      expect(find.textContaining('Cannot see my payslip'), findsOneWidget);
      expect(find.text('2 new'), findsOneWidget);
      await t.tap(find.textContaining('Cannot see my payslip'));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Looking into it.'), findsOneWidget);
      expect(find.textContaining('Status changed'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('mobile guide renders, expands and filters at $size', (t) async {
      await _pump(t, size, const GuideScreen());
      expect(find.text('NidusTime Mobile Guide'), findsOneWidget);
      await t.tap(find.text('Punching in and out'));
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('Tap Time In when your day starts'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'payslip');
      await t.pump(const Duration(seconds: 1));
      expect(find.text('My Payroll'), findsOneWidget);
      expect(find.text('Getting started'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
