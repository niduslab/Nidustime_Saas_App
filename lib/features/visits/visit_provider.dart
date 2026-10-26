import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_state.dart';
import 'platform_env.dart';
import 'tracker_store.dart';
import 'visit_tracker.dart';

/// One tracker per signed-in employee. Signing out only stops listening; what was
/// recorded stays on the phone and uploads after the next sign-in.
final visitTrackerProvider = StateNotifierProvider<VisitTracker, TrackerState>((ref) {
  final session = ref.watch(authProvider.select((a) => a.session));
  final id = session?.employeeId ?? 0;
  final tracker = VisitTracker(
    env: PlatformTrackerEnv(),
    store: openTrackerStore('${session?.tenant ?? 'x'}_$id'),
    api: ClientTrackerApi(() => ref.read(authProvider.notifier).client),
    employeeId: id,
  );
  if (id != 0) tracker.restore();
  return tracker;
});

/// Starts the tracker with the signed-in shell (so a visit resumes and queued data
/// uploads right after the app opens) and forwards app foreground/background changes.
class VisitTrackerHost extends ConsumerStatefulWidget {
  const VisitTrackerHost({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<VisitTrackerHost> createState() => _VisitTrackerHostState();
}

class _VisitTrackerHostState extends ConsumerState<VisitTrackerHost> {
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onStateChange: (s) => ref.read(visitTrackerProvider.notifier).onLifecycle(s));
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(visitTrackerProvider.select((s) => s.ready));
    return widget.child;
  }
}
