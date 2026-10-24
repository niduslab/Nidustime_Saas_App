import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

class _Ev {
  _Ev(this.kind, this.title, [this.sub = '']);
  final String kind; // holiday | meeting | leave | task | note | attendance
  final String title, sub;
}

const _kindColor = {
  'holiday': Color(0xFFD64545),
  'meeting': Color(0xFF5B6CFF),
  'leave': Color(0xFFE09A1A),
  'task': Color(0xFF2E9E5B),
  'note': Color(0xFF9B59B6),
  'attendance': Color(0xFF7A869A),
};

/// Read-only. There is no calendar endpoint: like the web, the month is
/// composed client-side from the dashboard payload, leave requests and notes.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});
  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late DateTime _month = () {
    final n = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();
    return DateTime(n.year, n.month);
  }();
  late Future<Map<String, List<_Ev>>> _future = _load();

  void _collectHolidays(dynamic node, Map<String, List<_Ev>> out) {
    if (node is Map) {
      if (node['date'] != null && node['name'] != null) {
        out.putIfAbsent(asStr(node['date']).split('T').first, () => []).add(_Ev('holiday', asStr(node['name'])));
      } else {
        for (final v in node.values) {
          _collectHolidays(v, out);
        }
      }
    } else if (node is List) {
      for (final v in node) {
        _collectHolidays(v, out);
      }
    }
  }

  Future<Map<String, List<_Ev>>> _load() async {
    final out = <String, List<_Ev>>{};
    void add(String d, _Ev e) => out.putIfAbsent(d.split('T').first.split(' ').first, () => []).add(e);
    final id = ref.session.employeeId;

    final dash = asMap(unwrap(await ref.api.get('dashboard/employee-dashboard')));
    _collectHolidays(asMap(dash['yearly_calendar'])['holidays_by_month'], out);
    for (final m in asList(dash['meeting_schedules']).map(asMap)) {
      final st = displayWall(asStr(m['start_time']), ref.session);
      if (st != null) add(ymd(st), _Ev('meeting', asStr(m['title']), hm(st)));
    }
    for (final t in asList(dash['recent_tasks']).map(asMap)) {
      if (asStr(t['due_date']).isNotEmpty) add(asStr(t['due_date']), _Ev('task', asStr(t['title']), 'Task due'));
    }
    for (final p in asList(dash['recent_projects']).map(asMap)) {
      if (asStr(p['due_date']).isNotEmpty) add(asStr(p['due_date']), _Ev('task', asStr(p['name']), 'Project due'));
    }
    asMap(dash['attendance_calendar']).forEach((d, s) => add(d, _Ev('attendance', asStr(s).replaceAll('_', ' '))));

    // Secondary sources: a failure here must not blank the calendar.
    try {
      final res = await ref.api.get('employees/$id/leave-requests', query: {'limit': 100, 'page': 1});
      for (final l in parsePage(res).rows) {
        final s = DateTime.tryParse(asStr(l['start_date']));
        final e = DateTime.tryParse(asStr(l['end_date']));
        if (s == null || e == null || asStr(l['status']) == 'rejected') continue;
        for (var d = s; !d.isAfter(e) && d.difference(s).inDays < 60; d = d.add(const Duration(days: 1))) {
          add(ymd(d), _Ev('leave', 'Leave (${asStr(l['status'])})'));
        }
      }
    } catch (_) {}
    try {
      final d = unwrap(await ref.api.get('notes'));
      for (final n in (d is Map ? asList(d['data']) : asList(d)).map(asMap)) {
        if (asStr(n['created_at']).isNotEmpty) add(asStr(n['created_at']), _Ev('note', asStr(n['title']).isEmpty ? '(note)' : asStr(n['title'])));
      }
    } catch (_) {}
    return out;
  }

  void _reload() => setState(() { _future = _load(); });

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'My Calendar',
      child: AsyncBody<Map<String, List<_Ev>>>(
        future: _future,
        onRetry: _reload,
        builder: (context, events) {
          final first = DateTime(_month.year, _month.month);
          final days = DateTime(_month.year, _month.month + 1, 0).day;
          final lead = (first.weekday + 6) % 7; // Monday first
          final today = tenantToday(ref.session);
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 120), children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)), icon: const Icon(Icons.chevron_left_rounded)),
                Text('${_month.year}-${two(_month.month)}', style: Theme.of(context).textTheme.titleMedium),
                IconButton(onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)), icon: const Icon(Icons.chevron_right_rounded)),
              ]),
              Row(children: [for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S']) Expanded(child: Center(child: Text(d, style: Theme.of(context).textTheme.labelSmall)))]),
              const SizedBox(height: 6),
              GlassCard(
                padding: const EdgeInsets.all(8),
                child: GridView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero, // else GridView adds the shell bottom-bar inset as a gap
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, childAspectRatio: 0.9),
                  itemCount: lead + days,
                  itemBuilder: (c, i) {
                    if (i < lead) return const SizedBox.shrink();
                    final day = i - lead + 1;
                    final key = '${_month.year}-${two(_month.month)}-${two(day)}';
                    final evs = (events[key] ?? []).where((e) => e.kind != 'attendance').toList();
                    final kinds = evs.map((e) => e.kind).toSet().take(3);
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _day(context, key, events[key] ?? []),
                      child: Container(
                        decoration: key == today ? BoxDecoration(border: Border.all(color: brand, width: 1.5), borderRadius: BorderRadius.circular(10)) : null,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text('$day'),
                          const SizedBox(height: 3),
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            for (final k in kinds) Container(width: 5, height: 5, margin: const EdgeInsets.symmetric(horizontal: 1), decoration: BoxDecoration(color: _kindColor[k], shape: BoxShape.circle)),
                          ]),
                        ]),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Wrap(spacing: 12, children: [
                for (final e in _kindColor.entries.where((e) => e.key != 'attendance'))
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: e.value, shape: BoxShape.circle)),
                    const SizedBox(width: 4),
                    Text(e.key, style: Theme.of(context).textTheme.labelSmall),
                  ]),
              ]),
            ]),
          );
        },
      ),
    );
  }

  void _day(BuildContext context, String key, List<_Ev> evs) {
    showModalBottomSheet(
      useRootNavigator: true, // above the shell nav bar, not under it
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(key, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (evs.isEmpty) const Text('Nothing on this day'),
          for (final e in evs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.circle, size: 12, color: _kindColor[e.kind]),
              title: Text(e.title),
              subtitle: e.sub.isEmpty ? null : Text(e.sub),
            ),
        ]),
      ),
    );
  }
}
