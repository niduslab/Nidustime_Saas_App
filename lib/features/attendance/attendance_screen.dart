
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';
import 'punch_card.dart';

class AttendanceScreen extends StatelessWidget {
  const AttendanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: ScreenFrame(
        title: 'My Attendance',
        bottom: const TabBar(tabs: [Tab(text: 'Today'), Tab(text: 'History'), Tab(text: 'Early leave')]),
        child: const TabBarView(children: [_TodayTab(), _HistoryTab(), _EarlyLeaveTab()]),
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
      onRefresh: () async => setState(() { _mode = _loadMode(); }),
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
      ]),
    );
  }
}


class _HistoryTab extends ConsumerStatefulWidget {
  const _HistoryTab();
  @override
  ConsumerState<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<_HistoryTab> {
  late DateTime _month = () {
    final n = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();
    return DateTime(n.year, n.month);
  }();
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final last = DateTime(_month.year, _month.month + 1, 0);
    final res = await ref.api.get('employee/get-attendance-list', query: {
      'employee_id': ref.session.employeeId,
      'start_date': ymd(_month),
      'end_date': ymd(last),
      'per_page': 40,
    });
    final rows = parsePage(res).rows;
    rows.sort((a, b) => asStr(b['work_date']).compareTo(asStr(a['work_date'])));
    return rows;
  }

  void _go(int delta) {
    _month = DateTime(_month.year, _month.month + delta);
    setState(() { _future = _load(); });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.session;
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left_rounded)),
        Text('${_month.year}-${two(_month.month)}', style: Theme.of(context).textTheme.titleMedium),
        IconButton(onPressed: () => _go(1), icon: const Icon(Icons.chevron_right_rounded)),
      ]),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          future: _future,
          onRetry: () => setState(() { _future = _load(); }),
          isEmpty: (l) => l.isEmpty,
          builder: (context, rows) => ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
            itemCount: rows.length,
            itemBuilder: (c, i) {
              final r = rows[i];
              final status = asStr(r['comprehensive_status']).isEmpty ? asStr(r['status']) : asStr(r['comprehensive_status']);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassCard(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(asStr(r['work_date']).split('T').first, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('${hm(displayWall(asStr(r['clock_in']), s))} - ${hm(displayWall(asStr(r['clock_out']), s))}', style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                    StatusChip(status),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    ]);
  }
}

class _EarlyLeaveTab extends ConsumerStatefulWidget {
  const _EarlyLeaveTab();
  @override
  ConsumerState<_EarlyLeaveTab> createState() => _EarlyLeaveTabState();
}

class _EarlyLeaveTabState extends ConsumerState<_EarlyLeaveTab> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final d = unwrap(await ref.api.get('early-leave/mine'));
    return (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
  }

  void _reload() => setState(() { _future = _load(); });

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      future: _future,
      onRetry: _reload,
      isEmpty: (l) => l.isEmpty,
      builder: (context, rows) => ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        itemCount: rows.length,
        itemBuilder: (c, i) {
          final r = rows[i];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(asStr(r['work_date']).split('T').first, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text('Left ${asStr(r['early_leave_minutes'])} min early'),
                if (asStr(r['early_leave_reason']).isNotEmpty)
                  Text(asStr(r['early_leave_reason']), style: Theme.of(context).textTheme.bodySmall)
                else
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () async {
                        final reason = await askEarlyLeaveReason(context, '');
                        if (reason == null) return;
                        try {
                          await ref.api.put('early-leave/${r['id']}/reason', body: {'reason': reason});
                          _reload();
                        } catch (e) {
                          if (context.mounted) toast(context, '$e', error: true);
                        }
                      },
                      child: const Text('Explain'),
                    ),
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }
}
