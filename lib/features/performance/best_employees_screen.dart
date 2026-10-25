import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';
import '../notifications/notifications.dart';

class BestEmployeesScreen extends ConsumerStatefulWidget {
  const BestEmployeesScreen({super.key});
  @override
  ConsumerState<BestEmployeesScreen> createState() => _BestEmployeesScreenState();
}

class _BestEmployeesScreenState extends ConsumerState<BestEmployeesScreen> {
  String _period = 'monthly';
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async {
    final res = await ref.read(authProvider.notifier).client.get('performance/leaderboard', query: {'period': _period, 'limit': 12});
    return asMap(unwrap(res));
  }

  void _reload() => setState(() { _future = _load(); });

  @override
  Widget build(BuildContext context) {
    final myId = ref.watch(authProvider).session?.employeeId;
    return Column(children: [
      AppBar(leading: const MenuButton(), title: const Text('Best Employees'), actions: const [NotificationBell()]),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'monthly', label: Text('Month')),
            ButtonSegment(value: 'quarterly', label: Text('Quarter')),
            ButtonSegment(value: 'yearly', label: Text('Year')),
          ],
          selected: {_period},
          onSelectionChanged: (s) {
            _period = s.first;
            _reload();
          },
        ),
      ),
      Expanded(
        child: AsyncBody<Map<String, dynamic>>(
          future: _future,
          onRetry: _reload,
          isEmpty: (d) => asList(d['employees']).isEmpty,
          builder: (context, d) {
            final emps = asList(d['employees']).map(asMap).toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
              children: [
                Text(asStr(d['label']), style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final e in emps) _row(context, e, asInt(e['employee_id']) == myId),
              ],
            );
          },
        ),
      ),
    ]);
  }

  Widget _row(BuildContext context, Map<String, dynamic> e, bool mine) {
    final name = asStr(e['name']);
    final rank = asInt(e['rank']);
    final medal = const {1: Color(0xFFFFC53D), 2: Color(0xFFB8C0CC), 3: Color(0xFFCD7F32)}[rank];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          CircleAvatar(
            backgroundColor: medal ?? brand.withValues(alpha: 0.2),
            child: Text('$rank', style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.black87)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(mine ? '$name (you)' : name, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${asStr(e['department'])} · ${asStr(e['designation'])}', style: Theme.of(context).textTheme.bodySmall),
              Text('Scored on ${asInt(e['metrics_scored'])}/${asInt(e['metrics_total'])} metrics', style: Theme.of(context).textTheme.labelSmall),
            ]),
          ),
          Text(asDouble(e['score']).toStringAsFixed(1), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: brand)),
        ]),
      ),
    );
  }
}
