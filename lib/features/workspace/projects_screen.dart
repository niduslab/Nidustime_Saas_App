import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import 'project_channels_tab.dart';
import 'project_files_tab.dart';

const _statuses = ['not_started', 'in_progress', 'on_hold', 'completed'];
const _priorities = ['low', 'medium', 'high', 'urgent'];
// Same fallback the web uses when the tenant has not saved the setting yet.
const _defaultCreatorRoles = ['Super Admin', 'Admin', 'HR', 'Supervisor'];

String _label(String s) => s.isEmpty ? '' : s.split('_').map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');
String _day(dynamic v) => asStr(v).split('T').first.split(' ').first;

Color _prioColor(String p) {
  switch (p) {
    case 'urgent':
      return const Color(0xFFE5484D);
    case 'high':
      return const Color(0xFFF08A24);
    case 'medium':
      return const Color(0xFF2563EB);
    default:
      return const Color(0xFF7A869A);
  }
}

List<Map<String, dynamic>> _rows(dynamic res) {
  var d = unwrap(res);
  // Paginated payloads are {projects|tasks|data: [...]} or {data: {data: [...]}}.
  if (d is Map) {
    final inner = d['projects'] ?? d['tasks'] ?? d['channels'] ?? d['files'] ?? d['members'] ?? d['data'];
    d = inner is Map ? (inner['data'] ?? const []) : inner;
  }
  return asList(d).map(asMap).toList();
}

