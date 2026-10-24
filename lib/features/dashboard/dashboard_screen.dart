import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';
import '../attendance/punch_card.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});
  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async {
    final res = await ref.read(authProvider.notifier).client.get('dashboard/employee-dashboard');
    return asMap(unwrap(res));
  }

  Future<void> _reload() async {
    setState(() { _future = _load(); });
    await _future.catchError((_) => <String, dynamic>{});
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(authProvider).session?.userName ?? '';
    return AsyncBody<Map<String, dynamic>>(
      future: _future,
      onRetry: _reload,
      builder: (context, d) => RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            Row(children: [
              const MenuButton(),
              Expanded(child: Text('Hello, $name', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 16),
            const PunchClockCard(),
            const SizedBox(height: 12),
            _requests(context, asMap(d['request_summary'])),
            _weekly(context, asMap(d['work_hours_weekly'])),
            _leave(context, asMap(d['annual_leave_usage'])),
            _wallets(context, asList(d['wallets'])),
            _list(context, 'Upcoming meetings', asList(d['meeting_schedules']), (m) => asStr(m['title']),
                (m) => asStr(m['start_time']), () => context.go('/meetings')),
            _list(context, 'Notices', asList(d['notices']), (n) => asStr(n['title']), (n) => asStr(n['date']),
                () => context.go('/notices')),
            _list(context, 'Recent tasks', asList(d['recent_tasks']), (t) => asStr(t['title']),
                (t) => '${asStr(asMap(t['project'])['name'])} · ${asStr(t['status'])}', () => context.go('/projects')),
            _list(context, 'Recent projects', asList(d['recent_projects']), (p) => asStr(p['name']),
                (p) => '${asInt(p['progress'])}% · due ${asStr(p['due_date'])}', () => context.go('/projects')),
            _list(context, 'Recent notes', asList(d['recent_notes']), (n) => asStr(n['title']), (n) => asStr(n['type']),
                () => context.go('/notebook')),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title, Widget child, {VoidCallback? onTap}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: GlassCard(
          onTap: onTap,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            child,
          ]),
        ),
      );

  Widget _requests(BuildContext context, Map<String, dynamic> s) {
    const kinds = [('leave_requests', 'Leave', '/leave-request'), ('punch_requests', 'Punch', '/punch-request'), ('overtime_requests', 'Overtime', '/overtime-request')];
    return Row(children: [
      for (final k in kinds)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 12),
            child: GlassCard(
              padding: const EdgeInsets.all(12),
              onTap: () => context.go(k.$3),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(k.$2, style: Theme.of(context).textTheme.labelMedium),
                Text('${asInt(asMap(s[k.$1])['pending'])}', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const Text('pending', style: TextStyle(fontSize: 11)),
              ]),
            ),
          ),
        ),
    ]);
  }

  Widget _weekly(BuildContext context, Map<String, dynamic> w) {
    final days = asList(w['days']).map(asMap).toList();
    if (days.isEmpty) return const SizedBox.shrink();
    final maxM = days.map((d) => asInt(d['regular_minutes']) + asInt(d['extra_minutes'])).fold<int>(1, (a, b) => b > a ? b : a);
    final total = days.fold<int>(0, (a, d) => a + asInt(d['regular_minutes']) + asInt(d['extra_minutes']));
    return _section(
      context,
      'This week · ${fmtMinutes(total)}',
      SizedBox(
        height: 110,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final d in days)
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Container(
                  height: 70 * (asInt(d['regular_minutes']) + asInt(d['extra_minutes'])) / maxM,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(color: brand.withValues(alpha: 0.8), borderRadius: BorderRadius.circular(6)),
                ),
                const SizedBox(height: 4),
                Text(asStr(d['label']), style: const TextStyle(fontSize: 11)),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _leave(BuildContext context, Map<String, dynamic> l) {
    if (l.isEmpty || l['entitlement_days'] == null) return const SizedBox.shrink();
    final used = asDouble(l['used_days']);
    final ent = asDouble(l['entitlement_days']);
    return _section(
      context,
      asStr(l['leave_type']).isEmpty ? 'Annual leave' : asStr(l['leave_type']),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LinearProgressIndicator(value: ent > 0 ? (used / ent).clamp(0, 1) : 0, minHeight: 8, borderRadius: BorderRadius.circular(8)),
        const SizedBox(height: 6),
        Text('$used of $ent days used'),
      ]),
      onTap: () => context.go('/leave-request'),
    );
  }

  Widget _wallets(BuildContext context, List<dynamic> ws) {
    if (ws.isEmpty) return const SizedBox.shrink();
    return _section(
      context,
      'Time wallets',
      Column(children: [
        for (final w in ws.map(asMap))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(asStr(w['type'])),
              Text('${asStr(w['balance'])} ${asStr(w['currency_type'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
      ]),
      onTap: () => context.go('/time-wallet'),
    );
  }

  Widget _list(BuildContext context, String title, List<dynamic> items, String Function(Map<String, dynamic>) t,
      String Function(Map<String, dynamic>) sub, VoidCallback onTap) {
    if (items.isEmpty) return const SizedBox.shrink();
    return _section(
      context,
      title,
      Column(children: [
        for (final i in items.map(asMap).take(5))
          ListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(t(i), maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(sub(i))),
      ]),
      onTap: onTap,
    );
  }
}
