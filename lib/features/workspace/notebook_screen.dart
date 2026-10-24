import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

const _colors = <String, Color>{
  'bg-white': Color(0xFFFFFFFF),
  'bg-yellow-100': Color(0xFFFEF3C7),
  'bg-green-100': Color(0xFFDCFCE7),
  'bg-blue-100': Color(0xFFDBEAFE),
  'bg-pink-100': Color(0xFFFCE7F3),
  'bg-purple-100': Color(0xFFEDE9FE),
};

Color _noteColor(dynamic c) => _colors[asStr(c)] ?? _colors['bg-white']!;

/// Personal notes: scoped to the signed-in user on the server.
class NotebookScreen extends ConsumerStatefulWidget {
  const NotebookScreen({super.key});
  @override
  ConsumerState<NotebookScreen> createState() => _NotebookScreenState();
}

class _NotebookScreenState extends ConsumerState<NotebookScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final d = unwrap(await ref.api.get('notes'));
    final rows = (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
    rows.sort((a, b) {
      final p = (b['pinned'] == true || b['pinned'] == 1 ? 1 : 0) - (a['pinned'] == true || a['pinned'] == 1 ? 1 : 0);
      return p != 0 ? p : asStr(b['created_at']).compareTo(asStr(a['created_at']));
    });
    return rows;
  }

  void _reload() => setState(() { _future = _load(); });

  Future<void> _edit([Map<String, dynamic>? note]) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _NoteEditor(note: note)));
    if (changed == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'My Notebook',
      action: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add_rounded), label: const Text('Note')),
      child: AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _reload,
        isEmpty: (l) => l.isEmpty,
        builder: (context, notes) => RefreshIndicator(
          onRefresh: () async => _reload(),
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 1),
            itemCount: notes.length,
            itemBuilder: (c, i) {
              final n = notes[i];
              final items = asList(n['tasks']).map(asMap).toList();
              final pinned = n['pinned'] == true || n['pinned'] == 1;
              return GestureDetector(
                onTap: () => _edit(n),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: _noteColor(n['color']), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.black12)),
                  child: DefaultTextStyle(
                    style: const TextStyle(color: Colors.black87),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(asStr(n['title']).isEmpty ? '(untitled)' : asStr(n['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                        if (pinned) const Icon(Icons.push_pin_rounded, size: 16),
                      ]),
                      const SizedBox(height: 6),
                      Expanded(
                        child: asStr(n['type']) == 'checklist'
                            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                for (final t in items.take(4))
                                  Text('${t['completed'] == true ? '☑' : '☐'} ${asStr(t['text'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                              ])
                            : Text(asStr(n['content']), maxLines: 6, overflow: TextOverflow.fade, style: const TextStyle(fontSize: 12)),
                      ),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _NoteEditor extends ConsumerStatefulWidget {
  const _NoteEditor({this.note});
  final Map<String, dynamic>? note;
  @override
  ConsumerState<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends ConsumerState<_NoteEditor> {
  late final _title = TextEditingController(text: asStr(widget.note?['title']));
  late final _content = TextEditingController(text: asStr(widget.note?['content']));
  late String _type = asStr(widget.note?['type']) == 'checklist' ? 'checklist' : 'note';
  late String _color = _colors.containsKey(asStr(widget.note?['color'])) ? asStr(widget.note!['color']) : 'bg-white';
  late bool _pinned = widget.note?['pinned'] == true || widget.note?['pinned'] == 1;
  late final List<Map<String, dynamic>> _items = asList(widget.note?['tasks']).map(asMap).toList();
  final _newItem = TextEditingController();
  bool _busy = false;

  Future<void> _save() async {
    if (_busy) return;
    if (_title.text.trim().isEmpty && _content.text.trim().isEmpty && _items.isEmpty) {
      toast(context, 'Write something first', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final id = widget.note?['id'];
      final body = {
        'title': _title.text.trim(),
        'content': _content.text,
        'color': _color,
        'pinned': _pinned,
        if (id == null) 'type': _type,
        if (_type == 'checklist') 'tasks': _items,
      };
      if (id == null) {
        await ref.api.post('notes', body: body);
      } else {
        await ref.api.put('notes/$id', body: body);
        if (_type == 'checklist') await ref.api.request('PATCH', 'note/$id/tasks', body: {'tasks': _items});
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        toast(context, '$e', error: true);
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Delete this note?', action: 'Delete')) return;
    try {
      await ref.api.delete('notes/${widget.note!['id']}');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        appBar: AppBar(title: Text(widget.note == null ? 'New note' : 'Edit note'), actions: [
          IconButton(icon: Icon(_pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined), onPressed: () => setState(() => _pinned = !_pinned)),
          if (widget.note != null) IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
          TextButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ]),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          if (widget.note == null)
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'note', label: Text('Note')), ButtonSegment(value: 'checklist', label: Text('Checklist'))],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
          const SizedBox(height: 12),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Title')),
          const SizedBox(height: 12),
          if (_type == 'note')
            TextField(controller: _content, minLines: 6, maxLines: 14, decoration: const InputDecoration(labelText: 'Content'))
          else ...[
            for (var i = 0; i < _items.length; i++)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _items[i]['completed'] == true,
                title: Text(asStr(_items[i]['text'])),
                secondary: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _items.removeAt(i))),
                onChanged: (v) => setState(() => _items[i]['completed'] = v == true),
              ),
            Row(children: [
              Expanded(child: TextField(controller: _newItem, decoration: const InputDecoration(hintText: 'Add item'))),
              IconButton(
                icon: const Icon(Icons.add_circle_rounded),
                onPressed: () {
                  final t = _newItem.text.trim();
                  if (t.isEmpty) return;
                  setState(() => _items.add({'id': DateTime.now().microsecondsSinceEpoch.toString(), 'text': t, 'completed': false}));
                  _newItem.clear();
                },
              ),
            ]),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 10, children: [
            for (final e in _colors.entries)
              GestureDetector(
                onTap: () => setState(() => _color = e.key),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: e.value,
                  child: _color == e.key ? const Icon(Icons.check_rounded, size: 18, color: Colors.black87) : null,
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}