/// Projects and tasks, same data rules as the web: "Mine" = projects I created,
/// "Shared" = projects I was added to. Project creation follows the tenant's
/// "Who can create projects" setting (Settings > Project & Task Management).
class ProjectsScreen extends ConsumerStatefulWidget {
  const ProjectsScreen({super.key});
  @override
  ConsumerState<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends ConsumerState<ProjectsScreen> {
  int _tab = 0; // 0 all, 1 mine, 2 shared, 3 my tasks
  String _q = '';
  bool _canCreate = false;
  late Future<List<Map<String, dynamic>>> _projects = _loadProjects();
  late Future<List<Map<String, dynamic>>> _tasks = _loadTasks();

  @override
  void initState() {
    super.initState();
    _loadPermission();
  }

  Future<void> _loadPermission() async {
    var allowed = _defaultCreatorRoles;
    try {
      final s = asMap(unwrap(await ref.api.get('tenant-settings/show')));
      final cfg = asMap(s['settings']).isNotEmpty ? asMap(s['settings']) : s;
      final r = cfg['pm_project_creation_roles'];
      if (r is List) allowed = r.map((e) => '$e').toList();
    } catch (_) {/* keep default */}
    final mine = ref.session.roles;
    if (mounted) setState(() => _canCreate = mine.any(allowed.contains));
  }

  Future<List<Map<String, dynamic>>> _loadProjects() async {
    // Created by me (web "My projects") + added to (web "Shared"), de-duplicated.
    final created = <Map<String, dynamic>>[];
    final member = <Map<String, dynamic>>[];
    try {
      created.addAll(_rows(await ref.api.get('projects', query: {'per_page': 100})));
    } catch (_) {}
    try {
      member.addAll(_rows(await ref.api.get('my-projects', query: {'per_page': 100})));
    } catch (_) {
      if (created.isEmpty) rethrow;
    }
    final byId = <int, Map<String, dynamic>>{};
    for (final p in member) {
      byId[asInt(p['id'])] = p;
    }
    for (final p in created) {
      byId[asInt(p['id'])] = {...?byId[asInt(p['id'])], ...p, 'is_owner': true};
    }
    final list = byId.values.toList();
    list.sort((a, b) => asStr(b['updated_at'] ?? b['created_at']).compareTo(asStr(a['updated_at'] ?? a['created_at'])));
    return list;
  }

  Future<List<Map<String, dynamic>>> _loadTasks() async => _rows(await ref.api.get('tasks/my-tasks', query: {'per_page': 100}));

  void _reload() => setState(() {
        _projects = _loadProjects();
        _tasks = _loadTasks();
      });

  Future<void> _create() async {
    final ok = await showModalBottomSheet<bool>(
      useRootNavigator: true, // above the shell nav bar, not under it
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _NewProjectSheet(),
    );
    if (ok == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'My Projects',
      action: _canCreate && _tab != 3
          ? FloatingActionButton.extended(onPressed: _create, backgroundColor: brand, foregroundColor: Colors.white, icon: const Icon(Icons.add_rounded), label: const Text('New project'))
          : null,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('All')),
              ButtonSegment(value: 1, label: Text('Mine')),
              ButtonSegment(value: 2, label: Text('Shared')),
              ButtonSegment(value: 3, label: Text('Tasks')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search_rounded), isDense: true), onChanged: (v) => setState(() => _q = v.toLowerCase())),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            future: _tab == 3 ? _tasks : _projects,
            onRetry: _reload,
            builder: (context, all) {
              var rows = all;
              if (_tab == 1) rows = rows.where((r) => r['is_owner'] == true).toList();
              if (_tab == 2) rows = rows.where((r) => r['is_owner'] != true).toList();
              rows = rows.where((r) => _q.isEmpty || '${r['name']} ${r['title']} ${r['code']}'.toLowerCase().contains(_q)).toList();
              if (rows.isEmpty) {
                return Center(
                  child: Text(_tab == 3 ? 'No tasks assigned to you' : (_canCreate && _tab != 2 ? 'No projects yet. Tap "New project".' : "You haven't been added to any projects yet.")),
                );
              }
              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
                  itemCount: rows.length,
                  itemBuilder: (c, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _tab == 3 ? _taskCard(c, rows[i]) : _projectCard(c, rows[i]),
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
    final pct = total > 0 ? done / total : (asDouble(p['progress']) / 100).clamp(0.0, 1.0).toDouble();
    final members = asList(p['members']).length;
    final prio = asStr(p['priority']);
    final status = asStr(p['status']);
    return GlassCard(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ProjectDetail(project: p, canCreateSub: _canCreate)));
        _reload();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: brand.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.view_kanban_rounded, color: brand, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asStr(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              if (asStr(p['code']).isNotEmpty) Text(asStr(p['code']), style: const TextStyle(fontSize: 11.5, color: kMuted)),
            ]),
          ),
          StatusChip(_label(status)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: LinearProgressIndicator(value: pct, minHeight: 6, borderRadius: BorderRadius.circular(6))),
          const SizedBox(width: 8),
          Text('${(pct * 100).round()}%', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: kInk)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _meta(Icons.task_alt_rounded, '$done/$total tasks'),
          if (members > 0) _meta(Icons.group_outlined, '$members members'),
          if (_day(p['due_date']).isNotEmpty) _meta(Icons.event_rounded, 'Due ${_day(p['due_date'])}'),
          if (prio.isNotEmpty) _meta(Icons.flag_rounded, _label(prio), color: _prioColor(prio)),
          if (p['is_owner'] != true) _meta(Icons.share_outlined, asStr(p['my_role']).isEmpty ? 'Shared' : 'Shared · ${_label(asStr(p['my_role']))}'),
        ]),
      ]),
    );
  }

  Widget _taskCard(BuildContext context, Map<String, dynamic> t) {
    final prio = asStr(t['priority']);
    return GlassCard(
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TaskDetail(task: t)));
        _reload();
      },
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(asStr(t['title']), style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Wrap(spacing: 10, children: [
              if (asStr(asMap(t['project'])['name']).isNotEmpty) _meta(Icons.folder_outlined, asStr(asMap(t['project'])['name'])),
              if (_day(t['due_date']).isNotEmpty) _meta(Icons.event_rounded, 'Due ${_day(t['due_date'])}'),
              if (prio.isNotEmpty) _meta(Icons.flag_rounded, _label(prio), color: _prioColor(prio)),
            ]),
          ]),
        ),
        const SizedBox(width: 8),
        StatusChip(_label(asStr(t['status']))),
      ]),
    );
  }
}

