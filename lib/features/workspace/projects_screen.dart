import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

const _statuses = ['not_started', 'in_progress', 'on_hold', 'completed'];

String _label(String s) => s.replaceAll('_', ' ');

List<Map<String, dynamic>> _rows(dynamic res) {
  final d = unwrap(res);
  return (d is Map ? asList(d['data'] ?? d['projects'] ?? d['tasks']) : asList(d)).map(asMap).toList();
}

/// Projects and tasks. Access is membership/ownership based on the server;
/// Gantt, budget, baselines, CSV and templates are web-only. Project creation
/// is not offered (web gates it by a tenant role list the app cannot verify).
class ProjectsScreen extends ConsumerStatefulWidget {
  const ProjectsScreen({super.key});
  @override
  ConsumerState<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends ConsumerState<ProjectsScreen> {
  int _tab = 0; // 0 my projects, 1 shared, 2 my tasks
  String _q = '';
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final path = ['my-projects', 'shared-task-projects', 'tasks/my-tasks'][_tab];
    return _rows(await ref.api.get(path, query: {'per_page': 50}));
  }

  void _reload() => setState(() { _future = _load(); });

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'My Projects',
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<int>(
            segments: const [ButtonSegment(value: 0, label: Text('Mine')), ButtonSegment(value: 1, label: Text('Shared')), ButtonSegment(value: 2, label: Text('My tasks'))],
            selected: {_tab},
            onSelectionChanged: (s) {
              _tab = s.first;
              _reload();
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search_rounded), isDense: true), onChanged: (v) => setState(() => _q = v.toLowerCase())),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            future: _future,
            onRetry: _reload,
            builder: (context, all) {
              final rows = all.where((r) => _q.isEmpty || '${r['name']} ${r['title']}'.toLowerCase().contains(_q)).toList();
              if (rows.isEmpty) return const Center(child: Text('Nothing here yet'));
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                  itemCount: rows.length,
                  itemBuilder: (c, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _tab == 2 ? _taskCard(c, rows[i]) : _projectCard(c, rows[i]),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _projectCard(BuildContext context, Map<String, dynamic> p) {
    final total = asInt(p['tasks_count']);
    final done = asInt(p['completed_tasks_count']);
    return GlassCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ProjectDetail(project: p))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(asStr(p['name']), style: const TextStyle(fontWeight: FontWeight.w600))),
          StatusChip(_label(asStr(p['status']))),
        ]),
        if (asStr(p['due_date']).isNotEmpty) Text('Due ${asStr(p['due_date']).split('T').first} · ${asStr(p['priority'])}', style: Theme.of(context).textTheme.bodySmall),
        if (total > 0) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: done / total, minHeight: 6, borderRadius: BorderRadius.circular(6)),
          Text('$done / $total tasks', style: Theme.of(context).textTheme.labelSmall),
        ],
      ]),
    );
  }

  Widget _taskCard(BuildContext context, Map<String, dynamic> t) => GlassCard(
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TaskDetail(task: t)));
          _reload();
        },
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asStr(t['title']), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${asStr(asMap(t['project'])['name'])}${asStr(t['due_date']).isEmpty ? '' : ' · due ${asStr(t['due_date']).split('T').first}'}', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          StatusChip(_label(asStr(t['status']))),
        ]),
      );
}

class _ProjectDetail extends StatelessWidget {
  const _ProjectDetail({required this.project});
  final Map<String, dynamic> project;

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: Text(asStr(project['name'])),
            bottom: const TabBar(isScrollable: true, tabs: [Tab(text: 'Overview'), Tab(text: 'Tasks'), Tab(text: 'Files'), Tab(text: 'Members')]),
          ),
          body: TabBarView(children: [
            ListView(padding: const EdgeInsets.all(16), children: [
              GlassCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  StatusChip(_label(asStr(project['status']))),
                  const SizedBox(height: 8),
                  Text(asStr(project['description']).isEmpty ? 'No description' : asStr(project['description'])),
                  const SizedBox(height: 8),
                  if (asStr(project['start_date']).isNotEmpty) Text('Start: ${asStr(project['start_date']).split('T').first}'),
                  if (asStr(project['due_date']).isNotEmpty) Text('Due: ${asStr(project['due_date']).split('T').first}'),
                  if (asStr(project['priority']).isNotEmpty) Text('Priority: ${asStr(project['priority'])}'),
                ]),
              ),
            ]),
            _ProjectTasks(projectId: asInt(project['id'])),
            _SimpleList(path: 'projects/${project['id']}/files', title: (r) => asStr(r['name'] ?? r['original_name']), sub: (r) => asStr(r['created_at']).split('T').first, empty: 'No files'),
            _SimpleList(path: 'projects/${project['id']}/members', title: (r) => asStr(asMap(r['employee'])['name'] ?? asMap(asMap(r['employee'])['user'])['name'] ?? r['name']), sub: (r) => asStr(r['role']), empty: 'No members'),
          ]),
        ),
      ),
    );
  }
}

class _SimpleList extends ConsumerStatefulWidget {
  const _SimpleList({required this.path, required this.title, required this.sub, required this.empty});
  final String path, empty;
  final String Function(Map<String, dynamic>) title, sub;
  @override
  ConsumerState<_SimpleList> createState() => _SimpleListState();
}

