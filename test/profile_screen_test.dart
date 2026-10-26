import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/notifications/notifications.dart';
import 'package:nidustime_saas_app/features/profile/profile.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://x', tenant: 't');

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path.startsWith('employee/profile/')) {
      return {
        'data': {
          'user': {
            'id': 7,
            'name': 'Kazi Sajedul Islam With A Rather Long Display Name',
            'email': 'kazi@example.com',
            'tenant': {'id': 't', 'name': 'Nidus Test Company', 'domain': 'nidustest'},
            'roles': ['Employee', 'Team Lead'],
            'tenantSettings': {'timezone': 'Asia/Dhaka'},
            'employeeInfo': {
              'employee_code': 'EMP-0042',
              'status': 'active',
              'employment_type': 'full_time',
              'hire_date': '2024-02-10T00:00:00.000000Z',
              'contract_hours': '40.00',
              'timezone': 'Asia/Dhaka',
              'image_name': null,
              'department': {'name': 'Engineering', 'code': 'ENG'},
              'designation': {'title': 'Senior Software Engineer', 'grade': 'L4', 'responsibilities': 'Build and ship features.'},
              'current_shift': {'shift_type': 'fixed', 'start_time': '09:00:00', 'end_time': '18:00:00', 'office_hours': '9', 'meal_break_duration': 60, 'meal_start_time': '13:00:00', 'meal_end_time': '14:00:00'},
              'profile': {
                'personal_contact': '+8801700000000',
                'official_contact': '+8801800000000',
                'address': 'House 78/E Road 12, Banani, Dhaka-1213, Bangladesh',
                'date_of_birth': '1995-06-15T00:00:00.000000Z',
                'nid_ssn': '1234567890123',
                'emergency_contact_name': 'Rahim',
                'emergency_contact_relationship': 'brother',
                'emergency_contact_phone': '+8801900000000',
                'last_login': '2026-10-25T10:30:00.000000Z',
              },
            },
          },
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
    testWidgets('profile renders every section at $size', (t) async {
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
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: ProfileScreen())),
      ));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('EMP-0042'), findsOneWidget);
      await t.drag(find.byType(ListView).first, const Offset(0, -5000));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Roles'), findsOneWidget);
      expect(find.text('Team Lead'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
