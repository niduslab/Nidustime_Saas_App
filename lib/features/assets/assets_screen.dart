import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

class AssetsScreen extends StatelessWidget {
  const AssetsScreen({super.key});
  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 2,
        child: _Frame(),
      );
}

class _Frame extends StatelessWidget {
  const _Frame();
  @override
  Widget build(BuildContext context) => const ScreenFrame(
        title: 'My Assets',
        bottom: TabBar(tabs: [Tab(text: 'Assigned'), Tab(text: 'Requests')]),
        child: TabBarView(children: [_AssignedTab(), _RequestsTab()]),
      );
}

class _AssignedTab extends ConsumerStatefulWidget {
  const _AssignedTab();
  @override
  ConsumerState<_AssignedTab> createState() => _AssignedTabState();
}

class _AssignedTabState extends ConsumerState<_AssignedTab> {
  late Future<Map<String, dynamic>> _future = _load();
  bool _returned = false;
  String _q = '';

  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('my/assets')));
  void _reload() => setState(() { _future = _load(); });

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      future: _future,
      onRetry: _reload,
      builder: (context, d) {
        final s = asMap(d['summary']);
        final all = asList(d['assignments']).map(asMap).toList();
        final list = all.where((a) {
          final isReturned = asStr(a['status']) == 'returned' || asStr(a['returned_at']).isNotEmpty;
          if (isReturned != _returned) return false;
          final asset = asMap(a['asset']);
          final hay = '${asset['name']} ${asset['asset_code']} ${asset['serial_number']}'.toLowerCase();
          return _q.isEmpty || hay.contains(_q);
        }).toList();
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
            GlassCard(
              child: Row(children: [
                for (final e in {'Active': s['active'], 'Overdue': s['overdue'], 'Returned': s['returned']}.entries)
                  Expanded(
                    child: Column(children: [
                      Text('${asInt(e.value)}', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, color: e.key == 'Overdue' && asInt(e.value) > 0 ? statusColor('rejected') : null)),
                      Text(e.key, style: Theme.of(context).textTheme.labelSmall),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('Active')), ButtonSegment(value: true, label: Text('Returned'))],
              selected: {_returned},
              onSelectionChanged: (v) => setState(() => _returned = v.first),
            ),
            const SizedBox(height: 10),
            TextField(
              decoration: const InputDecoration(hintText: 'Search name, code, serial', prefixIcon: Icon(Icons.search_rounded), isDense: true),
              onChanged: (v) => setState(() => _q = v.toLowerCase()),
            ),
            const SizedBox(height: 10),
            if (list.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No assets'))),
            for (final a in list) _card(context, a),
          ]),
        );
      },
    );
  }

  Widget _card(BuildContext context, Map<String, dynamic> a) {
    final asset = asMap(a['asset']);
    final due = DateTime.tryParse(asStr(a['expected_return_date']));
    final overdue = asStr(a['status']) != 'returned' && due != null && due.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _AssetDetail(id: asInt(a['id']))));
          _reload();
        },
        child: Row(children: [
          const Icon(Icons.inventory_2_rounded, color: brand),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asStr(asset['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${asStr(asset['asset_code'])} · ${asStr(asMap(asset['category'])['name'])}', style: Theme.of(context).textTheme.bodySmall),
              if (asStr(a['expected_return_date']).isNotEmpty)
                Text('Return by ${asStr(a['expected_return_date']).split('T').first}', style: TextStyle(fontSize: 12, color: overdue ? statusColor('rejected') : null)),
            ]),
          ),
          if (asStr(a['acknowledged_at']).isEmpty && asStr(a['status']) != 'returned') const StatusChip('pending'),
        ]),
      ),
    );
  }
}

class _AssetDetail extends ConsumerStatefulWidget {
  const _AssetDetail({required this.id});
  final int id;
  @override
  ConsumerState<_AssetDetail> createState() => _AssetDetailState();
}

