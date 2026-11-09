import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/reminders/note_reminders.dart';
import 'reminder_settings.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart';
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

bool _isTrue(dynamic v) => v == true || v == 1 || v == '1';

/// Frosted note surface: tinted gradient + blur + bright rim, so it reads as glass on the white page.
class _GlassSurface extends StatelessWidget {
  const _GlassSurface({required this.tint, required this.child, this.padding = const EdgeInsets.all(14), this.onTap});
  final Color tint;
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(22);
    final white = tint == Colors.white || tint.toARGB32() == 0xFFFFFFFF;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [BoxShadow(color: (white ? const Color(0xFF1B2559) : tint).withValues(alpha: white ? 0.08 : 0.45), blurRadius: 22, offset: const Offset(0, 8))],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withValues(alpha: 0.92), tint.withValues(alpha: white ? 0.75 : 0.88)],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.2),
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(onTap: onTap, borderRadius: r, child: Padding(padding: padding, child: child)),
            ),
          ),
        ),
      ),
    );
  }
}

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
      final p = (_isTrue(b['pinned']) ? 1 : 0) - (_isTrue(a['pinned']) ? 1 : 0);
      return p != 0 ? p : asStr(b['created_at']).compareTo(asStr(a['created_at']));
    });
    return rows;
  }

  void _reload() => setState(() { _future = _load(); });

  Future<void> _edit([Map<String, dynamic>? note]) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => NoteEditor(note: note)));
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
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, crossAxisSpacing: 12, mainAxisSpacing: 12, childAspectRatio: 0.95),
            itemCount: notes.length,
            itemBuilder: (c, i) => _NoteCard(note: notes[i], onTap: () => _edit(notes[i])),
          ),
        ),
      ),
    );
  }
}

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note, required this.onTap});
  final Map<String, dynamic> note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final items = asList(note['tasks']).map(asMap).toList();
    final pinned = _isTrue(note['pinned']);
    final isList = asStr(note['type']) == 'checklist';
    final done = items.where((t) => _isTrue(t['completed'])).length;
    return _GlassSurface(
      tint: _noteColor(note['color']),
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(asStr(note['title']).isEmpty ? '(untitled)' : asStr(note['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kInk))),
          if (pinned) const Icon(Icons.push_pin_rounded, size: 16, color: kMuted),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: isList
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final t in items.take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(children: [
                        Icon(_isTrue(t['completed']) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 14, color: _isTrue(t['completed']) ? kGreen : kMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(asStr(t['text']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: _isTrue(t['completed']) ? kMuted : kInk, decoration: _isTrue(t['completed']) ? TextDecoration.lineThrough : null)),
                        ),
                      ]),
                    ),
                ])
              : Text(asStr(note['content']), maxLines: 6, overflow: TextOverflow.fade, style: const TextStyle(fontSize: 12.5, color: kInk, height: 1.3)),
        ),
        if (isList && items.isNotEmpty)
          Text('$done/${items.length} done', style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class NoteEditor extends ConsumerStatefulWidget {
  const NoteEditor({super.key, this.note, this.initialType = 'note'});
  final String initialType;
  final Map<String, dynamic>? note;
  @override
  ConsumerState<NoteEditor> createState() => NoteEditorState();
}

class NoteEditorState extends ConsumerState<NoteEditor> {
  late final _title = TextEditingController(text: asStr(widget.note?['title']));
  late final _content = TextEditingController(text: asStr(widget.note?['content']));
  late String _type = (widget.note == null ? widget.initialType : asStr(widget.note?['type'])) == 'checklist' ? 'checklist' : 'note';
  late String _color = _colors.containsKey(asStr(widget.note?['color'])) ? asStr(widget.note!['color']) : 'bg-white';
  late bool _pinned = _isTrue(widget.note?['pinned']);
  late final List<Map<String, dynamic>> _items = asList(widget.note?['tasks']).map(asMap).map((m) => {...m, 'completed': _isTrue(m['completed'])}).toList();
  final _newItem = TextEditingController();
  bool _busy = false;
  DateTime? _remindAt;
  bool _remindDirty = false;

  String? get _noteKey => widget.note?['id'] == null ? null : 'n${widget.note!['id']}';

  @override
  void initState() {
    super.initState();
    final k = _noteKey;
    if (k != null) NoteReminders.get(k).then((d) => mounted ? setState(() => _remindAt = d) : null);
  }

  Future<void> _pickRemind() async {
    final at = await pickReminder(context, initial: _remindAt);
    if (at != null && mounted) setState(() { _remindAt = at; _remindDirty = true; });
  }

  /// Only items the server already has carry a numeric id; new ones are sent without one.
  List<Map<String, dynamic>> _payloadItems() => [
        for (final t in _items)
          {
            if (t['id'] is int || int.tryParse('${t['id']}') != null) 'id': asInt(t['id']),
            'text': asStr(t['text']),
            'completed': _isTrue(t['completed']),
          },
      ];

  void _addItem() {
    final t = _newItem.text.trim();
    if (t.isEmpty) return;
    setState(() => _items.add({'id': 'new-${DateTime.now().microsecondsSinceEpoch}', 'text': t, 'completed': false}));
    _newItem.clear();
  }

  Future<void> _save() async {
    if (_busy) return;
    // A typed but not yet added item still counts.
    if (_type == 'checklist' && _newItem.text.trim().isNotEmpty) _addItem();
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
        if (id == null && _type == 'checklist') 'tasks': _payloadItems(),
      };
      String? key = _noteKey;
      if (id == null) {
        final res = unwrap(await ref.api.post('notes', body: body));
        final m = asMap(res);
        final newId = m['id'] ?? asMap(m['data'])['id'];
        key = newId == null ? 'new-${DateTime.now().microsecondsSinceEpoch}' : 'n$newId';
      } else {
        await ref.api.put('notes/$id', body: body);
        if (_type == 'checklist') await ref.api.request('PATCH', 'note/$id/tasks', body: {'tasks': _payloadItems(), 'sync': true});
      }
      if (_remindDirty && key != null) {
        if (_remindAt == null) {
          await NoteReminders.cancel(key);
        } else {
          final title = _title.text.trim().isEmpty ? 'Note' : _title.text.trim();
          final ok = await NoteReminders.schedule(key: key, title: title, body: _content.text.trim(), at: _remindAt!);
          if (!ok && mounted) toast(context, 'Note saved, but the reminder could not be set. Allow notifications and alarms for the app.', error: true);
        }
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
    final tint = _noteColor(_color);
    return GlassBackground(
      child: Stack(children: [
        // Soft colour wash behind the glass so the note colour is visible and refracts.
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [tint.withValues(alpha: 0.55), Colors.white.withValues(alpha: 0)]),
            ),
          ),
        ),
        Scaffold(
          appBar: AppBar(title: Text(widget.note == null ? 'New note' : 'Edit note'), actions: [
            IconButton(tooltip: 'Reminder alert settings', icon: const Icon(Icons.alarm_rounded), onPressed: () => showReminderSettings(context)),
            IconButton(icon: Icon(_pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined), onPressed: () => setState(() => _pinned = !_pinned)),
            if (widget.note != null) IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
            Padding(
              padding: const EdgeInsets.only(right: 12, left: 4),
              child: FilledButton(onPressed: _busy ? null : _save, style: FilledButton.styleFrom(visualDensity: VisualDensity.compact), child: _busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Save')),
            ),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
            if (widget.note == null) ...[
              SegmentedButton<String>(
                segments: const [ButtonSegment(value: 'note', label: Text('Note'), icon: Icon(Icons.notes_rounded)), ButtonSegment(value: 'checklist', label: Text('Checklist'), icon: Icon(Icons.checklist_rounded))],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 14),
            ],
            _GlassSurface(
              tint: tint,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextField(
                  controller: _title,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: kInk),
                  decoration: const InputDecoration(hintText: 'Title', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 12)),
                ),
                const Divider(height: 1, color: Color(0x1A000000)),
                if (_type == 'note')
                  TextField(
                    controller: _content,
                    minLines: 8,
                    maxLines: 16,
                    decoration: const InputDecoration(hintText: 'Write your note…', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 12)),
                  )
                else ...[
                  const SizedBox(height: 6),
                  for (var i = 0; i < _items.length; i++) _itemRow(i),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      const Icon(Icons.add_rounded, color: kMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _newItem,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _addItem(),
                          decoration: const InputDecoration(hintText: 'Add item', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, isDense: true),
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.add_circle_rounded, color: kBlue), onPressed: _addItem),
                    ]),
                  ),
                ],
              ]),
            ),
            const SizedBox(height: 14),
            _GlassSurface(
              tint: tint,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                leading: Icon(_remindAt == null ? Icons.notifications_none_rounded : Icons.notifications_active_rounded, color: _remindAt == null ? kMuted : brand),
                title: Text(_remindAt == null ? 'Remind me' : reminderLabel(_remindAt!), style: TextStyle(fontWeight: FontWeight.w700, color: _remindAt == null ? kMuted : kInk)),
                subtitle: _remindAt == null ? null : const Text('Notification on this device'),
                trailing: _remindAt == null
                    ? const Icon(Icons.add_rounded, color: kMuted)
                    : IconButton(icon: const Icon(Icons.close_rounded, size: 20, color: kMuted), onPressed: () => setState(() { _remindAt = null; _remindDirty = true; })),
                onTap: _pickRemind,
              ),
            ),
            const SizedBox(height: 18),
            const Text('Colour', style: TextStyle(fontWeight: FontWeight.w700, color: kMuted, fontSize: 12.5)),
            const SizedBox(height: 8),
            Wrap(spacing: 12, children: [
              for (final e in _colors.entries)
                GestureDetector(
                  onTap: () => setState(() => _color = e.key),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: e.value,
                      shape: BoxShape.circle,
                      border: Border.all(color: _color == e.key ? kBlue : const Color(0xFFD9DDEA), width: _color == e.key ? 2.4 : 1),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 8, offset: const Offset(0, 3))],
                    ),
                    child: _color == e.key ? const Icon(Icons.check_rounded, size: 18, color: kBlue) : null,
                  ),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _itemRow(int i) {
    final done = _isTrue(_items[i]['completed']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => setState(() => _items[i]['completed'] = !done),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? kGreen : Colors.white.withValues(alpha: 0.7),
                border: Border.all(color: done ? kGreen : const Color(0xFFB8BDD0), width: 1.6),
              ),
              child: done ? const Icon(Icons.check_rounded, size: 16, color: Colors.white) : null,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(asStr(_items[i]['text']), style: TextStyle(fontSize: 15.5, color: done ? kMuted : kInk, decoration: done ? TextDecoration.lineThrough : null)),
        ),
        IconButton(icon: const Icon(Icons.close_rounded, size: 20, color: kMuted), onPressed: () => setState(() => _items.removeAt(i))),
      ]),
    );
  }
}

/// Opens the note editor (new note of [type], or an existing [note]); true when something was saved.
Future<bool> openNoteEditor(BuildContext context, {String type = 'note', Map<String, dynamic>? note}) async =>
    await Navigator.of(context, rootNavigator: true).push<bool>(MaterialPageRoute(builder: (_) => NoteEditor(note: note, initialType: type))) == true;
