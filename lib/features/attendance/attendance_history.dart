import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import '../dashboard/day_sheet.dart';
import 'punch_card.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _cap(String s) => s.isEmpty ? '' : s[0].toUpperCase() + s.substring(1).replaceAll('_', ' ');

String _mins(dynamic v) {
  final m = asInt(v);
  if (m <= 0) return '';
  return m >= 60 ? '${m ~/ 60}h ${two(m % 60)}m' : '${m}m';
}

/// `13:30` / `13:30:00` -> `1:30 PM`.
String _clock(dynamic v) {
  final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(asStr(v));
  return m == null ? '' : hm12(DateTime(2000, 1, 1, int.parse(m[1]!), int.parse(m[2]!)));
}

String _range(DateTime month, String today) {
  final last = DateTime(month.year, month.month + 1, 0);
  final end = ymd(last).compareTo(today) > 0 ? today : ymd(last);
  return end;
}

/// Loads the caller's analytics (classified days, same numbers as the admin report) for a month.
Future<Map<String, dynamic>> _analytics(WidgetRef ref, DateTime month) async {
  final today = tenantToday(ref.session);
  final from = ymd(month);
  final to = _range(month, today);
  if (to.compareTo(from) < 0) return {};
  return asMap(unwrap(await ref.api.get('reports/my/analytics', query: {'from': from, 'to': to})));
}

class _MonthBar extends StatelessWidget {
  const _MonthBar({required this.month, required this.onGo});
  final DateTime month;
  final ValueChanged<int> onGo;
  @override
  Widget build(BuildContext context) => Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(onPressed: () => onGo(-1), icon: const Icon(Icons.chevron_left_rounded)),
        Text('${month.year}-${two(month.month)}', style: Theme.of(context).textTheme.titleMedium),
        IconButton(onPressed: () => onGo(1), icon: const Icon(Icons.chevron_right_rounded)),
      ]);
}

DateTime _thisMonth(WidgetRef ref) {
  final n = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();
  return DateTime(n.year, n.month);
}

// ---------------------------------------------------------------- History

class AttendanceHistoryTab extends ConsumerStatefulWidget {
  const AttendanceHistoryTab({super.key});
  @override
  ConsumerState<AttendanceHistoryTab> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<AttendanceHistoryTab> {
  late DateTime _month = _thisMonth(ref);
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final last = DateTime(_month.year, _month.month + 1, 0);
    final results = await Future.wait([
      _analytics(ref, _month),
      ref.api
          .get('dashboard/employee-history', query: {'from': ymd(_month), 'to': ymd(last)})
          .then((r) => asMap(asMap(unwrap(r))['days']))
          .catchError((_) => <String, dynamic>{}),
    ]);
    final daily = asList(asMap(results[0])['daily']).map(asMap).toList();
    final events = asMap(results[1]);
    final rows = <Map<String, dynamic>>[];
    for (final d in daily) {
      if (asStr(d['category']) == 'future') continue;
      rows.add({...d, 'events': asMap(events[asStr(d['date'])])});
    }
    rows.sort((a, b) => asStr(b['date']).compareTo(asStr(a['date'])));
    return rows;
  }

