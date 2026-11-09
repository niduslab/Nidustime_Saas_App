import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart' show FormData, MultipartFile;
import 'package:flutter/material.dart';import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/reminders/note_reminders.dart';
import '../../core/ui/loader.dart';
import 'notebook_screen.dart' show NoteEditor;
import 'reminder_settings.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

/// Always-visible floating note button. Drag it anywhere along the screen;
/// tap opens a quick-note sheet (title optional, type and save).
class QuickNoteButton extends ConsumerStatefulWidget {
  const QuickNoteButton({super.key});
  @override
  ConsumerState<QuickNoteButton> createState() => _QuickNoteButtonState();
}

class _QuickNoteButtonState extends ConsumerState<QuickNoteButton> {
  static const _size = 52.0;
  // Remembered for the app session so it stays where the user parked it.
  static Offset? _pos;

  /// Long-press: pop up the last 5 notes right at the button; tap one to open it.
  Future<void> _recentMenu(BuildContext btn) async {
    HapticFeedback.mediumImpact();
    final box = btn.findRenderObject() as RenderBox;
    final overlay = Navigator.of(btn, rootNavigator: true).overlay!.context.findRenderObject() as RenderBox;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
    final position = RelativeRect.fromRect(topLeft & box.size, Offset.zero & overlay.size);
    List<Map<String, dynamic>> notes;
    try {
      notes = await fetchRecentNotes(ref, limit: 5);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
      return;
    }
    if (!mounted) return;
    final chosen = await showMenu<Map<String, dynamic>>(
      context: context,
      position: position,
      color: Colors.white,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
      items: [
        if (notes.isEmpty)
          const PopupMenuItem<Map<String, dynamic>>(enabled: false, child: Text('No notes yet', style: TextStyle(color: kMuted)))
        else
          for (final n in notes)
            PopupMenuItem<Map<String, dynamic>>(
              value: n,
              child: Row(children: [
                Icon(asStr(n['type']) == 'checklist' ? Icons.checklist_rounded : Icons.sticky_note_2_outlined, size: 20, color: brand),
                const SizedBox(width: 10),
                Expanded(child: Text(_noteTitle(n), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, color: kInk))),
              ]),
            ),
      ],
    );
    if (chosen == null || !mounted) return;
    await Navigator.of(context, rootNavigator: true).push<bool>(MaterialPageRoute(builder: (_) => NoteEditor(note: chosen)));
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final maxX = c.maxWidth - _size;
      final maxY = c.maxHeight - _size - MediaQuery.of(context).padding.bottom - 8; // sits right above the tab bar
      final pos = Offset((_pos?.dx ?? maxX - 10).clamp(0.0, maxX), (_pos?.dy ?? maxY).clamp(0.0, maxY));
      return Stack(children: [
        Positioned(
          left: pos.dx,
          top: pos.dy,
          child: GestureDetector(
            onPanUpdate: (d) => setState(() => _pos = Offset((pos.dx + d.delta.dx).clamp(0.0, maxX), (pos.dy + d.delta.dy).clamp(0.0, maxY))),
            onPanEnd: (_) => setState(() {
              // Snap to the nearest side edge.
              final x = pos.dx + _size / 2 < c.maxWidth / 2 ? 8.0 : maxX - 8;
              _pos = Offset(x, pos.dy);
            }),
            child: Semantics(
              button: true,
              label: 'Quick note',
              child: Builder(builder: (btn) => GestureDetector(
                onLongPress: () => _recentMenu(btn),
                child: Pressable(
                onTap: () {
                  HapticFeedback.selectionClick();
                  showQuickNote(context);
                },
                child: Container(
                  width: _size,
                  height: _size,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFE3E7F2)),
                    boxShadow: [BoxShadow(color: const Color(0xFF1B2559).withValues(alpha: 0.18), blurRadius: 16, offset: const Offset(0, 5))],
                  ),
                  child: const Icon(Icons.edit_note_rounded, size: 28, color: brand),
                ),
              ))),
            ),
          ),
        ),
      ]);
    });
  }
}

