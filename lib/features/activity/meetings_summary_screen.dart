import '../../core/ui/loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_protector/screen_protector.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';
import 'activity_screens.dart';

/// Transcripts can hold confidential speech: screenshots blocked, nothing cached.
class MeetingSummariesScreen extends StatelessWidget {
  const MeetingSummariesScreen({super.key});
  @override
  Widget build(BuildContext context) => MonitoringGate(title: 'Meeting Summaries', builder: (_) => const _MeetingsBody());
}

class _MeetingsBody extends ConsumerStatefulWidget {
  const _MeetingsBody();
  @override
  ConsumerState<_MeetingsBody> createState() => _MeetingsBodyState();
}

class _MeetingsBodyState extends ConsumerState<_MeetingsBody> {
  final _rows = <Map<String, dynamic>>[];
  final _q = TextEditingController();
  String? _status;
  int _page = 1;
  bool _more = true, _busy = false;
  String? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    ScreenProtector.protectDataLeakageOn();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _fetch();
    });
    _fetch();
  }

  @override
  void dispose() {
    ScreenProtector.protectDataLeakageOff();
    _q.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _rows.clear();
    _page = 1;
    _more = true;
    _error = null;
    await _fetch();
  }

  Future<void> _fetch() async {
    if (_busy || !_more) return;
    setState(() => _busy = true);
    try {
      final today = tenantNow(ref.session);
      final res = await ref.api.get('monitor/meetings', query: {
        'from': ymd(today.subtract(const Duration(days: 30))),
        'to': ymd(today),
        'page': _page,
        'per_page': 20,
        if (_q.text.trim().isNotEmpty) 'q': _q.text.trim(),
        'status': ?_status,
      });
      final d = asMap(unwrap(res));
      final rows = asList(d['data']).map(asMap).toList();
      _rows.addAll(rows);
      _more = _page < asInt(d['last_page']);
      _page++;
    } catch (e) {
      _error = '$e';
      _more = false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextField(
          controller: _q,
          decoration: const InputDecoration(hintText: 'Search title or transcript', prefixIcon: Icon(Icons.search_rounded), isDense: true),
          onSubmitted: (_) => _reload(),
        ),
      ),
      StatusFilter(value: _status, statuses: const ['summarised', 'transcribed', 'pending', 'failed'], onChanged: (s) {
        _status = s;
        _reload();
      }),
      Expanded(
        child: _error != null && _rows.isEmpty
            ? Center(child: FilledButton(onPressed: _reload, child: Text('$_error\nRetry', textAlign: TextAlign.center)))
            : _rows.isEmpty && !_busy
                ? const Center(child: Text('No meetings in the last 30 days'))
                : RefreshIndicator(
                    onRefresh: _reload,
                    child: ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                      itemCount: _rows.length + (_busy ? 1 : 0),
                      itemBuilder: (c, i) {
                        if (i >= _rows.length) return const Padding(padding: EdgeInsets.all(16), child: Center(child: AppLoader()));
                        final m = _rows[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: GlassCard(
                            onTap: () async {
                              final deleted = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _MeetingDetail(id: asInt(m['id']))));
                              if (deleted == true) _reload();
                            },
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(child: Text(asStr(m['title']).isEmpty ? 'Meeting' : asStr(m['title']), style: const TextStyle(fontWeight: FontWeight.w600))),
                                StatusChip(asStr(m['status'])),
                              ]),
                              Text('${asStr(m['started_at']).split(RegExp('[ T]')).first} · ${fmtMinutes(asInt(m['duration_seconds']) ~/ 60)} · ${asStr(m['mode'])}'),
                              if (asStr(m['summary']).isNotEmpty) Text(asStr(m['summary']), maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                              Text('${asInt(m['action_item_count'])} action items · ${asInt(m['decision_count'])} decisions', style: Theme.of(context).textTheme.labelSmall),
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

class _MeetingDetail extends ConsumerStatefulWidget {
  const _MeetingDetail({required this.id});
  final int id;
  @override
  ConsumerState<_MeetingDetail> createState() => _MeetingDetailState();
}

class _MeetingDetailState extends ConsumerState<_MeetingDetail> {
  late final Future<Map<String, dynamic>> _future = _load();
  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('monitor/meetings/${widget.id}')));

  @override
  void initState() {
    super.initState();
    ScreenProtector.protectDataLeakageOn();
  }

  @override
  void dispose() {
    ScreenProtector.protectDataLeakageOff();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: const Text('Meeting'), actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () async {
              if (!await confirm(context, 'Delete this meeting summary and transcript?', action: 'Delete')) return;
              try {
                await ref.api.delete('monitor/meetings/${widget.id}');
                if (context.mounted) Navigator.pop(context, true);
              } catch (e) {
                if (context.mounted) toast(context, '$e', error: true);
              }
            },
          ),
        ]),
        body: AsyncBody<Map<String, dynamic>>(
          future: _future,
          onRetry: () => setState(() {}),
          builder: (context, m) {
            final ai = asMap(m['ai_summary']);
            final actions = asList(ai['action_items']);
            final decisions = asList(ai['decisions']);
            String item(dynamic i) => i is Map ? asStr(i['text'] ?? i['title'] ?? i['description'] ?? i.values.join(' ')) : asStr(i);
            return ListView(padding: const EdgeInsets.all(16), children: [
              GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(asStr(m['title']).isEmpty ? 'Meeting' : asStr(m['title']), style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 4),
                  StatusChip(asStr(m['status'])),
                  if (asStr(m['failure_reason']).isNotEmpty) Text(asStr(m['failure_reason']), style: TextStyle(color: statusColor('rejected'))),
                  const SizedBox(height: 10),
                  Text(asStr(ai['summary']).isEmpty ? 'No summary yet' : asStr(ai['summary'])),
                ]),
              ),
              if (actions.isNotEmpty) _block(context, 'Action items', actions.map(item)),
              if (decisions.isNotEmpty) _block(context, 'Decisions', decisions.map(item)),
              if (asStr(m['transcript']).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: GlassCard(
                    padding: EdgeInsets.zero,
                    child: ExpansionTile(
                      title: const Text('Transcript'),
                      shape: const Border(),
                      children: [Padding(padding: const EdgeInsets.all(16), child: SelectableText(asStr(m['transcript'])))],
                    ),
                  ),
                ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _block(BuildContext context, String title, Iterable<String> items) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            for (final i in items) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $i')),
          ]),
        ),
      );
}
