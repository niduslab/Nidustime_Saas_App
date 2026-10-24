import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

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

Map<String, dynamic> _device() => {'platform': 'mobile', 'os': Platform.operatingSystem};

/// Punches are online-only: the server clock is authoritative.
Future<Map<String, double>?> _location(BuildContext context) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) throw 'Location services are off';
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) throw 'Location permission denied';
    final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
    return {'latitude': pos.latitude, 'longitude': pos.longitude};
  } catch (e) {
    if (context.mounted) toast(context, '$e', error: true);
    return null;
  }
}

class _TodayTab extends ConsumerStatefulWidget {
  const _TodayTab();
  @override
  ConsumerState<_TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends ConsumerState<_TodayTab> {
  late Future<_Today> _future = _load();
  bool _acting = false;

  Future<_Today> _load() async {
    final s = ref.session;
    final id = s.employeeId;
    final att = asMap(unwrap(await ref.api.post('employee/get-attendance', body: {'employee_id': id, 'date': tenantToday(s)})));
    Map<String, dynamic> brk = {};
    Map<String, dynamic> arr = {};
    try {
      brk = asMap(unwrap(await ref.api.get('attendances/break-status', query: {'employee_id': id})));
    } catch (_) {}
    try {
      arr = asMap(unwrap(await ref.api.get('employee/$id/work-arrangement/today')));
    } catch (_) {}
    return _Today(asMap(att['attendance']), brk, arr);
  }

  void _reload() => setState(() { _future = _load(); });

  Future<void> _run(Future<void> Function() action, String done) async {
    if (_acting) return; // block duplicate taps
    setState(() => _acting = true);
    try {
      await action();
      if (mounted) toast(context, done);
      _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _clockIn() async {
    final s = ref.session;
    if (s.shiftId == null) {
      toast(context, 'No shift assigned to your account', error: true);
      return;
    }
    final loc = await _location(context);
    if (loc == null) return;
    await _run(() async {
      await ref.api.post('attendances/punch-in', body: {
        'employee_id': s.employeeId,
        'shift_id': s.shiftId,
        'clock_in': DateTime.now().toUtc().toIso8601String(),
        'clock_in_method': 'mobile',
        'clock_in_location': loc,
        'clock_in_device': _device(),
      });
    }, 'Clocked in');
  }

  Future<void> _clockOut() async {
    final loc = await _location(context);
    if (loc == null) return;
    Future<void> send([String? reason]) => ref.api.put('attendances/punch-out', body: {
          'employee_id': ref.session.employeeId,
          'clock_out_method': 'mobile',
          'clock_out_device': _device(),
          'clock_out_location': loc,
          'early_leave_reason': ?reason,
        });
    await _run(() async {
      try {
        await send();
      } on ApiException catch (e) {
        if (e.statusCode == 422 && '${e.errors?['code']}'.contains('early_leave_reason_required')) {
          if (!mounted) return;
          final reason = await _askReason(context, '${e.errors?['early_leave_minutes'] ?? ''}');
          if (reason == null) throw ApiException('Clock out cancelled');
          await send(reason);
        } else {
          rethrow;
        }
      }
    }, 'Clocked out');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.session;
    return AsyncBody<_Today>(
      future: _future,
      onRetry: _reload,
      builder: (context, t) {
        final a = t.attendance;
        final clockIn = displayWall(asStr(a['clock_in']), s);
        final clockOut = displayWall(asStr(a['clock_out']), s);
        final mealStart = asStr(a['meal_start']).isNotEmpty;
        final mealEnd = asStr(a['meal_end']).isNotEmpty;
        final onBreak = t.brk['on_break'] == true;
        final inNow = clockIn != null && clockOut == null;
        final mode = asStr(t.arrangement['work_mode']);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
            if (mode.isNotEmpty && mode != 'office')
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GlassCard(child: Row(children: [
                  const Icon(Icons.home_work_rounded),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Approved $mode day: office location check is lifted.')),
                ])),
              ),
            GlassCard(
              child: Column(children: [
                Text(tenantToday(s), style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  _stat(context, 'In', hm(clockIn)),
                  _stat(context, 'Out', hm(clockOut)),
                  _stat(context, 'Worked', a['total_worked_minutes'] == null ? '--' : fmtMinutes(asInt(a['total_worked_minutes']))),
                ]),
                if (asStr(a['status']).isNotEmpty) ...[const SizedBox(height: 10), StatusChip(asStr(a['status']))],
                const SizedBox(height: 16),
                if (clockIn == null)
                  FilledButton.icon(onPressed: _acting ? null : _clockIn, icon: const Icon(Icons.login_rounded), label: const Text('Clock in'))
                else if (clockOut == null)
                  FilledButton.icon(onPressed: _acting ? null : _clockOut, icon: const Icon(Icons.logout_rounded), label: const Text('Clock out'))
                else
                  const Text('Done for today'),
              ]),
            ),
            if (inNow) ...[
              const SizedBox(height: 12),
              GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Meal & breaks', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (!mealStart) OutlinedButton(onPressed: _acting ? null : () => _meal(true), child: const Text('Start meal')),
                    if (mealStart && !mealEnd) OutlinedButton(onPressed: _acting ? null : () => _meal(false), child: const Text('End meal')),
                    if (!onBreak)
                      OutlinedButton(onPressed: _acting ? null : () => _break('break-start'), child: const Text('Start break'))
                    else
                      FilledButton(onPressed: _acting ? null : () => _break('break-resume'), child: const Text('Resume work')),
                  ]),
                  if (asInt(t.brk['break_minutes_today']) > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Break today: ${fmtMinutes(asInt(t.brk['break_minutes_today']))}')),
                ]),
              ),
            ],
          ]),
        );
      },
    );
  }

  Future<void> _meal(bool start) async {
    final loc = await _location(context);
    if (loc == null) return;
    final k = start ? 'meal_start' : 'meal_end';
    await _run(() async {
      await ref.api.put(start ? 'attendances/meal-in' : 'attendances/meal-out', body: {
        'employee_id': ref.session.employeeId,
        '${k}_location': loc,
        '${k}_device': _device(),
      });
    }, start ? 'Meal started' : 'Meal ended');
  }

  Future<void> _break(String path) async {
    await _run(() async {
      await ref.api.post('attendances/$path', body: {'employee_id': ref.session.employeeId, 'source': 'mobile'});
    }, path == 'break-start' ? 'Break started' : 'Back to work');
  }

  Widget _stat(BuildContext c, String label, String v) => Column(children: [
        Text(label, style: Theme.of(c).textTheme.labelMedium),
        Text(v, style: Theme.of(c).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
      ]);
}

class _Today {
  _Today(this.attendance, this.brk, this.arrangement);
  final Map<String, dynamic> attendance, brk, arrangement;
}

Future<String?> _askReason(BuildContext context, String minutes) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Leaving early'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (minutes.isNotEmpty) Text('You are leaving $minutes min before your shift ends. A reason is required.'),
        const SizedBox(height: 12),
        TextField(controller: c, maxLength: 1000, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => c.text.trim().length >= 3 ? Navigator.pop(ctx, c.text.trim()) : null, child: const Text('Clock out')),
      ],
    ),
  );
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
                        final reason = await _askReason(context, '');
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