  void _go(int delta) {
    _month = DateTime(_month.year, _month.month + delta);
    setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    final today = tenantToday(ref.session);
    return Column(children: [
      _MonthBar(month: _month, onGo: _go),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          future: _future,
          onRetry: () => setState(() => _future = _load()),
          isEmpty: (l) => l.isEmpty,
          builder: (context, rows) => ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
            itemCount: rows.length,
            itemBuilder: (c, i) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _DayCard(row: rows[i], isToday: asStr(rows[i]['date']) == today),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.row, required this.isToday});
  final Map<String, dynamic> row;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final date = asStr(row['date']);
    final dt = DateTime.tryParse(date);
    final cat = asStr(row['category']);
    final ev = asMap(row['events']);
    List<Map<String, dynamic>> list(String k) => asList(ev[k]).map(asMap).toList();

    final late = asInt(row['late_minutes']);
    final early = asInt(row['early_leave_minutes']);
    final flags = asList(row['flags']).map(asStr).toList();
    final cin = asStr(row['clock_in']);
    final cout = asStr(row['clock_out']);
    final worked = _mins(row['actual_minutes']);
    final holidays = list('holidays');
    final leaves = list('leaves');
    final wfh = list('work_from_home');
    final punches = list('punch_requests');
    final ot = list('overtime_requests');
    final meetings = list('meetings');
    final notices = list('notices');
    final tasks = list('tasks_due');

    final (label, color) = dayStatusStyle(cat);

    final chips = <Widget>[
      if (late > 0) _chip(Icons.schedule_rounded, 'Late ${_mins(late)}', const Color(0xFFE09A1A)),
      if (early > 0) _chip(Icons.logout_rounded, 'Left ${_mins(early)} early', kAmber),
      if (flags.contains('missing_punch')) _chip(Icons.error_outline_rounded, 'Missing clock-out', kRed),
      if (flags.contains('open_shift')) _chip(Icons.timelapse_rounded, 'Shift open', kBlue),
      if (flags.contains('non_working_day_attendance')) _chip(Icons.event_busy_rounded, 'Worked on day off', kBlue),
      for (final h in holidays) _chip(Icons.celebration_rounded, asStr(h['name']), kAmber),
      for (final l in leaves) _chip(Icons.beach_access_rounded, '${asStr(l['type']).isEmpty ? 'Leave' : asStr(l['type'])} · ${_cap(asStr(l['status']))}', const Color(0xFFE09A1A)),
      for (final w in wfh) _chip(Icons.home_work_rounded, '${_cap(asStr(w['mode']).isEmpty ? 'WFH' : asStr(w['mode']))} · ${_cap(asStr(w['status']))}', kBlue),
      for (final p in punches) _chip(Icons.touch_app_rounded, 'Punch req ${_cap(asStr(p['type']))}${asStr(p['time']).isEmpty ? '' : ' ${_clock(p['time'])}'} · ${_cap(asStr(p['status']))}', const Color(0xFF6D5DF6)),
      for (final o in ot) _chip(Icons.more_time_rounded, 'Overtime ${_mins(o['approved_minutes']).isNotEmpty ? _mins(o['approved_minutes']) : _mins(o['minutes'])} · ${_cap(asStr(o['status']))}', kAmber),
      if (meetings.isNotEmpty) _chip(Icons.videocam_rounded, '${meetings.length} meeting${meetings.length == 1 ? '' : 's'}', kBlue),
      if (notices.isNotEmpty) _chip(Icons.campaign_rounded, '${notices.length} notice${notices.length == 1 ? '' : 's'}/event${notices.length == 1 ? '' : 's'}', const Color(0xFF6D5DF6)),
      if (tasks.isNotEmpty) _chip(Icons.flag_rounded, '${tasks.length} task${tasks.length == 1 ? '' : 's'} due', kGreen),
    ];

    final times = cin.isEmpty && cout.isEmpty
        ? (cat == 'weekly_off' || cat == 'holiday' || cat == 'on_leave' ? '' : 'No punches')
        : '${cin.isEmpty ? '--:--' : _clock(cin)} - ${cout.isEmpty ? '--:--' : _clock(cout)}${worked.isEmpty ? '' : '  ·  $worked worked'}';

    return Pressable(
      onTap: () => showDaySheet(context, date, isToday),
      child: GlassCard(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                '$date${dt == null ? '' : '  ${_weekdays[dt.weekday - 1]}'}${isToday ? '  · Today' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w700, color: kInk),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
              child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          ]),
          if (times.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(times, style: const TextStyle(fontSize: 12.5, color: kMuted))),
          if (chips.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: chips)),
        ]),
      ),
    );
  }

  Widget _chip(IconData icon, String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: c),
          const SizedBox(width: 4),
          Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700))),
        ]),
      );
}

// ----------------------------------------------------------------- Report

class AttendanceReportTab extends ConsumerStatefulWidget {
  const AttendanceReportTab({super.key});
  @override
  ConsumerState<AttendanceReportTab> createState() => _ReportState();
}

class _ReportState extends ConsumerState<AttendanceReportTab> {
  late DateTime _month = _thisMonth(ref);
  late Future<Map<String, dynamic>> _future = _analytics(ref, _month);
  late Future<List<Map<String, dynamic>>> _early = _loadEarly();

  Future<List<Map<String, dynamic>>> _loadEarly() async {
    final d = unwrap(await ref.api.get('early-leave/mine'));
    final month = '${_month.year}-${two(_month.month)}';
    return (d is Map ? asList(d['data']) : asList(d)).map(asMap).where((r) => asStr(r['work_date']).startsWith(month)).toList();
  }

  void _go(int delta) {
    _month = DateTime(_month.year, _month.month + delta);
    setState(() {
      _future = _analytics(ref, _month);
      _early = _loadEarly();
    });
  }