Widget _meta(IconData icon, String text, {Color color = kMuted}) => Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: color),
      const SizedBox(width: 4),
      Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600))),
    ]);

InputDecoration _dec(String label) => InputDecoration(labelText: label, isDense: true);

Future<String?> _pickDate(BuildContext context, String current) async {
  final init = DateTime.tryParse(current) ?? DateTime.now();
  final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(2020), lastDate: DateTime(2100));
  if (d == null) return null;
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _NewProjectSheet extends ConsumerStatefulWidget {
  const _NewProjectSheet();
  @override
  ConsumerState<_NewProjectSheet> createState() => _NewProjectSheetState();
}

class _NewProjectSheetState extends ConsumerState<_NewProjectSheet> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  String _priority = 'medium';
  String _start = '';
  String _due = '';
  bool _busy = false;

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      toast(context, 'Project name is required', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.api.post('projects', body: {
        'name': _name.text.trim(),
        if (_desc.text.trim().isNotEmpty) 'description': _desc.text.trim(),
        'priority': _priority,
        'status': 'not_started',
        if (_start.isNotEmpty) 'start_date': _start,
        if (_due.isNotEmpty) 'due_date': _due,
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('New project', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          TextField(controller: _name, decoration: _dec('Name *'), textCapitalization: TextCapitalization.sentences),
          const SizedBox(height: 12),
          TextField(controller: _desc, decoration: _dec('Description'), minLines: 2, maxLines: 4, textCapitalization: TextCapitalization.sentences),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _priority,
            decoration: _dec('Priority'),
            items: [for (final p in _priorities) DropdownMenuItem(value: p, child: Text(_label(p)))],
            onChanged: (v) => setState(() => _priority = v ?? 'medium'),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () async { final d = await _pickDate(context, _start); if (d != null) setState(() => _start = d); }, icon: const Icon(Icons.event_rounded, size: 16), label: Text(_start.isEmpty ? 'Start date' : _start))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () async { final d = await _pickDate(context, _due); if (d != null) setState(() => _due = d); }, icon: const Icon(Icons.event_available_rounded, size: 16), label: Text(_due.isEmpty ? 'Due date' : _due))),
          ]),
          const SizedBox(height: 16),
          FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Create project')),
        ]),
      ),
    );
  }
}

/// Opens a project's detail screen directly (used by the dashboard's Recent Projects).
Future<void> openProjectDetail(BuildContext context, Map<String, dynamic> project) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ProjectDetail(project: project, canCreateSub: false)));

class _ProjectDetail extends ConsumerStatefulWidget {
  const _ProjectDetail({required this.project, required this.canCreateSub});
  final Map<String, dynamic> project;
  final bool canCreateSub;
  @override
  ConsumerState<_ProjectDetail> createState() => _ProjectDetailState();
}

class _ProjectDetailState extends ConsumerState<_ProjectDetail> {
  late final Future<Map<String, dynamic>> _full = _load();
  int get _id => asInt(widget.project['id']);

