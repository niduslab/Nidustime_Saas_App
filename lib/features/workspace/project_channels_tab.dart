import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

/// Project channels. Chat itself lives in the Nexa app, so tapping a channel
/// deep-links to `nexa://open/chat/channel/{id}` instead of opening chat here.
class ProjectChannelsTab extends ConsumerStatefulWidget {
  const ProjectChannelsTab({super.key, required this.projectId});
  final int projectId;
  @override
  ConsumerState<ProjectChannelsTab> createState() => _ProjectChannelsTabState();
}

class _ProjectChannelsTabState extends ConsumerState<ProjectChannelsTab> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final api = ref.api;
    var rows = asList(unwrap(await api.get('projects/${widget.projectId}/channels'))).map(asMap).toList();
    if (rows.isEmpty) {
      // Older projects predate channel auto-provisioning; create on demand.
      try {
        rows = asList(unwrap(await api.post('projects/${widget.projectId}/channels/provision'))).map(asMap).toList();
      } catch (_) {}
    }
    return rows;
  }

  void _reload() => setState(() { _future = _load(); });

  Future<void> _openInNexa(Map<String, dynamic> ch) async {
    final uri = Uri.parse('nexa://open/chat/channel/${asInt(ch['id'])}');
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!ok && mounted) toast(context, 'Nexa app not found. Install or open Nexa to chat in this channel.', error: true);
  }

  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _reload,
        isEmpty: (l) => l.isEmpty,
        builder: (c, rows) => RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length,
            itemBuilder: (c, i) {
              final ch = rows[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassCard(
                  padding: const EdgeInsets.all(12),
                  child: InkWell(
                    onTap: () => _openInNexa(ch),
                    child: Row(children: [
                      const Icon(Icons.tag_rounded, size: 20, color: brand),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(asStr(ch['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${asInt(ch['members_count'])} members', style: Theme.of(c).textTheme.bodySmall),
                        ]),
                      ),
                      const Icon(Icons.open_in_new_rounded, size: 18),
                      const SizedBox(width: 4),
                      Text('Open in Nexa', style: Theme.of(c).textTheme.bodySmall?.copyWith(color: brand)),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      );
}
