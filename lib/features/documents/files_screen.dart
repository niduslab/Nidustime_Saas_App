import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

String _size(dynamic b) {
  final n = asInt(b);
  if (n < 1024) return '$n B';
  if (n < 1024 * 1024) return '${(n / 1024).toStringAsFixed(0)} KB';
  return '${(n / 1024 / 1024).toStringAsFixed(1)} MB';
}

/// My uploads and files shared with me. Sharing, versions and restore are not
/// built yet (see checklist).
class FilesScreen extends StatelessWidget {
  const FilesScreen({super.key});
  @override
  Widget build(BuildContext context) => const DefaultTabController(
        length: 2,
        child: ScreenFrame(
          title: 'Files',
          bottom: TabBar(tabs: [Tab(text: 'My files'), Tab(text: 'Shared with me')]),
          child: TabBarView(children: [_FilesTab(shared: false), _FilesTab(shared: true)]),
        ),
      );
}

class _FilesTab extends ConsumerStatefulWidget {
  const _FilesTab({required this.shared});
  final bool shared;
  @override
  ConsumerState<_FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends ConsumerState<_FilesTab> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  String _q = '';

  Future<List<Map<String, dynamic>>> _load() async {
    final res = await ref.api.get(widget.shared ? 'files/shared-with-me' : 'files', query: {if (!widget.shared && _q.isNotEmpty) 'search': _q});
    final d = unwrap(res);
    final raw = d is Map ? asList(d['shares'] ?? d['data'] ?? d['files']) : asList(d);
    // Shared rows wrap the file: {permission, expires_at, file/fileAsset: {...}}
    return raw.map(asMap).map((r) {
      final f = asMap(r['file'] ?? r['fileAsset'] ?? r['file_asset']);
      return f.isEmpty ? r : {...f, 'permission': r['permission'], 'share_expires_at': r['expires_at']};
    }).toList();
  }

  void _reload() => setState(() { _future = _load(); });

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty || !mounted) return;
    final f = picked.first;
    if ((await f.length() ?? 0) > 50 * 1024 * 1024) {
      if (mounted) toast(context, 'File is larger than 50 MB', error: true);
      return;
    }
    try {
      await ref.api.post('files', body: FormData.fromMap({'file': MultipartFile.fromBytes(await f.readAsBytes(), filename: f.name), 'visibility': 'private'}));
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Column(children: [
        if (!widget.shared)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search files', prefixIcon: Icon(Icons.search_rounded), isDense: true),
              onSubmitted: (v) {
                _q = v.trim();
                _reload();
              },
            ),
          ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            future: _future,
            onRetry: _reload,
            isEmpty: (l) => l.isEmpty,
            builder: (context, files) => RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
                itemCount: files.length,
                itemBuilder: (c, i) {
                  final f = files[i];
                  final name = asStr(f['name'] ?? f['original_name'] ?? f['file_name']);
                  final canDownload = !widget.shared || asStr(f['permission']) != 'view';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        const Icon(Icons.insert_drive_file_rounded, color: brand),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text('${_size(f['size'] ?? f['file_size'])}${widget.shared ? ' · ${asStr(f['permission'])}' : ''}', style: Theme.of(context).textTheme.bodySmall),
                          ]),
                        ),
                        if (canDownload) IconButton(icon: const Icon(Icons.open_in_new_rounded), onPressed: () => openRemoteFile(ref, context, 'files/${f['id']}/download', name)),
                        if (!widget.shared)
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () async {
                              if (!await confirm(context, 'Delete "$name"?', action: 'Delete')) return;
                              try {
                                await ref.api.delete('files/${f['id']}');
                                _reload();
                              } catch (e) {
                                if (context.mounted) toast(context, '$e', error: true);
                              }
                            },
                          ),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ]),
      if (!widget.shared) Positioned(right: 20, bottom: 100, child: FloatingActionButton.extended(onPressed: _upload, icon: const Icon(Icons.upload_rounded), label: const Text('Upload'))),
    ]);
  }
}