/// Notes created from the quick-note sheet this session. The list endpoint is
/// cached server-side, so these are merged in to show up instantly.
final List<Map<String, dynamic>> _justSaved = [];

String _noteTitle(Map<String, dynamic> n) {
  final t = asStr(n['title']).trim();
  if (t.isNotEmpty) return t;
  final b = asStr(n['content']).trim();
  return b.isEmpty ? 'Untitled' : b;
}

/// Newest notes first (by id, then created_at); [limit] most recent.
Future<List<Map<String, dynamic>>> fetchRecentNotes(WidgetRef ref, {int limit = 5}) async {
  final d = unwrap(await ref.api.get('notes'));
  final rows = (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
  final seen = rows.map((r) => '${r['id']}').toSet();
  for (final j in _justSaved) {
    if (!seen.contains('${j['id']}')) rows.add(j);
  }
  int idOf(Map<String, dynamic> r) => int.tryParse('${r['id']}') ?? 0;
  rows.sort((a, b) {
    final c = idOf(b).compareTo(idOf(a));
    return c != 0 ? c : asStr(b['created_at']).compareTo(asStr(a['created_at']));
  });
  return rows.take(limit).toList();
}

Future<void> showQuickNote(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x55101533),
      builder: (_) => const _QuickNoteSheet(),
    );

class _QuickNoteSheet extends ConsumerStatefulWidget {
  const _QuickNoteSheet();
  @override
  ConsumerState<_QuickNoteSheet> createState() => _QuickNoteSheetState();
}

class _QuickNoteSheetState extends ConsumerState<_QuickNoteSheet> {
  final _title = TextEditingController();
  final _text = TextEditingController();
  bool _busy = false;
  bool _recent = false;
  DateTime? _remindAt;
  Future<List<Map<String, dynamic>>>? _notes;
  Map<String, DateTime> _reminders = {};

  // Voice note: record, send to the server (Whisper detects Bangla / English /
  // mixed speech on its own), append the text. Works on every phone, unlike the
  // on-device recogniser that many devices do not ship.
  final _recorder = AudioRecorder();
  bool _recording = false;
  bool _transcribing = false;
  String _lang = ''; // '' = detect automatically, otherwise 'en' / 'bn'
  int _seconds = 0;
  Timer? _ticker;
  static const _maxSeconds = 120;

