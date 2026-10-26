import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/core/time/tenant_time.dart';
import 'package:nidustime_saas_app/features/dashboard/day_sheet.dart';
import 'package:nidustime_saas_app/features/dashboard/month_calendar.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(baseUrl: 'http://x', tenant: 't');

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    if (path == 'dashboard/employee-day') {
      final date = query!['date'] as String;
      if (date.endsWith('-10')) {
        // Public holiday: no punches, status must read as holiday, never absent.
        return {
          'data': {
            'date': date, 'status': 'holiday', 'day_type': 'holiday', 'is_holiday': true,
            'holidays': [{'id': 1, 'name': 'Founders Day', 'description': null}],
            'attendance': null, 'leaves': [], 'work_from_home': [], 'punch_requests': [], 'overtime_requests': [], 'meetings': [], 'notices': [], 'tasks_due': [], 'projects_due': [],
          }
        };
      }
      return {
        'data': {
          'date': date, 'status': 'late', 'day_type': 'work', 'is_holiday': false,
          'holidays': [],
          'attendance': {
            'status': 'late', 'clock_in': '$date 09:12:05', 'clock_out': '$date 18:03:10', 'meal_start': '$date 13:00:00', 'meal_end': '$date 13:45:00',
            'late_minutes': 12, 'early_leave_minutes': 0, 'worked_minutes': 495, 'meal_minutes': 45, 'work_mode': 'office',
            'breaks': [{'start': '$date 11:00:00', 'end': '$date 11:10:00', 'minutes': 10}],
          },
          'leaves': [{'id': 1, 'type': 'Sick Leave', 'status': 'approved', 'start_date': date, 'end_date': date, 'duration_minutes': 240, 'reason': 'Fever'}],
          'work_from_home': [],
          'punch_requests': [{'id': 2, 'type': 'clock_out', 'time': '18:00:00', 'status': 'pending', 'reason': 'Forgot'}],
          'overtime_requests': [],
          'meetings': [{'id': 3, 'title': 'Sprint Review', 'start_time': '$date 15:00:00', 'duration': 30, 'meeting_link': 'https://meet.example/x', 'attendee_count': 5}],
          'notices': [{'id': 4, 'type': 'event', 'title': 'Team Lunch', 'time': '12:30', 'location': 'Cafeteria', 'description': 'Join us'}],
          'tasks_due': [{'id': 5, 'title': 'Prepare report', 'status': 'in_progress', 'priority': 'high', 'project': 'Ops'}],
          'projects_due': [],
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
      'tenantTz': 'Asia/Dhaka',
      'employeeTz': '',
    });
  });

  for (final size in const [Size(360, 740), Size(430, 932)]) {
    testWidgets('month calendar: summary, month change and day sheet at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final container = ProviderContainer(overrides: [authProvider.overrideWith((ref) => _FakeAuth())]);
      addTearDown(container.dispose);
      container.read(authProvider);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      final now = tenantNow(container.read(authProvider).session!);
      final ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      final data = <String, dynamic>{
        'attendance_calendar': {'$ym-01': 'present', '$ym-02': 'late', '$ym-03': 'absent', '$ym-04': 'on_leave'},
        'computed_schedule_calendar': <String, dynamic>{},
        'yearly_calendar': {
          'weekly_off_days': ['Friday', 'Saturday'],
          'holidays_by_month': {
            const ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'][now.month - 1]: [
              {'date': '$ym-10', 'name': 'Founders Day'}
            ],
          },
        },
        'meeting_schedules': [],
        'recent_tasks': [
          {'title': 'Prepare report', 'due_date': '$ym-15', 'project': {'name': 'Ops'}}
        ],
        'recent_projects': [],
      };
      await t.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: SingleChildScrollView(child: MonthCalendarCard(data: data)))),
      ));
      await t.pump(const Duration(seconds: 1));

      expect(find.text('Attendance Calendar'), findsOneWidget);

      // The dashboard opens on the WEEK view: a 7-day strip, today's card, week counts.
      expect(find.text('Your week at a glance'), findsOneWidget);
      expect(find.text('Week'), findsOneWidget);
      expect(find.text('Month'), findsOneWidget);
      expect(find.text('Sun'), findsOneWidget); // one weekday header (the strip), not a month grid
      expect(find.textContaining('· Today'), findsOneWidget);
      expect(find.text('Back to this week'), findsNothing);
      await t.tap(find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == 'Next week'));
      await t.pumpAndSettle();
      expect(find.text('Back to this week'), findsOneWidget);
      expect(find.textContaining('· Today'), findsNothing);
      await t.tap(find.text('Back to this week'));
      await t.pumpAndSettle();
      expect(find.textContaining('· Today'), findsOneWidget);
      // Today's card opens the full day record.
      await t.tap(find.text('Full day record'));
      await t.pumpAndSettle();
      expect(find.byType(DaySheet), findsOneWidget);
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();

      // Switch to the month grid.
      await t.tap(find.text('Month'));
      await t.pumpAndSettle();
      expect(find.text('Your month at a glance'), findsOneWidget);
      expect(find.text('Sun'), findsOneWidget);
      // Tap the holiday: sheet lists its name.
      await t.tap(find.text('10').first);
      await t.pumpAndSettle();
      expect(find.text('Founders Day'), findsOneWidget);
      expect(find.text('Holiday'), findsWidgets);
      expect(find.descendant(of: find.byType(DaySheet), matching: find.text('Absent')), findsNothing); // a public holiday is never an absence
      expect(find.text('No punches recorded'), findsNothing);
      await t.tapAt(const Offset(10, 10)); // dismiss sheet
      await t.pumpAndSettle();

      // Task due day.
      await t.tap(find.text('15').first);
      await t.pumpAndSettle();
      // Full day record: punches, meal, breaks, leave, requests, meetings, events, deadlines.
      for (final txt in ['Clock In', '09:12', 'Meal Start', 'Meal End', 'Clock Out', 'Late 12 min', 'Sick Leave']) {
        expect(find.textContaining(txt), findsWidgets, reason: txt);
      }
      // The rest of the record is further down the sheet.
      final sheetList = find.descendant(of: find.byType(DaySheet), matching: find.byType(ListView));
      await t.drag(sheetList, const Offset(0, -1200));
      await t.pumpAndSettle();
      for (final txt in ['Punch requests', 'Sprint Review', 'Team Lunch', 'Prepare report']) {
        expect(find.textContaining(txt), findsWidgets, reason: txt);
      }
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();

      // Next month, then back to today.
      await t.tap(find.byIcon(Icons.chevron_right_rounded).last);
      await t.pumpAndSettle();
      expect(find.text('Back to today'), findsOneWidget);
      await t.tap(find.text('Back to today'));
      await t.pumpAndSettle();
      expect(find.text('Back to today'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