class _SimpleListState extends ConsumerState<_SimpleList> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  Future<List<Map<String, dynamic>>> _load() async => _rows(await ref.api.get(widget.path));

  @override
  Widget build(BuildContext context) => AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: () => setState(() { _future = _load(); }),
        isEmpty: (l) => l.isEmpty,
        builder: (c, rows) => ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          itemBuilder: (c, i) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(padding: const EdgeInsets.all(12), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Flexible(child: Text(widget.title(rows[i]))), Text(widget.sub(rows[i]), style: Theme.of(c).textTheme.bodySmall)])),
          ),
        ),
      );
}

class _ProjectTasks extends ConsumerStatefulWidget {
  const _ProjectTasks({required this.projectId});
  final int projectId;
  @override
  ConsumerState<_ProjectTasks> createState() => _ProjectTasksState();
}

class _ProjectTasksState extends ConsumerState<_ProjectTasks> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  bool _board = false;
  Future<List<Map<String, dynamic>>> _load() async => _rows(await ref.api.get('tasks', query: {'project_id': widget.projectId, 'per_page': 100}));
  void _reload() => setState(() { _future = _load(); });

  Future<void> _open(Map<String, dynamic> t) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TaskDetail(task: t)));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('List'), icon: Icon(Icons.list_rounded)), ButtonSegment(value: true, label: Text('Board'), icon: Icon(Icons.view_kanban_rounded))],
          selected: {_board},
          onSelectionChanged: (s) => setState(() => _board = s.first),
        ),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          future: _future,
          onRetry: _reload,
          isEmpty: (l) => l.isEmpty,
          builder: (context, tasks) => _board
              ? ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(12), children: [
                  for (final s in _statuses)
                    SizedBox(
                      width: 240,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: GlassCard(
                          padding: const EdgeInsets.all(10),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${_label(s)} (${tasks.where((t) => asStr(t['status']) == s).length})', style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 8),
                            Expanded(
                              child: ListView(children: [
                                for (final t in tasks.where((t) => asStr(t['status']) == s))
                                  Card(child: ListTile(dense: true, title: Text(asStr(t['title'])), subtitle: Text(asStr(t['due_date']).split('T').first), onTap: () => _open(t))),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ])
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: tasks.length,
                  itemBuilder: (c, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.all(12),
                      onTap: () => _open(tasks[i]),
                      child: Row(children: [Expanded(child: Text(asStr(tasks[i]['title']))), StatusChip(_label(asStr(tasks[i]['status'])))]),
                    ),
                  ),
                ),
        ),
      ),
    ]);
  }
}

class _TaskDetail extends ConsumerStatefulWidget {
  const _TaskDetail({required this.task});
  final Map<String, dynamic> task;
  @override
  ConsumerState<_TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends ConsumerState<_TaskDetail> {
  late String _status = _statuses.contains(asStr(widget.task['status'])) ? asStr(widget.task['status']) : asStr(widget.task['status']);
  late Future<List<Map<String, dynamic>>> _comments = _loadComments();
  final _comment = TextEditingController();
  bool _busy = false;
  int get _id => asInt(widget.task['id']);

  Future<List<Map<String, dynamic>>> _loadComments() async => _rows(await ref.api.get('tasks/$_id/comments'));

  Future<void> _setStatus(String s) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.api.put('tasks/$_id', body: {'status': s});
      if (mounted) setState(() => _status = s);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _post() async {
    final t = _comment.text.trim();
    if (t.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.api.post('tasks/$_id/comments', body: {'content': t, 'comment': t});
      _comment.clear();
      if (mounted) setState(() { _comments = _loadComments(); });
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.task;
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: const Text('Task')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          GlassCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asStr(t['title']), style: Theme.of(context).textTheme.titleLarge),
              if (asStr(t['description']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(asStr(t['description']))),
              const SizedBox(height: 8),
              if (asStr(t['due_date']).isNotEmpty) Text('Due ${asStr(t['due_date']).split('T').first}'),
              if (asStr(t['priority']).isNotEmpty) Text('Priority ${asStr(t['priority'])}'),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _statuses.contains(_status) ? _status : null,
                decoration: const InputDecoration(labelText: 'Status'),
                items: [for (final s in _statuses) DropdownMenuItem(value: s, child: Text(_label(s)))],
                onChanged: _busy ? null : (v) => v == null ? null : _setStatus(v),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Text('Comments', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _comments,
            builder: (c, snap) {
              if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
              if (snap.hasError) return Text('${snap.error}');
              final list = snap.data!;
              if (list.isEmpty) return const Text('No comments yet');
              return Column(children: [
                for (final m in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(asStr(asMap(m['user'])['name'] ?? asMap(m['employee'])['name']), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                        Text(asStr(m['content'] ?? m['comment'])),
                      ]),
                    ),
                  ),
              ]);
            },
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: TextField(controller: _comment, decoration: const InputDecoration(hintText: 'Add a comment'))),
            IconButton(icon: const Icon(Icons.send_rounded), onPressed: _busy ? null : _post),
          ]),
        ]),
      ),
    );
  }
}
