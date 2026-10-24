import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

/// Last [days] days ending today in the tenant timezone (server clamps to 92).
Map<String, dynamic> rangeQuery(WidgetRef ref, int days) {
  final today = tenantNow(ref.session);
  return {'from': ymd(today.subtract(Duration(days: days - 1))), 'to': ymd(today)};
}

class RangeChips extends StatelessWidget {
  const RangeChips({super.key, required this.days, required this.onChanged});
  final int days;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 44,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          for (final d in const [7, 30, 90])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(label: Text('$d days'), selected: days == d, onSelected: (_) => onChanged(d)),
            ),
        ]),
      );
}

/// Shows [child] only when monitoring is enabled for the tenant.
class MonitoringGate extends ConsumerStatefulWidget {
  const MonitoringGate({super.key, required this.title, required this.builder});
  final String title;
  final WidgetBuilder builder;
  @override
  ConsumerState<MonitoringGate> createState() => _MonitoringGateState();
}

class _MonitoringGateState extends ConsumerState<MonitoringGate> {
  late Future<bool> _future = _load();
  Future<bool> _load() async => asMap(unwrap(await ref.api.get('monitor/status')))['monitoring_enabled'] == true;

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: widget.title,
      child: AsyncBody<bool>(
        future: _future,
        onRetry: () => setState(() { _future = _load(); }),
        builder: (context, on) => on
            ? widget.builder(context)
            : const Center(child: Padding(padding: EdgeInsets.all(24), child: GlassCard(child: Text('Activity monitoring is turned off for your company.')))),
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  const _Totals(this.t);
  final Map<String, dynamic> t;
  @override
  Widget build(BuildContext context) {
    Widget cell(String l, String v) => Expanded(
          child: Column(children: [
            Text(v, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(l, style: Theme.of(context).textTheme.labelSmall),
          ]),
        );
    return GlassCard(
      child: Row(children: [
        cell('Active', fmtMinutes(asInt(t['active_minutes']))),
        cell('Idle', fmtMinutes(asInt(t['idle_minutes']))),
        cell('Score', asDouble(t['average_score']).toStringAsFixed(0)),
        cell('Grade', asStr(t['grade']).isEmpty ? '-' : asStr(t['grade'])),
      ]),
    );
  }
}

class _DayBars extends StatelessWidget {
  const _DayBars(this.days);
  final List<Map<String, dynamic>> days;
  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();
    final mx = days.map((d) => asInt(d['active_minutes']) + asInt(d['idle_minutes'])).fold<int>(1, (a, b) => b > a ? b : a);
    return GlassCard(
      child: SizedBox(
        height: 120,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final d in days)
            Expanded(
              child: Tooltip(
                message: '${asStr(d['work_date'] ?? d['date'])}\nActive ${fmtMinutes(asInt(d['active_minutes']))}',
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Container(
                    height: 100 * asInt(d['idle_minutes']) / mx,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    color: Colors.grey.withValues(alpha: 0.4),
                  ),
                  Container(
                    height: 100 * asInt(d['active_minutes']) / mx,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(color: brand, borderRadius: const BorderRadius.vertical(top: Radius.circular(3))),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

String _secs(dynamic s) => fmtMinutes(asInt(s) ~/ 60);

Widget _appRows(BuildContext context, List<Map<String, dynamic>> apps, {String key = 'active_app'}) {
  if (apps.isEmpty) return const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No data for this period')));
  return Column(children: [
    for (final a in apps)
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GlassCard(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(child: Text(asStr(a[key]).isEmpty ? '(unknown)' : asStr(a[key]), maxLines: 1, overflow: TextOverflow.ellipsis)),
            Text(_secs(a['active_seconds']), style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
  ]);
}

/// My Activity: live status + summary + top apps.
class MyActivityScreen extends StatelessWidget {
  const MyActivityScreen({super.key});
  @override
  Widget build(BuildContext context) => MonitoringGate(title: 'My Activity', builder: (_) => const _ActivityBody());
}

class _ActivityBody extends ConsumerStatefulWidget {
  const _ActivityBody();
  @override
  ConsumerState<_ActivityBody> createState() => _ActivityBodyState();
}

class _ActivityBodyState extends ConsumerState<_ActivityBody> {
  int _days = 7;
  late Future<Map<String, dynamic>> _future = _load();
  String? _live;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    try {
      final d = asMap(unwrap(await ref.api.get('monitor/live/me')));
      if (mounted) setState(() => _live = asStr(asMap(d['employee'])['status']));
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _load() async {
    final q = rangeQuery(ref, _days);
    final s = asMap(unwrap(await ref.api.get('monitor/summary', query: q)));
    final a = asMap(unwrap(await ref.api.get('monitor/apps', query: q)));
    return {'summary': s, 'apps': a};
  }

  void _reload() => setState(() { _future = _load(); });

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      RangeChips(days: _days, onChanged: (d) {
        _days = d;
        _reload();
      }),
      Expanded(
        child: AsyncBody<Map<String, dynamic>>(
          future: _future,
          onRetry: _reload,
          builder: (context, d) {
            final s = asMap(d['summary']);
            final apps = asList(asMap(d['apps'])['apps']).map(asMap).toList();
            return RefreshIndicator(
              onRefresh: () async {
                _reload();
                _poll();
              },
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
                if (_live != null && _live!.isNotEmpty)
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: Align(alignment: Alignment.centerLeft, child: StatusChip(_live!))),
                _Totals(asMap(s['totals'])),
                const SizedBox(height: 10),
                _DayBars(asList(s['days']).map(asMap).toList()),
                const SizedBox(height: 14),
                Text('Top apps', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                _appRows(context, apps.take(8).toList()),
                const SizedBox(height: 8),
                Text(
                  'Activity is recorded by the NidusTime desktop agent. This app only shows it.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]),
            );
          },
        ),
      ),
    ]);
  }
}

/// My Activity Report: apps / websites / timeline.
class ActivityReportScreen extends StatelessWidget {
  const ActivityReportScreen({super.key});
  @override
  Widget build(BuildContext context) => MonitoringGate(title: 'My Activity Report', builder: (_) => const _ReportBody());
}

class _ReportBody extends ConsumerStatefulWidget {
  const _ReportBody();
  @override
  ConsumerState<_ReportBody> createState() => _ReportBodyState();
}

class _ReportBodyState extends ConsumerState<_ReportBody> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 3, vsync: this);
  int _days = 7;
  late String _date = tenantToday(ref.session);
  late Future<List<Map<String, dynamic>>> _apps = _loadApps(), _urls = _loadUrls(), _timeline = _loadTimeline();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _loadApps() async =>
      asList(asMap(unwrap(await ref.api.get('monitor/apps', query: rangeQuery(ref, _days))))['apps']).map(asMap).toList();
  Future<List<Map<String, dynamic>>> _loadUrls() async =>
      asList(asMap(unwrap(await ref.api.get('monitor/urls', query: rangeQuery(ref, _days))))['domains']).map(asMap).toList();
  Future<List<Map<String, dynamic>>> _loadTimeline() async =>
      asList(asMap(unwrap(await ref.api.get('monitor/timeline', query: {'date': _date})))['buckets']).map(asMap).toList();

  void _setDays(int d) => setState(() {
        _days = d;
        _apps = _loadApps();
        _urls = _loadUrls();
      });

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      TabBar(controller: _tabs, tabs: const [Tab(text: 'Apps'), Tab(text: 'Websites'), Tab(text: 'Timeline')]),
      Expanded(
        child: TabBarView(controller: _tabs, children: [
          _list(_apps, (c, rows) => _appRows(c, rows), withRange: true),
          _list(_urls, (c, rows) => _appRows(c, rows, key: 'url_domain'), withRange: true),
          Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DateField(label: 'Day', value: _date, onChanged: (v) => setState(() {
                    _date = v;
                    _timeline = _loadTimeline();
                  })),
            ),
            Expanded(child: _list(_timeline, (c, rows) => _timelineRows(c, rows))),
          ]),
        ]),
      ),
    ]);
  }

  Widget _list(Future<List<Map<String, dynamic>>> f, Widget Function(BuildContext, List<Map<String, dynamic>>) b, {bool withRange = false}) {
    return Column(children: [
      if (withRange) RangeChips(days: _days, onChanged: _setDays),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          future: f,
          onRetry: () => setState(() {
            _apps = _loadApps();
            _urls = _loadUrls();
            _timeline = _loadTimeline();
          }),
          builder: (c, rows) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [b(c, rows)]),
        ),
      ),
    ]);
  }

  Widget _timelineRows(BuildContext context, List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) return const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No activity recorded for this day')));
    return Column(children: [
      for (final b in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GlassCard(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text(hm(displayWall(asStr(b['bucket_start']), ref.session)), style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 10),
                Expanded(child: Text(asStr(b['active_app']), maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text(asDouble(b['productivity_score']).toStringAsFixed(0)),
              ]),
              if (asStr(b['window_title']).isNotEmpty) Text(asStr(b['window_title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
              Text('Active ${_secs(b['active_seconds'])} · idle ${_secs(b['idle_seconds'])}', style: Theme.of(context).textTheme.labelSmall),
            ]),
          ),
        ),
    ]);
  }
}
