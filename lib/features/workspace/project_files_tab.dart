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

String _day(dynamic v) => asStr(v).split('T').first.split(' ').first;

/// Project Files tab: browse folders, upload, download, create/rename/delete
/// folders and delete files. Mirrors the web explorer
/// (`projects/{id}/files`, `projects/{id}/folders`, `files/{id}/download`).
class ProjectFilesTab extends ConsumerStatefulWidget {
  const ProjectFilesTab({super.key, required this.projectId});
  final int projectId;
  @override
  ConsumerState<ProjectFilesTab> createState() => _ProjectFilesTabState();
}

class _ProjectFilesTabState extends ConsumerState<ProjectFilesTab> {
  // Breadcrumb stack of opened folders; empty = project root.
  final List<({int id, String name})> _stack = [];
  late Future<({List<Map<String, dynamic>> folders, List<Map<String, dynamic>> files})> _future = _load();
  String _q = '';
  bool _busy = false;

  int? get _folderId => _stack.isEmpty ? null : _stack.last.id;

  Future<({List<Map<String, dynamic>> folders, List<Map<String, dynamic>> files})> _load() async {
    final api = ref.api;
    final pid = widget.projectId;
    final fid = _folderId;
    final filesRes = await api.get('projects/$pid/files', query: {
      if (fid != null) 'folder_id': fid,
      if (_q.isNotEmpty) 'search': _q,
    });
    // Folders only matter when browsing (not while searching).
    var folders = <Map<String, dynamic>>[];
    if (_q.isEmpty) {
      try {
        final fRes = await api.get('projects/$pid/folders', query: {if (fid != null) 'parent_folder_id': fid});
        folders = asList(unwrap(fRes)).map(asMap).toList();
      } catch (_) {}
    }
    return (folders: folders, files: asList(unwrap(filesRes)).map(asMap).toList());
  }

  void _reload() => setState(() { _future = _load(); });

  void _open(int id, String name) {
    _stack.add((id: id, name: name));
    _reload();
  }

  void _goTo(int depth) {
    // depth 0 = root; n = keep first n folders.
    _stack.removeRange(depth, _stack.length);
    _reload();
  }

  Future<String?> _askName(String title, {String initial = '', String action = 'Save'}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'Folder name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(action)),
        ],
      ),
    );
  }

  Future<void> _run(Future<void> Function() job, {String? ok}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      if (ok != null && mounted) toast(context, ok);
      _reload();
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newFolder() async {
    final name = await _askName('New folder', action: 'Create');
    if (name == null || name.isEmpty) return;
    await _run(() async {
      await ref.api.post('projects/${widget.projectId}/folders', body: {'name': name, if (_folderId != null) 'parent_folder_id': _folderId});
    }, ok: 'Folder created');
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles();
    if (picked.isEmpty || !mounted) return;
    await _run(() async {
      for (final f in picked) {
        if ((await f.length() ?? 0) > 50 * 1024 * 1024) {
          throw '"${f.name}" is larger than 50 MB';
        }
        await ref.api.post('files', body: FormData.fromMap({
          'file': MultipartFile.fromBytes(await f.readAsBytes(), filename: f.name),
          'project_id': widget.projectId,
          if (_folderId != null) 'folder_id': _folderId,
          'visibility': 'project',
        }));
      }
    }, ok: picked.length == 1 ? 'File uploaded' : '${picked.length} files uploaded');
  }

  Future<void> _folderMenu(Map<String, dynamic> f, String v) async {
    final id = asInt(f['id']);
    final name = asStr(f['name']);
    if (v == 'rename') {
      final n = await _askName('Rename folder', initial: name);
      if (n == null || n.isEmpty || n == name) return;
      await _run(() async => ref.api.put('projects/${widget.projectId}/folders/$id', body: {'name': n}));
    } else if (v == 'delete') {
      if (!await confirm(context, 'Delete folder "$name"?', action: 'Delete')) return;
      await _run(() async => ref.api.delete('projects/${widget.projectId}/folders/$id'), ok: 'Folder deleted');
    }
  }

  Future<void> _deleteFile(Map<String, dynamic> f) async {
    final name = asStr(f['name'] ?? f['original_name']);
    if (!await confirm(context, 'Delete "$name"?', action: 'Delete')) return;
    await _run(() async => ref.api.delete('files/${f['id']}'), ok: 'File deleted');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search files', prefixIcon: Icon(Icons.search_rounded), isDense: true),
              onSubmitted: (v) {
                _q = v.trim();
                _reload();
              },
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(tooltip: 'New folder', onPressed: _busy ? null : _newFolder, icon: const Icon(Icons.create_new_folder_outlined)),
          const SizedBox(width: 4),
          IconButton.filled(tooltip: 'Upload', onPressed: _busy ? null : _upload, icon: const Icon(Icons.upload_rounded)),
        ]),
      ),
      if (_stack.isNotEmpty)
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              TextButton(onPressed: () => _goTo(0), child: const Text('Files')),
              for (var i = 0; i < _stack.length; i++) ...[
                const Icon(Icons.chevron_right_rounded, size: 18),
                TextButton(onPressed: i == _stack.length - 1 ? null : () => _goTo(i + 1), child: Text(_stack[i].name)),
              ],
            ],
          ),
        ),
      if (_busy) const LinearProgressIndicator(minHeight: 2),
      Expanded(
        child: AsyncBody<({List<Map<String, dynamic>> folders, List<Map<String, dynamic>> files})>(
          future: _future,
          onRetry: _reload,
          isEmpty: (r) => r.folders.isEmpty && r.files.isEmpty,
          builder: (context, r) => RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              children: [
                for (final f in r.folders)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                      child: InkWell(
                        onTap: () => _open(asInt(f['id']), asStr(f['name'])),
                        child: Row(children: [
                          const Icon(Icons.folder_rounded, color: brand),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(asStr(f['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text('${asInt(f['file_count'])} file${asInt(f['file_count']) == 1 ? '' : 's'}', style: theme.textTheme.bodySmall),
                            ]),
                          ),
                          PopupMenuButton<String>(
                            onSelected: (v) => _folderMenu(f, v),
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'rename', child: Text('Rename')),
                              PopupMenuItem(value: 'delete', child: Text('Delete')),
                            ],
                          ),
                        ]),
                      ),
                    ),
                  ),
                for (final f in r.files)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(children: [
                        const Icon(Icons.insert_drive_file_rounded, color: brand),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(asStr(f['name'] ?? f['original_name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(
                              [
                                _size(f['size'] ?? f['file_size']),
                                _day(f['created_at']),
                                asStr(asMap(asMap(f['uploaded_by'])['user'])['name']),
                              ].where((s) => s.isNotEmpty).join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Download',
                          icon: const Icon(Icons.download_rounded),
                          onPressed: () => openRemoteFile(ref, context, 'files/${f['id']}/download', asStr(f['original_name'] ?? f['name'])),
                        ),
                        IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _deleteFile(f)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ]);
  }
}
