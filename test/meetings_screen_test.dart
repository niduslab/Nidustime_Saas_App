import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/core/time/tenant_time.dart';
import 'package:nidustime_saas_app/features/notifications/notifications.dart';
import 'package:nidustime_saas_app/features/workspace/meetings_screen.dart';

String _wall(DateTime d) => '${ymd(d)} ${two(d.hour)}:${two(d.minute)}:00';

class _FakeApi extends ApiClient {
  _FakeApi(this.rows) : super(baseUrl: 'http://x', tenant: 't');
  final List<Map<String, dynamic>> rows;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == 'meetings') return {'data': {'data': rows}};
    return {'data': {}};
  }
}

class _FakeAuth extends AuthNotifier {
  _FakeAuth(List<Map<String, dynamic>> rows) : _api = _FakeApi(rows);
  final ApiClient _api;
  @override
  ApiClient get client => _api;
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Outfit')..addFont(rootBundle.load('assets/fonts/Outfit.ttf'));
    await loader.load();
  });

  Map<String, dynamic> mtg(int id, String title, DateTime start, {String? link, int attendees = 5}) => {
        'id': id,
        'title': title,
        'start_time': _wall(start),
        'duration': 30,
        'meeting_link': link,
        'tenant_timezone': '+06:00',
        'viewer_timezone': '+06:00',
        'creator': {'name': 'Boss Person'},
        'departments': id == 1 ? [{'id': 1, 'name': 'Engineering'}] : [],
        'attendees': [
          {'id': 5, 'user': {'name': 'Me Myself'}, 'profile': {'image_name': null}}, // the signed-in employee
          for (var i = 0; i < attendees; i++) {'id': 100 + i, 'user': {'name': 'Person ${i + 1}'}, 'profile': {'image_name': null}},
        ],
      };

  for (final size in const [Size(360, 740), Size(430, 932)]) {
    testWidgets('meetings: stats, tabs, join/offline, paging and details at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      FlutterSecureStorage.setMockInitialValues({
        'baseUrl': 'http://x', 'tenant': 't', 'token': 'tok', 'userName': 'K', 'permissions': '', 'roles': '',
        'employeeId': '5', 'tenantTz': '+06:00', 'employeeTz': '',
      });
      // Build the fixture around "now" in the tenant zone.
      final probe = ProviderContainer();
      probe.read(authProvider);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      final now = tenantNow(probe.read(authProvider).session!);
      probe.dispose();
      final rows = <Map<String, dynamic>>[
        mtg(1, 'Sprint Review', now.add(const Duration(days: 2, hours: 1)), link: 'https://meet.example/a'),
        mtg(2, 'Office Lunch', now.add(const Duration(days: 3)), attendees: 2), // no link: offline
        for (var i = 0; i < 11; i++) mtg(10 + i, 'Weekly Sync ${i + 1}', now.add(Duration(days: 5 + i)), link: 'https://meet.example/w$i'),
        mtg(40, 'Old Retro', now.subtract(const Duration(days: 4)), link: 'https://meet.example/old'),
      ];

      final c = ProviderContainer(overrides: [
        authProvider.overrideWith((ref) => _FakeAuth(rows)),
        notificationsProvider.overrideWith((ref) => NotificationsController(null, null)),
      ]);
      addTearDown(c.dispose);
      c.read(authProvider);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));

      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: MeetingsScreen())),
      ));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));

      // Stats and tabs: 13 upcoming, 1 past, 14 total.
      expect(find.text('Upcoming (13)'), findsOneWidget);
      expect(find.text('Past (1)'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);

      // First card: online meeting with a Join button and an "In 2 days" badge; the lunch is offline.
      expect(find.text('Sprint Review'), findsOneWidget);
      expect(find.text('Join Meet'), findsWidgets);
      expect(find.text('In 2 days'), findsOneWidget);
      expect(find.text('Office Lunch'), findsOneWidget);
      expect(find.text('offline'), findsOneWidget);
      expect(find.text('+2'), findsWidgets); // 5 others (me excluded), 3 faces shown

      // Ten per page: the 11th upcoming is on page 2.
      expect(find.text('Weekly Sync 8'), findsNothing);
      await t.scrollUntilVisible(find.text('2'), 400, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('2'));
      await t.pumpAndSettle();
      expect(find.text('Weekly Sync 9'), findsOneWidget);
      expect(find.text('Sprint Review'), findsNothing);

      // Past tab.
      await t.scrollUntilVisible(find.text('Past (1)'), -2000, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Past (1)'));
      await t.pumpAndSettle();
      expect(find.text('Old Retro'), findsOneWidget);
      expect(find.text('Ended'), findsOneWidget);
      expect(find.text('Join Meet'), findsNothing);

      // Details sheet.
      await t.tap(find.text('Old Retro'));
      await t.pumpAndSettle();
      expect(find.text('Organised by Boss Person'), findsOneWidget);
      expect(find.text('6 attendees'), findsOneWidget); // me + 5 others
      expect(t.takeException(), isNull);
    });
  }
}