  Future<void> _toggleVoice() async {
    if (_transcribing) return;
    if (_recording) {
      await _finishRecording();
      return;
    }
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) toast(context, 'Allow the microphone to record voice notes', error: true);
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/note_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc, sampleRate: 16000, bitRate: 64000, numChannels: 1), path: path);
    } catch (e) {
      if (mounted) toast(context, 'Could not start the microphone. Check the permission and try again.', error: true);
      return;
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _recording = true;
      _seconds = 0;
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _seconds++);
      if (_seconds >= _maxSeconds) _finishRecording();
    });
  }

  Future<void> _finishRecording() async {
    _ticker?.cancel();
    final secs = _seconds;
    final path = await _recorder.stop();
    if (!mounted) return;
    setState(() {
      _recording = false;
      _transcribing = path != null && secs >= 1;
    });
    if (path == null) return;
    if (secs < 1) {
      _deleteQuietly(path);
      toast(context, 'Too short. Tap the mic, speak, then tap stop.', error: true);
      return;
    }
    try {
      final res = unwrap(await ref.api.upload('notes/transcribe', FormData.fromMap({
        'audio': await MultipartFile.fromFile(path, filename: 'voice.m4a'),
        if (_lang.isNotEmpty) 'language': _lang,
      })));
      final text = asStr(asMap(res)['text']).trim();
      if (!mounted) return;
      if (text.isEmpty) {
        toast(context, 'No speech detected. Try again closer to the microphone.', error: true);
      } else {
        setState(() {
          final b = _text.text.trimRight();
          _text.text = b.isEmpty ? text : '$b $text';
          _text.selection = TextSelection.collapsed(offset: _text.text.length);
        });
      }
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (_) {
      if (mounted) toast(context, 'Voice note failed. Check your connection and try again.', error: true);
    } finally {
      _deleteQuietly(path);
      if (mounted) setState(() => _transcribing = false);
    }
  }

  void _deleteQuietly(String path) {
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  String get _clock => '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _ticker?.cancel();
    _recorder.cancel().whenComplete(_recorder.dispose);
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _loadNotes() async {
    _reminders = await NoteReminders.pending();
    return fetchRecentNotes(ref, limit: 12);
  }

  void _showRecent(bool on) {
    FocusScope.of(context).unfocus();
    setState(() {
      _recent = on;
      if (on) _notes = _loadNotes();
    });
  }

  Future<void> _pickRemind() async {
    final at = await pickReminder(context, initial: _remindAt);
    if (at != null && mounted) setState(() => _remindAt = at);
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_title.text.trim().isEmpty && _text.text.trim().isEmpty) {
      toast(context, 'Write something first', error: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final res = asMap(unwrap(await ref.api.post('notes', body: {
        'title': _title.text.trim(),
        'content': _text.text,
        'color': 'bg-white',
        'pinned': false,
        'type': 'note',
      })));
      final savedId = res['id'] ?? asMap(res['data'])['id'];
      if (savedId != null) {
        _justSaved.add({'id': savedId, 'title': _title.text.trim(), 'content': _text.text, 'type': 'note', 'color': 'bg-white', 'pinned': false, 'created_at': DateTime.now().toIso8601String()});
      }
      var msg = 'Note saved';
      var failed = false;
      final at = _remindAt;
      if (at != null) {
        final id = res['id'] ?? asMap(res['data'])['id'];
        final key = id == null ? 'new-${DateTime.now().microsecondsSinceEpoch}' : 'n$id';
        final title = _title.text.trim().isEmpty ? 'Note' : _title.text.trim();
        final ok = await NoteReminders.schedule(key: key, title: title, body: _text.text.trim(), at: at);
        if (ok) {
          msg = 'Note saved · reminder ${reminderLabel(at)}';
        } else {
          msg = 'Note saved, but the reminder could not be set. Allow notifications and alarms for the app.';
          failed = true;
        }
      }
      if (!mounted) return;
      toast(context, msg, error: failed); // root messenger, survives the sheet closing
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) {
        toast(context, e.message, error: true);
        setState(() => _busy = false);
      }
    } catch (e) {
      if (mounted) {
        toast(context, '$e', error: true);
        setState(() => _busy = false);
      }
    }
  }

  void _openNote(Map<String, dynamic> n) {
    final nav = Navigator.of(context, rootNavigator: true);
    Navigator.pop(context);
    nav.push(MaterialPageRoute<bool>(builder: (_) => NoteEditor(note: n)));
  }

  void _openAll() {
    final router = GoRouter.of(context);
    Navigator.pop(context);
    router.go('/notebook');
  }

  @override
  Widget build(BuildContext context) {
    final kb = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, kb + 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [BoxShadow(color: const Color(0xFF1B2559).withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _tab('New', Icons.edit_note_rounded, !_recent, () => _showRecent(false)),
            const SizedBox(width: 8),
            _tab('Recent', Icons.history_rounded, _recent, () => _showRecent(true)),
            const Spacer(),
            IconButton(visualDensity: VisualDensity.compact, tooltip: 'Reminder alert settings', icon: const Icon(Icons.alarm_rounded, color: kMuted), onPressed: () => showReminderSettings(context)),
            TextButton(onPressed: _openAll, child: const Text('All notes')),
          ]),
          const SizedBox(height: 6),
          if (_recent) _recentList() else ..._form(),
        ]),
      ),
    );
  }

  Widget _tab(String label, IconData icon, bool on, VoidCallback tap) => GestureDetector(
        onTap: tap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(color: on ? brand : const Color(0xFFF1F2F8), borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17, color: on ? Colors.white : kMuted),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Colors.white : kInk)),
          ]),
        ),
      );

  List<Widget> _form() => [
        TextField(
          controller: _title,
          textInputAction: TextInputAction.next,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk),
          decoration: const InputDecoration(hintText: 'Title (optional)', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
        ),
        const Divider(height: 1, color: Color(0x1A000000)),
        TextField(
          controller: _text,
          autofocus: true,
          minLines: 4,
          maxLines: 8,
          decoration: const InputDecoration(hintText: 'Jot it down…', filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none),
        ),
        const SizedBox(height: 6),
        Row(children: [
          GestureDetector(
            onTap: _toggleVoice,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _recording ? const Color(0xFFE5484D) : const Color(0xFFF1F2F8),
                boxShadow: _recording ? [BoxShadow(color: const Color(0xFFE5484D).withValues(alpha: 0.35), blurRadius: 14, spreadRadius: 2)] : null,
              ),
              child: _transcribing
                  ? const Padding(padding: EdgeInsets.all(13), child: CircularProgressIndicator(strokeWidth: 2.4, color: brand))
                  : Icon(_recording ? Icons.stop_rounded : Icons.mic_rounded, color: _recording ? Colors.white : brand, size: 25),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _recording ? 'Recording $_clock · tap to stop' : (_transcribing ? 'Converting to text…' : 'Tap the mic and speak in any language'),
              style: TextStyle(fontSize: 12.5, color: _recording ? const Color(0xFFE5484D) : kMuted, fontWeight: FontWeight.w600),
            ),
          ),
          for (final l in const [('', 'Auto'), ('en', 'EN'), ('bn', 'বাংলা')])
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ChoiceChip(
                label: Text(l.$2, style: const TextStyle(fontSize: 12)),
                selected: _lang == l.$1,
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                onSelected: (_recording || _transcribing) ? null : (_) => setState(() => _lang = l.$1),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          Flexible(
            child: ActionChip(
              avatar: Icon(_remindAt == null ? Icons.notifications_none_rounded : Icons.notifications_active_rounded, size: 18, color: _remindAt == null ? kMuted : brand),
              label: Text(_remindAt == null ? 'Remind me' : reminderLabel(_remindAt!), overflow: TextOverflow.ellipsis),
              onPressed: _pickRemind,
              backgroundColor: const Color(0xFFF1F2F8),
              side: BorderSide.none,
            ),
          ),
          if (_remindAt != null) IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.close_rounded, size: 18, color: kMuted), onPressed: () => setState(() => _remindAt = null)),
          const Spacer(),
          FilledButton.icon(
            onPressed: _busy ? null : _save,
            icon: _busy ? const AppLoaderMini() : const Icon(Icons.check_rounded, size: 18),
            label: const Text('Save'),
          ),
        ]),
      ];

  Widget _recentList() => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _notes,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.symmetric(vertical: 36), child: Center(child: AppLoader()));
            }
            if (snap.hasError) {
              return Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Center(child: Text('${snap.error}', textAlign: TextAlign.center)));
            }
            final rows = snap.data ?? const [];
            if (rows.isEmpty) {
              return const Padding(padding: EdgeInsets.symmetric(vertical: 36), child: Center(child: Text('No notes yet', style: TextStyle(color: kMuted))));
            }
            return ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0x14000000)),
              itemBuilder: (context, i) {
                final n = rows[i];
                final title = asStr(n['title']).trim();
                final body = asStr(n['content']).trim();
                final isList = asStr(n['type']) == 'checklist';
                final rem = _reminders['n${n['id']}'];
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(isList ? Icons.checklist_rounded : Icons.sticky_note_2_outlined, color: brand),
                  title: Text(title.isEmpty ? (body.isEmpty ? 'Untitled' : body) : title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, color: kInk)),
                  subtitle: title.isEmpty || body.isEmpty ? null : Text(body, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: rem == null
                      ? const Icon(Icons.chevron_right_rounded, color: kMuted)
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.notifications_active_rounded, size: 16, color: brand),
                          const SizedBox(width: 4),
                          Text(reminderLabel(rem), style: const TextStyle(fontSize: 11, color: kMuted)),
                        ]),
                  onTap: () => _openNote(n),
                );
              },
            );
          },
        ),
      );
}

/// Tiny inline busy indicator for buttons.
class AppLoaderMini extends StatelessWidget {
  const AppLoaderMini({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white));
}
