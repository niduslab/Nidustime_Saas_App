import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/core/time/tenant_time.dart';
import 'package:nidustime_saas_app/features/dashboard/calendar_events.dart';
import 'package:nidustime_saas_app/features/notifications/notifications.dart';
import 'package:nidustime_saas_app/features/workspace/calendar_screen.dart';

late String _ym;

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://x', tenant: 't');

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == 'dashboard/employee-dashboard') {
      return {
        'data': {
          'attendance_calendar': {'$_ym-02': 'present', '$_ym-03': 'late'},
          'computed_schedule_calendar': <String, dynamic>{},
          'yearly_calendar': {
            'weekly_off_days': ['Friday', 'Saturday'],
            'holidays_by_month': {
              'January': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'February': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'March': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'April': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'May': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'June': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'July': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'August': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'September': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'October': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'November': [{'date': '$_ym-05', 'name': 'Founders Day'}],
              'December': [{'date': '$_ym-05', 'name': 'Founders Day'}],
            },
          },
          'meeting_schedules': [],
          'recent_tasks': [{'id': 1, 'title': 'Prepare report', 'due_date': '$_ym-15', 'project': {'name': 'Ops'}}],
          'recent_projects': [],
          'notices': [{'id': 9, 'title': 'Team Lunch', 'type': 'event', 'date': '$_ym-20'}],
        }
      };
    }
    if (path == 'meetings') {
      return {
        'data': {
          'data': [{'id': 3, 'title': 'Sprint Review', 'start_time': '$_ym-10 15:00:00', 'duration': 30}]
        }
      };
    }
    if (path.endsWith('/leave-requests')) {
      return {
        'data': {
          'data': [{'id': 1, 'status': 'approved', 'start_date': '$_ym-12', 'end_date': '$_ym-13', 'leave_type': {'name': 'Sick Leave'}}],
          'pagination': {'last_page': 1}
        }
      };
    }
    if (path == 'notes') {
      return {'data': {'data': <dynamic>[]}};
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

  test('buildCalendarEvents merges every source onto its day', () {
    final session = Session(baseUrl: 'x', tenant: 't', token: 'x', userName: 'n', permissions: const {}, roles: const [], tenantTimezone: '+06:00');
    final ev = buildCalendarEvents(
      dashboard: {
        'yearly_calendar': {'holidays_by_month': {'October': [{'date': '2026-10-21', 'name': 'Durga Puja'}]}},
        'recent_tasks': [{'title': 'Report', 'due_date': '2026-10-15'}],
        'notices': [{'title': 'Lunch', 'type': 'event', 'date': '2026-10-20'}, {'title': 'Memo', 'type': 'notice', 'date': '2026-10-20'}],
      },
      session: session,
      meetings: [{'id': 1, 'title': 'Review', 'start_time': '2026-10-10 15:00:00', 'duration': 30}],
      leaves: [{'status': 'approved', 'start_date': '2026-10-12', 'end_date': '2026-10-13'}, {'status': 'rejected', 'start_date': '2026-10-14', 'end_date': '2026-10-14'}],
      notes: [{'title': 'Idea', 'created_at': '2026-10-09T20:30:00.000000Z'}], // 02:30 next day at +06:00
    );
    expect(ev['2026-10-21']!.single.kind, 'holiday');
    expect(ev['2026-10-15']!.single.kind, 'deadline');
    expect(ev['2026-10-20']!.map((e) => e.kind), ['event']); // plain notices are not calendar events
    expect(ev['2026-10-10']!.map((e) => e.kind), containsAll(['meeting', 'note'])); // note lands on the tenant's day
    expect(ev['2026-10-10']!.firstWhere((e) => e.kind == 'meeting').sub, '03:00 PM - 03:30 PM');
    expect(ev['2026-10-12']!.single.kind, 'leave');
    expect(ev['2026-10-13']!.single.kind, 'leave');
    expect(ev.containsKey('2026-10-14'), isFalse); // rejected leave is not shown
  });

  for (final size in const [Size(360, 740), Size(430, 932)]) {
    testWidgets('my calendar: month grid, agenda, week view at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      FlutterSecureStorage.setMockInitialValues({
        'baseUrl': 'http://x', 'tenant': 't', 'token': 'tok', 'userName': 'K', 'permissions': '', 'roles': '',
        'employeeId': '5', 'tenantTz': 'Asia/Dhaka', 'employeeTz': '',
      });
      final c = ProviderContainer(overrides: [
        authProvider.overrideWith((ref) => _FakeAuth()),
        notificationsProvider.overrideWith((ref) => NotificationsController(null, null)),
      ]);
      addTearDown(c.dispose);
      c.read(authProvider);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      final now = tenantNow(c.read(authProvider).session!);
      _ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';

      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: CalendarScreen())),
      ));
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));

      // Month view: the dashboard-style calendar plus an agenda for the month.
      expect(find.text('Month'), findsOneWidget);
      expect(find.text('Week'), findsOneWidget);
      expect(find.text('Sun'), findsOneWidget);
      expect(find.textContaining('agenda'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Sprint Review'), 300, scrollable: find.byType(Scrollable).first);
      for (final txt in ['Founders Day', 'Sprint Review', 'Leave', 'Prepare report', 'Team Lunch']) {
        await t.scrollUntilVisible(find.text(txt).first, 300, scrollable: find.byType(Scrollable).first);
        expect(find.text(txt), findsWidgets, reason: txt);
      }
      expect(find.text('Leave'), findsWidgets);

      // Week view.
      await t.scrollUntilVisible(find.text('Week'), -600, scrollable: find.byType(Scrollable).first);
      await t.tap(find.text('Week'));
      await t.pumpAndSettle();
      expect(find.text('Today'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
