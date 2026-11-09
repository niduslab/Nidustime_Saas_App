
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';
import 'attendance_history.dart';
import 'punch_card.dart';
import 'weekly_hours.dart';

class AttendanceScreen extends StatelessWidget {
  const AttendanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: ScreenFrame(
        title: 'My Attendance',
        bottom: const TabBar(tabs: [Tab(text: 'Today'), Tab(text: 'History'), Tab(text: 'Report')]),
        child: const TabBarView(children: [_TodayTab(), AttendanceHistoryTab(), AttendanceReportTab()]),
      ),
    );
  }
}

class _TodayTab extends ConsumerStatefulWidget {
  const _TodayTab();
  @override
  ConsumerState<_TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends ConsumerState<_TodayTab> {
  late Future<String> _mode = _loadMode();
  int _tick = 0; // bumped on pull-to-refresh so the weekly hours reload too

  /// Approved WFH/field days lift the office geofence: tell the employee why.
  Future<String> _loadMode() async {
    try {
      final id = ref.session.employeeId;
      return asStr(asMap(unwrap(await ref.api.get('employee/$id/work-arrangement/today')))['work_mode']);
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async => setState(() { _mode = _loadMode(); _tick++; }),
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        FutureBuilder<String>(
          future: _mode,
          builder: (c, snap) {
            final mode = snap.data ?? '';
            if (mode.isEmpty || mode == 'office') return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GlassCard(child: Row(children: [
                const Icon(Icons.home_work_rounded),
                const SizedBox(width: 12),
                Expanded(child: Text('Approved $mode day: office location check is lifted.')),
              ])),
            );
          },
        ),
        const PunchClockCard(),
        const SizedBox(height: 16),
        WeeklyHoursPager(key: ValueKey(_tick)),
      ]),
    );
  }
}

