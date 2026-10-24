import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

/// Read-only. Real API only: no mock fallback (the web page has one; not copied).
class HolidayScreen extends ConsumerStatefulWidget {
  const HolidayScreen({super.key});
  @override
  ConsumerState<HolidayScreen> createState() => _HolidayScreenState();
}

class _HolidayScreenState extends ConsumerState<HolidayScreen> {
  late int _year = DateTime.tryParse(tenantToday(ref.session))?.year ?? DateTime.now().year;
  late Future<List<Map<String, dynamic>>> _future = _load();
  String _q = '';

  Future<List<Map<String, dynamic>>> _load() async {
    final res = await ref.api.get('holidays', query: {'year': _year, 'employee_id': ref.session.employeeId});
    final d = unwrap(res);
    final list = (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
    list.sort((a, b) => asStr(a['date']).compareTo(asStr(b['date'])));
    return list;
  }

  void _reload() => setState(() { _future = _load(); });

  @override
  Widget build(BuildContext context) {
    final today = tenantToday(ref.session);
    return ScreenFrame(
      title: 'Holiday Calendar',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            IconButton(onPressed: () { _year--; _reload(); }, icon: const Icon(Icons.chevron_left_rounded)),
            Text('$_year', style: Theme.of(context).textTheme.titleLarge),
            IconButton(onPressed: () { _year++; _reload(); }, icon: const Icon(Icons.chevron_right_rounded)),
            Expanded(
              child: TextField(
                decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search_rounded), isDense: true),
                onChanged: (v) => setState(() => _q = v.toLowerCase()),
              ),
            ),
          ]),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            future: _future,
            onRetry: _reload,
            isEmpty: (l) => l.isEmpty,
            builder: (context, all) {
              final list = all.where((h) => _q.isEmpty || asStr(h['name']).toLowerCase().contains(_q)).toList();
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                itemCount: list.length,
                itemBuilder: (c, i) {
                  final h = list[i];
                  final date = asStr(h['date']).split('T').first;
                  final weekly = h['type'] == 'weekly';
                  final dt = DateTime.tryParse(date);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Opacity(
                      opacity: date.compareTo(today) < 0 ? 0.55 : 1,
                      child: GlassCard(
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          Container(
                            width: 52,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(color: (weekly ? statusColor('other') : brand).withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
                            child: Column(children: [
                              Text(dt == null ? '' : '${dt.day}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                              Text(dt == null ? '' : const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][dt.month - 1], style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(asStr(h['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text(weekly ? 'Weekly off' : 'Public holiday', style: Theme.of(context).textTheme.bodySmall),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
