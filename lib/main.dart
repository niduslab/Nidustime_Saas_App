import 'core/reminders/note_reminders.dart';
import 'core/push/push_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import './core/ui/loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/auth/auth_state.dart';
import 'core/nav/menu.dart';
import 'core/theme/glass.dart';
import 'core/update/update_gate.dart';
import 'features/auth/forgot_password_screen.dart';
import 'features/auth/login_screen.dart';
import 'features/activity/activity_screens.dart';
import 'features/activity/meetings_summary_screen.dart';
import 'features/activity/screenshots_screen.dart';
import 'features/assets/assets_screen.dart';
import 'features/attendance/attendance_screen.dart';
import 'features/attendance/visits_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/documents/document_requests_screen.dart';
import 'features/documents/files_screen.dart';
import 'features/help/guide_screen.dart';
import 'features/help/incidents_screen.dart';
import 'features/help/support_screen.dart';
import 'features/documents/official_documents_screen.dart';
import 'features/money/expense_claims_screen.dart';
import 'features/money/payroll_screen.dart';
import 'features/notifications/notifications.dart';
import 'features/profile/profile.dart';
import 'features/performance/best_employees_screen.dart';
import 'features/requests/leave_screen.dart';
import 'features/requests/overtime_screen.dart';
import 'features/requests/punch_request_screen.dart';
import 'features/requests/wfh_screen.dart';
import 'features/shell/shell.dart';
import 'features/time/holiday_screen.dart';
import 'features/workspace/calendar_screen.dart';
import 'features/workspace/meetings_screen.dart';
import 'features/workspace/notebook_screen.dart';
import 'features/workspace/notices_screen.dart';
import 'features/workspace/projects_screen.dart';
import 'features/time/time_wallet_screen.dart';
import 'features/visits/visit_provider.dart';

/// Modules with a real screen. Anything absent falls back to [ModuleStub].
/// Bottom-tab pages; keep in sync with `_tabs` in features/shell/shell.dart.
const _tabPaths = ['/', '/attendance', '/projects', '/meetings'];

GoRoute _menuRoute(String path) {
  final title = allMenuItems.firstWhere((m) => m.path == path).title;
  return GoRoute(path: path, builder: (_, _) => implemented[path]?.call() ?? ModuleStub(title: title));
}

final implemented = <String, Widget Function()>{
  '/': () => const DashboardScreen(),
  '/best-employees': () => const BestEmployeesScreen(),
  '/expense-claims': () => const ExpenseClaimsScreen(),
  '/payroll': () => const PayrollScreen(),
  '/files': () => const FilesScreen(),
  '/official-documents': () => const OfficialDocumentsScreen(),
  '/document-requests': () => const DocumentRequestsScreen(),
  '/notebook': () => const NotebookScreen(),
  '/calendar': () => const CalendarScreen(),
  '/meetings': () => const MeetingsScreen(),
  '/projects': () => const ProjectsScreen(),
  '/notices': () => const NoticesScreen(),
  '/assets': () => const AssetsScreen(),
  '/activity': () => const MyActivityScreen(),
  '/activity-report': () => const ActivityReportScreen(),
  '/screenshots': () => const ScreenshotsScreen(),
  '/meeting-summaries': () => const MeetingSummariesScreen(),
  '/attendance': () => const AttendanceScreen(),
  '/punch-request': () => const PunchRequestScreen(),
  '/leave-request': () => const LeaveScreen(),
  '/overtime-request': () => const OvertimeScreen(),
  '/work-from-home': () => const WfhScreen(),
  '/visits': () => const VisitsScreen(),
  '/time-wallet': () => const TimeWalletScreen(),
  '/holidays': () => const HolidayScreen(),
  '/incidents': () => const IncidentsScreen(),
  '/support': () => const SupportScreen(),
  '/guide': () => const GuideScreen(),
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NoteReminders.init();
  if (!kIsWeb) {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(timeBackgroundHandler);
      await initPushChannel();
    } catch (e) {
      debugPrint('Push setup skipped: $e');
    }
  }
  runApp(const ProviderScope(child: NidusApp()));
}

class NidusApp extends ConsumerStatefulWidget {
  const NidusApp({super.key});
  @override
  ConsumerState<NidusApp> createState() => _NidusAppState();
}

class _NidusAppState extends ConsumerState<NidusApp> {
  @override
  void initState() {
    super.initState();
    // Push follows the session: register on sign-in, unregister before sign-out.
    final push = ref.read(pushServiceProvider);
    ref.read(authProvider.notifier).beforeSignOut = push.stop;
    ref.listenManual(authProvider.select((a) => a.session != null), (_, signedIn) {
      if (signedIn) push.start();
    });
    if (ref.read(authProvider).session != null) Future.microtask(push.start);
  }

  late final GoRouter _router = GoRouter(
    navigatorKey: rootNavKey,
    refreshListenable: _AuthListenable(ref),
    redirect: (context, state) {
      final auth = ref.read(authProvider);
      if (auth.loading) return null;
      final signedIn = auth.session != null;
      final path = state.uri.path;
      final atAuth = path == '/login' || path == '/forgot-password';
      if (!signedIn) return atAuth ? null : '/login';
      return atAuth ? '/' : null;
    },
    routes: [
      GoRoute(path: '/login', builder: (_, _) => const LoginScreen()),
      GoRoute(path: '/forgot-password', builder: (_, _) => const ForgotPasswordScreen()),
      // Each bottom tab is its own branch kept alive in an IndexedStack, so
      // switching tabs (and coming back to the dashboard) never reloads them.
      // All other pages share the last branch.
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => LiveNotificationHost(child: VisitTrackerHost(child: AppShell(child: shell))),
        branches: [
          for (final p in _tabPaths) StatefulShellBranch(routes: [_menuRoute(p)]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/menu', builder: (_, _) => const MenuScreen()),
            GoRoute(path: '/notifications', builder: (_, _) => const NotificationsScreen()),
            GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
            for (final it in allMenuItems)
              if (!_tabPaths.contains(it.path)) _menuRoute(it.path),
          ]),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final loading = ref.watch(authProvider.select((a) => a.loading));
    return MaterialApp.router(
      title: 'NidusTime',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.light, // always light until a theme switch is added
      routerConfig: _router,
      builder: (context, child) => UpdateGate(
        appKey: 'employee',
        baseUrl: defaultBaseUrl,
        child: loading
            ? const GlassBackground(child: Center(child: AppLoader()))
            : child!,
      ),
    );
  }
}

class _AuthListenable extends ChangeNotifier {
  _AuthListenable(WidgetRef ref) {
    ref.listenManual(authProvider, (_, _) => notifyListeners());
  }
}