class _AssetDetailState extends ConsumerState<_AssetDetail> {
  late Future<Map<String, dynamic>> _future = _load();
  bool _busy = false;
  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('my/assets/${widget.id}')));

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: const Text('Asset')),
        body: AsyncBody<Map<String, dynamic>>(
          future: _future,
          onRetry: () => setState(() { _future = _load(); }),
          builder: (context, a) {
            final asset = asMap(a['asset']);
            Widget row(String l, dynamic v) => asStr(v).isEmpty
                ? const SizedBox.shrink()
                : Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(l), Flexible(child: Text(asStr(v).split('T').first, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600)))]));
            final logs = asList(asset['maintenance_logs']).map(asMap).toList();
            final needsAck = asStr(a['acknowledged_at']).isEmpty && asStr(a['status']) != 'returned';
            return ListView(padding: const EdgeInsets.all(16), children: [
              GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(asStr(asset['name']), style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  row('Code', asset['asset_code']),
                  row('Serial', asset['serial_number']),
                  row('Brand', asset['brand']),
                  row('Model', asset['model']),
                  row('Category', asMap(asset['category'])['name']),
                  row('Location', asset['location']),
                  row('Condition', asset['condition']),
                  row('Warranty until', asset['warranty_expiry']),
                  const Divider(height: 20),
                  row('Assigned', a['assigned_at']),
                  row('Return by', a['expected_return_date']),
                  row('Returned', a['returned_at']),
                  row('Condition on handover', a['condition_on_assign']),
                  row('Condition on return', a['condition_on_return']),
                  row('Assigned by', asMap(asMap(a['assigned_by'])['user'])['name']),
                ]),
              ),
              if (needsAck) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.check_circle_rounded),
                  label: const Text('Acknowledge receipt'),
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          try {
                            await ref.api.post('my/assets/${widget.id}/acknowledge');
                            if (mounted) setState(() { _future = _load(); });
                          } catch (e) {
                            if (context.mounted) toast(context, '$e', error: true);
                          } finally {
                            if (mounted) setState(() => _busy = false);
                          }
                        },
                ),
              ],
              if (logs.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text('Maintenance history', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final l in logs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        Text(asStr(l['maintenance_type']).replaceAll('_', ' ')),
                        Text(asStr(l['date_in']).split('T').first),
                      ]),
                    ),
                  ),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

class _RequestsTab extends ConsumerStatefulWidget {
  const _RequestsTab();
  @override
  ConsumerState<_RequestsTab> createState() => _RequestsTabState();
}

class _RequestsTabState extends ConsumerState<_RequestsTab> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  Future<List<Map<String, dynamic>>> _load() async =>
      asList(asMap(unwrap(await ref.api.get('my/assets/requests')))['requests']).map(asMap).toList();
  void _reload() => setState(() { _future = _load(); });

  Future<void> _new() async {
    List<Map<String, dynamic>> cats = [];
    try {
      cats = asList(asMap(unwrap(await ref.api.get('my/assets/categories')))['categories']).map(asMap).toList();
    } catch (_) {}
    if (!mounted) return;
    int? cat;
    final reason = TextEditingController();
    final ok = await showFormSheet(
      context,
      title: 'Request an asset',
      fields: (set) => [
        if (cats.isNotEmpty)
          DropdownButtonFormField<int>(
            initialValue: cat,
            decoration: const InputDecoration(labelText: 'Category (optional)'),
            items: [for (final c in cats) DropdownMenuItem(value: asInt(c['id']), child: Text(asStr(c['name'])))],
            onChanged: (v) => set(() => cat = v),
          ),
        TextField(controller: reason, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason')),
      ],
      onSubmit: () async {
        if (reason.text.trim().isEmpty) throw 'Reason is required';
        await ref.api.post('my/assets/requests', body: {'asset_category_id': ?cat, 'reason': reason.text.trim()});
      },
    );
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _reload,
        isEmpty: (l) => l.isEmpty,
        builder: (context, rows) => RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
            itemCount: rows.length,
            itemBuilder: (c, i) {
              final r = rows[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(asStr(asMap(r['category'])['name']).isEmpty ? asStr(asMap(r['asset'])['name']) : asStr(asMap(r['category'])['name']), style: const TextStyle(fontWeight: FontWeight.w600))),
                      StatusChip(asStr(r['status'])),
                    ]),
                    Text(asStr(r['reason'])),
                    if (asStr(r['status']) == 'pending')
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () async {
                            if (!await confirm(context, 'Cancel this request?', action: 'Cancel request')) return;
                            try {
                              await ref.api.post('my/assets/requests/${r['id']}/cancel');
                              _reload();
                            } catch (e) {
                              if (context.mounted) toast(context, '$e', error: true);
                            }
                          },
                          child: const Text('Cancel'),
                        ),
                      ),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
      Positioned(right: 20, bottom: 100, child: FloatingActionButton.extended(onPressed: _new, icon: const Icon(Icons.add_rounded), label: const Text('Request'))),
    ]);
  }
}
