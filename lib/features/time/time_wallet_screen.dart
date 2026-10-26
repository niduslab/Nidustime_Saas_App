import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

/// Read-only. Employees must never call the wallet write routes.
class TimeWalletScreen extends ConsumerStatefulWidget {
  const TimeWalletScreen({super.key});
  @override
  ConsumerState<TimeWalletScreen> createState() => _TimeWalletScreenState();
}

class _TimeWalletScreenState extends ConsumerState<TimeWalletScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  String _op = 'all';

  Future<List<Map<String, dynamic>>> _load() async {
    final id = ref.session.employeeId;
    final res = await ref.api.get('$id/time-wallets');
    return asList(asMap(unwrap(res))['wallets']).map(asMap).toList();
  }

  void _reload() => setState(() { _future = _load(); });

  /// `annual_leave` -> `Annual Leave` (comp time is earned from overtime).
  String _label(String t) => t == 'comp_time' ? 'Overtime (Comp)' : t.split('_').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'Time Wallet',
      child: AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _reload,
        isEmpty: (w) => w.isEmpty,
        builder: (context, wallets) {
          final history = <Map<String, dynamic>>[
            for (final w in wallets)
              for (final h in asList(w['histories'])) {...asMap(h), '_type': w['type']},
          ]..sort((a, b) => asStr(b['date']).compareTo(asStr(a['date'])));
          final shown = _op == 'all' ? history : history.where((h) => h['operation'] == _op).toList();
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
              SizedBox(
                height: 110,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final w in wallets)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: SizedBox(
                        width: 170,
                        child: GlassCard(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text(_label(asStr(w['type'])), style: Theme.of(context).textTheme.labelMedium),
                            Text(fmtDuration(asDouble(w['balance'])), style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: asDouble(w['balance']) < 0 ? statusColor('rejected') : brand)),
                            if (asDouble(w['monthly_allocation']) > 0) Text('+${fmtDuration(asDouble(w['monthly_allocation']))} / month', style: Theme.of(context).textTheme.bodySmall),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('All')),
                  ButtonSegment(value: 'credit', label: Text('Credit')),
                  ButtonSegment(value: 'debit', label: Text('Debit')),
                ],
                selected: {_op},
                onSelectionChanged: (s) => setState(() => _op = s.first),
              ),
              const SizedBox(height: 12),
              if (shown.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No transactions'))),
              for (final h in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Icon(h['operation'] == 'credit' ? Icons.add_circle_rounded : Icons.remove_circle_rounded,
                          color: h['operation'] == 'credit' ? statusColor('approved') : statusColor('rejected')),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(asStr(h['description']).isEmpty ? _label(asStr(h['_type'])) : asStr(h['description'])),
                          Text(asStr(h['date']).split('T').first, style: Theme.of(context).textTheme.bodySmall),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${h['operation'] == 'credit' ? '+' : '-'}${fmtDuration(asDouble(h['amount']))}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text('Balance ${fmtDuration(asDouble(h['new_balance']))}', style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ]),
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}
