import '../../core/ui/loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

/// Notice dates/times are tenant-local wall clock: shown as-is, never shifted
/// with the device timezone.
class NoticesScreen extends ConsumerStatefulWidget {
  const NoticesScreen({super.key});
  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  final _rows = <Map<String, dynamic>>[];
  String? _type;
  String _q = '';
  int _page = 1;
  bool _more = true, _busy = false;
  String? _error;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) _fetch();
    });
    _fetch();
  }

  @override
  void dispose() {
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
      final p = parsePage(await ref.api.get('notices/published', query: {'page': _page, 'per_page': 12, 'type': ?_type}));
      _rows.addAll(p.rows);
      _more = p.lastPage != null ? _page < p.lastPage! : p.rows.length >= 12;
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
    // Server ignores search for /notices/published, so filter loaded rows here.
    final shown = _rows.where((n) => _q.isEmpty || '${n['title']} ${n['description']}'.toLowerCase().contains(_q)).toList();
    return ScreenFrame(
      title: 'Notices & Events',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search_rounded), isDense: true),
            onChanged: (v) => setState(() => _q = v.toLowerCase()),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final t in const [null, 'notice', 'event'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(t == null ? 'All' : (t == 'notice' ? 'Notices' : 'Events')),
                  selected: _type == t,
                  onSelected: (_) {
                    _type = t;
                    _reload();
                  },
                ),
              ),
          ]),
        ),
        Expanded(
          child: _error != null && _rows.isEmpty
              ? Center(child: FilledButton(onPressed: _reload, child: Text('$_error\nRetry', textAlign: TextAlign.center)))
              : shown.isEmpty && !_busy
                  ? const Center(child: Text('Nothing here yet'))
                  : RefreshIndicator(
                      onRefresh: _reload,
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                        itemCount: shown.length + (_busy ? 1 : 0),
                        itemBuilder: (c, i) {
                          if (i >= shown.length) return const Padding(padding: EdgeInsets.all(16), child: Center(child: AppLoader()));
                          final n = shown[i];
                          final atts = asList(n['attachments']);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: GlassCard(
                              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _NoticeDetail(notice: n))),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text(asStr(n['title']), style: const TextStyle(fontWeight: FontWeight.w600))),
                                  StatusChip(asStr(n['type'])),
                                ]),
                                Text('${asStr(n['date']).split('T').first} ${asStr(n['time']).padRight(5).substring(0, 5).trim()}'),
                                if (asStr(n['location']).isNotEmpty) Text(asStr(n['location']), style: Theme.of(context).textTheme.bodySmall),
                                if (atts.isNotEmpty) Text('${atts.length} attachment(s)', style: Theme.of(context).textTheme.labelSmall),
                              ]),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
    );
  }
}

class _NoticeDetail extends ConsumerStatefulWidget {
  const _NoticeDetail({required this.notice});
  final Map<String, dynamic> notice;
  @override
  ConsumerState<_NoticeDetail> createState() => _NoticeDetailState();
}

class _NoticeDetailState extends ConsumerState<_NoticeDetail> {
  String? _rsvp;
  Map<String, dynamic> _summary = {};
  bool _acked = false, _busy = false;

  bool get _isEvent => asStr(widget.notice['type']) == 'event';
  int get _id => asInt(widget.notice['id']);

  @override
  void initState() {
    super.initState();
    if (_isEvent) _loadRsvp();
  }

  Future<void> _loadRsvp() async {
    try {
      final mine = asMap(unwrap(await ref.api.get('notices/$_id/rsvp')));
      final sum = asMap(unwrap(await ref.api.get('notices/$_id/rsvp-summary')));
      if (mounted) {
        setState(() {
          _rsvp = asStr(mine['response']).isEmpty ? null : asStr(mine['response']);
          _summary = sum;
        });
      }
    } catch (_) {}
  }

  Future<void> _act(Future<void> Function() f, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) toast(context, ok);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.notice;
    final atts = asList(n['attachments']).map(asMap).toList();
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: Text(_isEvent ? 'Event' : 'Notice')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          GlassCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asStr(n['title']), style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text('${asStr(n['date']).split('T').first} ${asStr(n['time']).padRight(5).substring(0, 5).trim()}'
                  '${asStr(n['end_date']).isNotEmpty ? '  →  ${asStr(n['end_date']).split('T').first} ${asStr(n['end_time']).padRight(5).substring(0, 5).trim()}' : ''}'),
              if (asStr(n['location']).isNotEmpty) Row(children: [const Icon(Icons.place_rounded, size: 16), const SizedBox(width: 4), Text(asStr(n['location']))]),
              const SizedBox(height: 10),
              Text(asStr(n['description'])),
            ]),
          ),
          if (atts.isNotEmpty) ...[
            const SizedBox(height: 12),
            GlassCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                for (final a in atts)
                  ListTile(
                    leading: const Icon(Icons.attach_file_rounded),
                    title: Text(asStr(a['original_name'] ?? a['file_name'] ?? a['name'] ?? 'Attachment')),
                    onTap: () => openRemoteFile(ref, context, 'notices/$_id/attachments/${a['id']}/download', asStr(a['original_name'] ?? a['file_name'] ?? 'attachment')),
                  ),
              ]),
            ),
          ],
          const SizedBox(height: 12),
          if (_isEvent)
            GlassCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Will you attend?', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  emptySelectionAllowed: true,
                  segments: const [
                    ButtonSegment(value: 'going', label: Text('Going')),
                    ButtonSegment(value: 'maybe', label: Text('Maybe')),
                    ButtonSegment(value: 'not_going', label: Text('No')),
                  ],
                  selected: {?_rsvp},
                  onSelectionChanged: _busy
                      ? null
                      : (s) {
                          if (s.isEmpty) return;
                          final v = s.first;
                          _act(() async {
                            await ref.api.post('notices/$_id/rsvp', body: {'response': v});
                            _rsvp = v;
                            await _loadRsvp();
                          }, 'RSVP saved');
                        },
                ),
                if (_summary.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_summary.entries.where((e) => e.value is num).map((e) => '${e.key}: ${e.value}').join(' · '), style: Theme.of(context).textTheme.bodySmall)),
              ]),
            )
          else
            FilledButton.icon(
              icon: Icon(_acked ? Icons.check_rounded : Icons.done_all_rounded),
              label: Text(_acked ? 'Acknowledged' : 'Acknowledge'),
              onPressed: _busy || _acked ? null : () => _act(() async {
                    await ref.api.post('notices/$_id/acknowledge');
                    _acked = true;
                  }, 'Acknowledged'),
            ),
        ]),
      ),
    );
  }
}