  Future<Map<String, dynamic>> _load() async {
    try {
      final d = asMap(unwrap(await ref.api.get('projects/$_id')));
      final p = asMap(d['project']).isNotEmpty ? asMap(d['project']) : d;
      return {...widget.project, ...p};
    } catch (_) {
      return widget.project;
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = asStr(widget.project['name']);
    return GlassBackground(
      child: DefaultTabController(
        length: 5,
        child: Scaffold(
          appBar: AppBar(
            title: Text(name),
            bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [Tab(text: 'Overview'), Tab(text: 'Tasks'), Tab(text: 'Files'), Tab(text: 'Channels'), Tab(text: 'Members')]),
          ),
          body: TabBarView(children: [
            FutureBuilder<Map<String, dynamic>>(
              future: _full,
              builder: (c, snap) => _Overview(project: snap.data ?? widget.project, loading: snap.connectionState != ConnectionState.done),
            ),
            _ProjectTasks(projectId: _id),
            ProjectFilesTab(projectId: _id),
            ProjectChannelsTab(projectId: _id),
            _SimpleList(
              path: 'projects/$_id/members',
              title: (r) {
                final e = asMap(r['employee']);
                final n = asStr(asMap(e['user'])['name']);
                return n.isNotEmpty ? n : asStr(e['name'] ?? r['name']);
              },
              sub: (r) => _label(asStr(r['role'])),
              empty: 'No members',
              icon: Icons.person_outline_rounded,
            ),
          ]),
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.project, required this.loading});
  final Map<String, dynamic> project;
  final bool loading;

  Widget _stat(String label, String value, IconData icon, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(color: c.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Icon(icon, size: 18, color: c),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c)),
            Text(label, style: const TextStyle(fontSize: 10.5, color: kMuted, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tasks = asList(project['tasks']);
    final total = project['tasks_count'] != null ? asInt(project['tasks_count']) : tasks.length;
    final done = project['completed_tasks_count'] != null ? asInt(project['completed_tasks_count']) : tasks.where((t) => asStr(asMap(t)['status']) == 'completed').length;
    final members = asList(project['members']).length;
    final subs = asList(project['sub_projects'] ?? project['subProjects']).length;
    final pct = total > 0 ? done / total : (asDouble(project['progress']) / 100).clamp(0.0, 1.0).toDouble();
    final prio = asStr(project['priority']);
    final mgr = asStr(asMap(asMap(project['project_manager'] ?? project['projectManager'])['user'])['name']);
    final creator = asStr(asMap(asMap(project['creator'])['user'])['name']);
    final desc = asStr(project['description']);

    Widget row(String k, String v) => v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 96, child: Text(k, style: const TextStyle(color: kMuted, fontSize: 12.5, fontWeight: FontWeight.w600))),
              Expanded(child: Text(v, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: kInk))),
            ]),
          );

    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 40), children: [
      if (loading) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
      Row(children: [
        _stat('Total tasks', '$total', Icons.checklist_rounded, const Color(0xFF2563EB)),
        const SizedBox(width: 8),
        _stat('Completed', '$done', Icons.check_circle_outline_rounded, const Color(0xFF2E9E5B)),
        const SizedBox(width: 8),
        _stat('Sub-projects', '$subs', Icons.account_tree_outlined, const Color(0xFF8B5CF6)),
        const SizedBox(width: 8),
        _stat('Members', '$members', Icons.group_outlined, const Color(0xFFF08A24)),
      ]),
      const SizedBox(height: 12),
      GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            StatusChip(_label(asStr(project['status']))),
            const Spacer(),
            Text('${(pct * 100).round()}% complete', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          ]),
          const SizedBox(height: 10),
          LinearProgressIndicator(value: pct, minHeight: 8, borderRadius: BorderRadius.circular(8)),
          const SizedBox(height: 14),
          Text(desc.isEmpty ? 'No description' : desc, style: const TextStyle(height: 1.4)),
          const Divider(height: 24),
          row('Code', asStr(project['code'])),
          row('Client', asStr(project['client_name'])),
          row('Priority', _label(prio)),
          row('Start', _day(project['start_date'])),
          row('Due', _day(project['due_date'])),
          row('Manager', mgr),
          row('Created by', creator),
          row('Department', asStr(asMap(project['department'])['name'])),
        ]),
      ),
    ]);
  }
}

class _SimpleList extends ConsumerStatefulWidget {
  const _SimpleList({required this.path, required this.title, required this.sub, required this.empty, this.icon = Icons.circle_outlined});
  final IconData icon;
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
            child: GlassCard(padding: const EdgeInsets.all(12), child: Row(children: [Icon(widget.icon, size: 18, color: brand), const SizedBox(width: 10), Expanded(child: Text(widget.title(rows[i]), style: const TextStyle(fontWeight: FontWeight.w600))), Text(widget.sub(rows[i]), style: Theme.of(c).textTheme.bodySmall)])),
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
  final Set<int> _expanded = {};
  Future<List<Map<String, dynamic>>> _load() async => _rows(await ref.api.get('tasks', query: {'project_id': widget.projectId, 'per_page': 500}));
  void _reload() => setState(() { _future = _load(); });