  void _reload() => setState(() {
        _future = _analytics(ref, _month);
        _early = _loadEarly();
      });

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _MonthBar(month: _month, onGo: _go),
      Expanded(
        child: AsyncBody<Map<String, dynamic>>(
          future: _future,
          onRetry: _reload,
          isEmpty: (m) => m.isEmpty,
          builder: (context, data) => RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
              _summary(data),
              const SizedBox(height: 12),
              _hours(data),
              const SizedBox(height: 12),
              _requests(data),
              const SizedBox(height: 12),
              _earlyLeave(),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _stat(String label, Object? value, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: c.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            Text('${value ?? '—'}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c)),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: kMuted, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  Widget _title(String t) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kInk)));

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [Expanded(child: Text(k, style: const TextStyle(color: kMuted))), Text(v, style: const TextStyle(fontWeight: FontWeight.w700, color: kInk))]),
      );

  String _pct(dynamic v) => v == null ? '—' : '${(v is num ? v : num.tryParse('$v') ?? 0).toStringAsFixed(v is int ? 0 : 1)}%';

  Widget _summary(Map<String, dynamic> data) {
    final a = asMap(data['attendance']);
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Attendance'),
        Row(children: [_stat('Present', a['present_days'], kGreen), _stat('Late', a['late_days'], const Color(0xFFE09A1A)), _stat('Absent', a['absent_days'], kRed)]),
        Row(children: [_stat('Early leave', a['early_departure_days'], kAmber), _stat('On leave', a['leave_days'], kBlue), _stat('Missing punch', a['missing_punch_days'], kRed)]),
        const SizedBox(height: 6),
        _kv('Attendance rate', _pct(a['attendance_rate'])),
        _kv('Expected working days', '${a['expected_days'] ?? '—'}'),
        _kv('Half days', '${a['half_days'] ?? 0}'),
        _kv('Holidays / weekly off', '${a['holiday_days'] ?? 0} / ${a['weekly_off_days'] ?? 0}'),
        if (asInt(a['non_working_day_attendance_days']) > 0) _kv('Worked on days off', '${a['non_working_day_attendance_days']}'),
      ]),
    );
  }

  Widget _hours(Map<String, dynamic> data) {
    final a = asMap(data['attendance']);
    final ot = asMap(data['overtime']);
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Hours'),
        _kv('Worked', a['actual_minutes'] == null ? '—' : fmtMinutes(asInt(a['actual_minutes']))),
        _kv('Scheduled (complete days)', fmtMinutes(asInt(a['scheduled_minutes_complete']))),
        _kv('Utilization', _pct(a['hours_utilization'])),
        _kv('Overtime approved', fmtMinutes(asInt(ot['approved_minutes']))),
        if (asInt(ot['pending_minutes']) > 0) _kv('Overtime pending', fmtMinutes(asInt(ot['pending_minutes']))),
      ]),
    );
  }

  Widget _requests(Map<String, dynamic> data) {
    final leave = asMap(data['leave']);
    final lr = asMap(leave['requests']);
    final wfh = asMap(asMap(data['wfh'])['requests']);
    final bal = asList(data['leave_balances']).map(asMap).toList();
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Leave & work arrangement'),
        _kv('Approved leave days', '${leave['approved_days'] ?? 0}'),
        _kv('Leave requests (approved / pending / rejected)', '${lr['approved'] ?? 0} / ${lr['pending'] ?? 0} / ${lr['rejected'] ?? 0}'),
        _kv('WFH requests (approved / pending / rejected)', '${wfh['approved'] ?? 0} / ${wfh['pending'] ?? 0} / ${wfh['rejected'] ?? 0}'),
        for (final b in bal) _kv('Balance · ${_cap(asStr(b['type']))}', '${b['balance_hours']} h'),
      ]),
    );
  }

  Widget _earlyLeave() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _early,
      builder: (context, snap) {
        final rows = snap.data ?? const <Map<String, dynamic>>[];
        if (rows.isEmpty) return const SizedBox.shrink();
        return GlassCard(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _title('Early leave this month'),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${asStr(r['work_date']).split('T').first} · left ${asStr(r['early_leave_minutes'])} min early', style: const TextStyle(fontWeight: FontWeight.w600, color: kInk)),
                      if (asStr(r['early_leave_reason']).isNotEmpty) Text(asStr(r['early_leave_reason']), style: const TextStyle(fontSize: 12.5, color: kMuted)),
                    ]),
                  ),
                  if (asStr(r['early_leave_reason']).isEmpty)
                    TextButton(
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
                ]),
              ),
          ]),
        );
      },
    );
  }
}
