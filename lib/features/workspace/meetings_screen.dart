import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

/// Read-only for employees. The backend meeting write routes lack
/// authorization, so create/edit/delete are deliberately not exposed.
class MeetingsScreen extends ConsumerStatefulWidget {
  const MeetingsScreen({super.key});
  @override
  ConsumerState<MeetingsScreen> createState() => _MeetingsScreenState();
}

class _MeetingsScreenState extends ConsumerState<MeetingsScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  bool _past = false;

  Future<List<Map<String, dynamic>>> _load() async {
    // view=employee limits to meetings I created, attend, or my department is invited to.
    final d = unwrap(await ref.api.get('meetings', query: {'view': 'employee', 'per_page': 100}));
    return (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
  }

  void _reload() => setState(() { _future = _load(); });

  String _start(Map<String, dynamic> m) => asStr(m['start_time']).isNotEmpty ? asStr(m['start_time']) : '${asStr(m['date']).split('T').first} ${asStr(m['time'])}:00';

  @override
  Widget build(BuildContext context) {
    final now = tenantNow(ref.session);
    return ScreenFrame(
      title: 'My Meetings',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('Upcoming')), ButtonSegment(value: true, label: Text('Past'))],
            selected: {_past},
            onSelectionChanged: (s) => setState(() => _past = s.first),
          ),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            future: _future,
            onRetry: _reload,
            builder: (context, all) {
              final s = ref.session;
              final rows = all.where((m) {
                final st = displayWall(_start(m), s);
                final end = st?.add(Duration(minutes: asInt(m['duration'])));
                final over = end != null && end.isBefore(now);
                return over == _past;
              }).toList()
                ..sort((a, b) => _past ? _start(b).compareTo(_start(a)) : _start(a).compareTo(_start(b)));
              if (rows.isEmpty) return const Center(child: Text('No meetings'));
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                  itemCount: rows.length,
                  itemBuilder: (c, i) {
                    final m = rows[i];
                    final st = displayWall(_start(m), s);
                    final link = asStr(m['meeting_link']);
                    final attendees = asList(m['attendees']);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GlassCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(asStr(m['title']), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${st == null ? '' : '${ymd(st)} ${hm(st)}'} · ${asInt(m['duration'])} min'),
                          if (asStr(asMap(m['creator'])['name']).isNotEmpty) Text('Organizer: ${asStr(asMap(m['creator'])['name'])}', style: Theme.of(context).textTheme.bodySmall),
                          if (attendees.isNotEmpty) Text('${attendees.length} attendee(s)', style: Theme.of(context).textTheme.labelSmall),
                          if (link.isNotEmpty && !_past)
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.tonalIcon(
                                icon: const Icon(Icons.video_call_rounded),
                                label: const Text('Join'),
                                onPressed: () async {
                                  final uri = Uri.tryParse(link);
                                  if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                                    if (context.mounted) toast(context, 'Could not open the meeting link', error: true);
                                  }
                                },
                              ),
                            ),
                        ]),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