  Future<void> _add() async {
    final title = TextEditingController();
    var prio = 'medium';
    var due = '';
    final ok = await showModalBottomSheet<bool>(
      useRootNavigator: true, // above the shell nav bar, not under it
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('New task', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            TextField(controller: title, autofocus: true, decoration: _dec('Title *'), textCapitalization: TextCapitalization.sentences),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: prio,
              decoration: _dec('Priority'),
              items: [for (final p in _priorities) DropdownMenuItem(value: p, child: Text(_label(p)))],
              onChanged: (v) => set(() => prio = v ?? 'medium'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final d = await _pickDate(ctx, due);
                if (d != null) set(() => due = d);
              },
              icon: const Icon(Icons.event_rounded, size: 16),
              label: Text(due.isEmpty ? 'Due date' : due),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () async {
                if (title.text.trim().isEmpty) return;
                try {
                  await ref.api.post('tasks', body: {
                    'project_id': widget.projectId,
                    'title': title.text.trim(),
                    'priority': prio,
                    'status': 'not_started',
                    if (due.isNotEmpty) 'due_date': due,
                  });
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                } catch (e) {
                  if (ctx.mounted) toast(ctx, '$e', error: true);
                }
              },
              child: const Text('Create task'),
            ),
          ]),
        ),
      ),
    );
    if (ok == true) _reload();
  }

  /// Flat API rows -> nested list (tasks, sub-tasks, sub-sub-tasks, ...).
  /// A task whose parent is not in the loaded set is shown as a root.
  Widget _taskTree(List<Map<String, dynamic>> tasks) {
    final ids = {for (final t in tasks) asInt(t['id'])};
    final kids = <int, List<Map<String, dynamic>>>{};
    final roots = <Map<String, dynamic>>[];
    for (final t in tasks) {
      final p = t['parent_task_id'] == null ? 0 : asInt(t['parent_task_id']);
      if (p != 0 && ids.contains(p) && p != asInt(t['id'])) {
        (kids[p] ??= []).add(t);
      } else {
        roots.add(t);
      }
    }
    final rows = <Widget>[];
    void walk(Map<String, dynamic> t, int depth, Set<int> seen) {
      final id = asInt(t['id']);
      if (!seen.add(id)) return; // guard against bad cyclic data
      final children = kids[id] ?? const [];
      final open = _expanded.contains(id);
      rows.add(_TaskRow(
        task: t,
        depth: depth,
        childCount: children.length,
        doneCount: _descDone(id, kids),
        totalCount: _descTotal(id, kids),
        expanded: open,
        onToggle: children.isEmpty ? null : () => setState(() { open ? _expanded.remove(id) : _expanded.add(id); }),
        onTap: () => _open(t),
      ));
      if (open) {
        for (final c in children) { walk(c, depth + 1, {...seen}); }
      }
    }
    for (final r in roots) { walk(r, 0, {}); }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: rows);
  }

  int _descTotal(int id, Map<int, List<Map<String, dynamic>>> kids, [Set<int>? seen]) {
    seen ??= {id};
    var n = 0;
    for (final c in kids[id] ?? const <Map<String, dynamic>>[]) {
      final cid = asInt(c['id']);
      if (!seen.add(cid)) continue;
      n += 1 + _descTotal(cid, kids, seen);
    }
    return n;
  }

  int _descDone(int id, Map<int, List<Map<String, dynamic>>> kids, [Set<int>? seen]) {
    seen ??= {id};
    var n = 0;
    for (final c in kids[id] ?? const <Map<String, dynamic>>[]) {
      final cid = asInt(c['id']);
      if (!seen.add(cid)) continue;
      n += (asStr(c['status']) == 'completed' ? 1 : 0) + _descDone(cid, kids, seen);
    }
    return n;
  }

  Future<void> _open(Map<String, dynamic> t) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TaskDetail(task: t)));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(child: SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('List'), icon: Icon(Icons.list_rounded)), ButtonSegment(value: true, label: Text('Board'), icon: Icon(Icons.view_kanban_rounded))],
          selected: {_board},
          onSelectionChanged: (s) => setState(() => _board = s.first),
        )),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Task')),
        ]),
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
                                  Card(child: ListTile(dense: true, title: Text(asStr(t['title'])), subtitle: Text([if (t['parent_task_id'] != null) '↳ '+asStr(asMap(t['parent_task'])['title']), asStr(t['due_date']).split('T').first].where((e) => e.trim().isNotEmpty).join(' · ')), onTap: () => _open(t))),
                              ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ])
              : _taskTree(tasks),
        ),
      ),
    ]);
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({required this.task, required this.depth, required this.childCount, required this.doneCount, required this.totalCount, required this.expanded, required this.onToggle, required this.onTap});
  final Map<String, dynamic> task;
  final int depth, childCount, doneCount, totalCount;
  final bool expanded;
  final VoidCallback? onToggle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(left: depth * 18.0, bottom: 8),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
        onTap: onTap,
        child: Row(children: [
          SizedBox(
            width: 32,
            child: onToggle == null
                ? (depth > 0 ? Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: theme.hintColor) : null)
                : IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    tooltip: expanded ? 'Collapse' : 'Show sub-tasks',
                    icon: Icon(expanded ? Icons.expand_more_rounded : Icons.chevron_right_rounded),
                    onPressed: onToggle,
                  ),
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(asStr(task['title']), style: TextStyle(fontWeight: depth == 0 ? FontWeight.w600 : FontWeight.w500)),
              if (childCount > 0)
                Text('$doneCount/$totalCount sub-task${totalCount == 1 ? '' : 's'} done', style: theme.textTheme.bodySmall),
            ]),
          ),
          const SizedBox(width: 8),
          StatusChip(_label(asStr(task['status']))),
        ]),
      ),
    );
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
  late Future<List<Map<String, dynamic>>> _subs = _loadSubs();

  Future<List<Map<String, dynamic>>> _loadSubs() async => _rows(await ref.api.get('tasks', query: {'parent_id': _id, 'per_page': 200}));

  Future<void> _addSub() async {
    final c = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New sub-task'),
        content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Sub-task title')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    if (title == null || title.isEmpty) return;
    try {
      await ref.api.post('tasks', body: {
        'project_id': widget.task['project_id'],
        'parent_task_id': _id,
        'title': title,
        'priority': asStr(widget.task['priority']).isEmpty ? 'medium' : asStr(widget.task['priority']),
        'status': 'not_started',
      });
      if (mounted) setState(() { _subs = _loadSubs(); });
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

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
              if (t['parent_task_id'] != null && asStr(asMap(t['parent_task'])['title']).isNotEmpty)
                Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('Sub-task of ${asStr(asMap(t['parent_task'])['title'])}', style: Theme.of(context).textTheme.bodySmall)),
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
          Row(children: [
            Expanded(child: Text('Sub-tasks', style: Theme.of(context).textTheme.titleMedium)),
            TextButton.icon(onPressed: _addSub, icon: const Icon(Icons.add_rounded, size: 18), label: const Text('Add')),
          ]),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _subs,
            builder: (c, snap) {
              if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
              if (snap.hasError) return Text('${snap.error}');
              final list = snap.data!;
              if (list.isEmpty) return const Text('No sub-tasks');
              return Column(children: [
                for (final st in list)
                  _TaskRow(
                    task: st,
                    depth: 0,
                    childCount: 0,
                    doneCount: 0,
                    totalCount: 0,
                    expanded: false,
                    onToggle: null,
                    // Opens the sub-task's own detail, which lists ITS sub-tasks — any depth.
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => _TaskDetail(task: st)));
                      if (mounted) setState(() { _subs = _loadSubs(); });
                    },
                  ),
              ]);
            },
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
