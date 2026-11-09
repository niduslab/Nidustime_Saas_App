import '../../core/ui/loader.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

const _maxAttachments = 5;
const _maxFileMb = 10;

const _statuses = [
  ('open', 'Open'),
  ('in_progress', 'In Progress'),
  ('waiting_on_customer', 'Waiting on You'),
  ('resolved', 'Resolved'),
  ('closed', 'Closed'),
];
const _priorities = [('low', 'Low'), ('medium', 'Medium'), ('high', 'High'), ('urgent', 'Urgent')];

const _statusColors = {
  'open': Color(0xFFE09A1A),
  'in_progress': Color(0xFF2563EB),
  'waiting_on_customer': Color(0xFF8B5CF6),
  'resolved': Color(0xFF2E9E5B),
  'closed': Color(0xFF7A869A),
};
const _priorityColors = {
  'low': Color(0xFF7A869A),
  'medium': Color(0xFF2563EB),
  'high': Color(0xFFF08A24),
  'urgent': Color(0xFFE5484D),
};

String _statusLabel(String v) => _statuses.where((s) => s.$1 == v).map((s) => s.$2).firstOrNull ?? v;
String _priorityLabel(String v) => _priorities.where((s) => s.$1 == v).map((s) => s.$2).firstOrNull ?? v;

Widget _pill(String text, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: c, fontSize: 11.5, fontWeight: FontWeight.w700)),
    );

extension _When on WidgetRef {
  /// `created_at` style values are real instants: show them in the employee/tenant timezone.
  String when(dynamic iso, {bool time = false}) {
    final d = DateTime.tryParse(asStr(iso));
    if (d == null) return '';
    final s = session;
    return DateFormat(time ? 'd MMM, h:mm a' : 'd MMM yyyy').format(instantInZone(d, s.employeeTimezone ?? s.tenantTimezone));
  }
}

Future<List<PlatformFile>> _pickInto(BuildContext context, List<PlatformFile> files, void Function(PlatformFile) add) async {
  final picked = await FilePicker.pickFiles();
  for (final f in picked) {
    final size = await f.length() ?? 0;
    if (!context.mounted) return files;
    if (size > _maxFileMb * 1024 * 1024) {
      toast(context, '${f.name} is larger than $_maxFileMb MB.', error: true);
    } else if (files.length < _maxAttachments) {
      add(f);
    }
  }
  return files;
}

Future<FormData> _form(Map<String, dynamic> fields, List<PlatformFile> files) async {
  final form = FormData.fromMap(fields);
  for (var i = 0; i < files.length; i++) {
    form.files.add(MapEntry('attachments[$i]', MultipartFile.fromBytes(await files[i].readAsBytes(), filename: files[i].name)));
  }
  return form;
}

/// "Help & Feedback": raise a request with the support team, follow the
/// conversation, close or reopen. Same data as the web "Help & Support" page.
class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});
  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  String? _status;
  late Future<({List<Map<String, dynamic>> tickets, Map<String, dynamic> stats})> _future = _load();

  Future<({List<Map<String, dynamic>> tickets, Map<String, dynamic> stats})> _load() async {
    final r = await Future.wait([
      ref.api.get('my-support/tickets', query: {'per_page': 50, 'status': ?_status}),
      ref.api.get('my-support/statistics'),
    ]);
    final page = unwrap(r[0]);
    final rows = asList(page is Map ? page['data'] : page).map(asMap).toList();
    return (tickets: rows, stats: asMap(unwrap(r[1])));
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => (tickets: <Map<String, dynamic>>[], stats: <String, dynamic>{}));
  }

  Future<void> _newRequest() async {
    List<Map<String, dynamic>> cats = [];
    try {
      cats = asList(unwrap(await ref.api.get('my-support/categories'))).map(asMap).toList();
    } catch (_) {}
    if (!mounted) return;
    int? catId;
    String priority = 'medium';
    final subject = TextEditingController();
    final desc = TextEditingController();
    final files = <PlatformFile>[];

    final ok = await showFormSheet(
      context,
      title: 'New Request',
      submitLabel: 'Submit Request',
      fields: (set) => [
        TextField(controller: subject, maxLength: 255, decoration: const InputDecoration(labelText: 'Subject *', hintText: 'Short summary of your issue')),
        if (cats.isNotEmpty)
          DropdownButtonFormField<int>(
            initialValue: catId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [for (final c in cats) DropdownMenuItem(value: asInt(c['id']), child: Text(asStr(c['name']), overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => catId = v),
          ),
        DropdownButtonFormField<String>(
          initialValue: priority,
          decoration: const InputDecoration(labelText: 'Priority'),
          items: [for (final p in _priorities) DropdownMenuItem(value: p.$1, child: Text(p.$2))],
          onChanged: (v) => set(() => priority = v ?? 'medium'),
        ),
        TextField(controller: desc, minLines: 4, maxLines: 8, decoration: const InputDecoration(labelText: 'Description *', hintText: 'What happened, and what did you expect instead?', alignLabelWithHint: true)),
        _AttachRow(files: files, set: set),
      ],
      onSubmit: () async {
        if (subject.text.trim().isEmpty || desc.text.trim().isEmpty) throw 'Please provide a subject and a description';
        await ref.api.post('my-support/tickets', body: await _form({
          'subject': subject.text.trim(),
          'description': desc.text.trim(),
          'priority': priority,
          'support_category_id': ?catId,
        }, files));
      },
    );
    if (ok && mounted) {
      toast(context, 'Support request submitted');
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'Help & Feedback',
      action: FloatingActionButton.extended(
        onPressed: _newRequest,
        backgroundColor: const Color(0xFF6D5DF6),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Request', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      child: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 160), children: [
          const Text('Ask a question, report a problem or share feedback. Track replies from your support team here.', style: TextStyle(color: kMuted, fontSize: 13, height: 1.3)),
          const SizedBox(height: 12),
          FutureBuilder(
            future: _future,
            builder: (context, snap) {
              final stats = snap.data?.stats ?? const <String, dynamic>{};
              Widget stat(IconData i, String l, dynamic v, Color c) => Expanded(
                    child: GlassPanel(
                      radius: 14,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      child: Column(children: [
                        Icon(i, size: 18, color: c),
                        const SizedBox(height: 4),
                        Text('${asInt(v)}', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: c)),
                        Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: kMuted, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  );
              return Row(children: [
                stat(Icons.inbox_rounded, 'Total', stats['total'], const Color(0xFF6B7391)),
                const SizedBox(width: 8),
                stat(Icons.schedule_rounded, 'Open', stats['unresolved'], const Color(0xFFF08A24)),
                const SizedBox(width: 8),
                stat(Icons.check_circle_rounded, 'Resolved', stats['resolved'], const Color(0xFF2E9E5B)),
                const SizedBox(width: 8),
                stat(Icons.mark_chat_unread_rounded, 'Replies', stats['unread'], const Color(0xFF2563EB)),
              ]);
            },
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final s in <(String?, String)>[(null, 'All'), ..._statuses])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(s.$2),
                    selected: _status == s.$1,
                    onSelected: (_) {
                      setState(() => _status = s.$1);
                      _reload();
                    },
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          FutureBuilder(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: AppLoader()));
              }
              if (snap.hasError) {
                return GlassPanelRetry(message: '${snap.error}', onRetry: _reload);
              }
              final rows = snap.data!.tickets;
              if (rows.isEmpty) {
                return GlassPanel(
                  padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
                  child: const Column(children: [
                    Icon(Icons.support_agent_rounded, size: 44, color: Color(0xFFB8BDD0)),
                    SizedBox(height: 10),
                    Text('No requests yet', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    SizedBox(height: 4),
                    Text('Tap "New Request" to contact the support team.', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 13)),
                  ]),
                );
              }
              return Column(children: [
                for (var i = 0; i < rows.length; i++)
                  FadeSlideIn(index: i.clamp(0, 6), child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _card(rows[i]))),
              ]);
            },
          ),
        ]),
      ),
    );
  }

  Widget _card(Map<String, dynamic> t) {
    final status = asStr(t['status']);
    final prio = asStr(t['priority']);
    final unread = asInt(t['unread_for_reporter']);
    return Pressable(
      onTap: () async {
        final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _TicketScreen(id: asInt(t['id']))));
        if (changed == true || unread > 0) _reload();
      },
      child: GlassPanel(
        radius: 16,
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(asStr(t['subject']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kInk))),
            if (unread > 0)
              Container(
                margin: const EdgeInsets.only(left: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: kBlue, borderRadius: BorderRadius.circular(20)),
                child: Text('$unread new', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
          ]),
          const SizedBox(height: 2),
          Text('${asStr(t['ticket_number'])}${asStr(asMap(t['category'])['name']).isEmpty ? '' : ' · ${asStr(asMap(t['category'])['name'])}'}', style: const TextStyle(fontSize: 12, color: kMuted)),
          const SizedBox(height: 8),
          Row(children: [
            _pill(_statusLabel(status), _statusColors[status] ?? kMuted),
            const SizedBox(width: 6),
            _pill(_priorityLabel(prio), _priorityColors[prio] ?? kMuted),
            const Spacer(),
            Text(ref.when(t['last_reply_at'] ?? t['created_at']), style: const TextStyle(fontSize: 11.5, color: kMuted)),
          ]),
        ]),
      ),
    );
  }
}

class GlassPanelRetry extends StatelessWidget {
  const GlassPanelRetry({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => GlassPanel(
        child: Column(children: [
          const Icon(Icons.cloud_off_rounded, size: 34),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
        ]),
      );
}

/// "Attach files" button + chips, shared by the new-request form and the reply box.
class _AttachRow extends StatelessWidget {
  const _AttachRow({required this.files, required this.set});
  final List<PlatformFile> files;
  final StateSetter set;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        FilledButton.tonalIcon(
          icon: const Icon(Icons.attach_file_rounded, size: 18),
          label: const Text('Attach files'),
          onPressed: files.length >= _maxAttachments ? null : () => _pickInto(context, files, (f) => set(() => files.add(f))),
        ),
        const SizedBox(width: 10),
        const Expanded(child: Text('Up to 5 files, 10 MB each', style: TextStyle(fontSize: 11.5, color: kMuted))),
      ]),
      if (files.isNotEmpty)
        Wrap(spacing: 8, children: [
          for (var i = 0; i < files.length; i++)
            InputChip(
              avatar: const Icon(Icons.insert_drive_file_rounded, size: 16),
              label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Text(files[i].name, overflow: TextOverflow.ellipsis)),
              onDeleted: () => set(() => files.removeAt(i)),
            ),
        ]),
    ]);
  }
}

/// One ticket: conversation thread, reply, close / reopen.
class _TicketScreen extends ConsumerStatefulWidget {
  const _TicketScreen({required this.id});
  final int id;
  @override
  ConsumerState<_TicketScreen> createState() => _TicketScreenState();
}

class _TicketScreenState extends ConsumerState<_TicketScreen> {
  late Future<Map<String, dynamic>> _future = _load();
  final _msg = TextEditingController();
  final _files = <PlatformFile>[];
  final _scroll = ScrollController();
  bool _busy = false;
  bool _changed = false;

  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('my-support/tickets/${widget.id}')));

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => <String, dynamic>{});
    if (mounted && _scroll.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      });
    }
  }

  @override
  void dispose() {
    _msg.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() fn, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await fn();
      _changed = true;
      if (mounted) toast(context, done);
      await _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final text = _msg.text.trim();
    if (text.isEmpty) {
      toast(context, 'Write a message first', error: true);
      return;
    }
    await _act(() async {
      await ref.api.post('my-support/tickets/${widget.id}/replies', body: await _form({'message': text}, _files));
      _msg.clear();
      _files.clear();
    }, 'Reply sent');
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) toast(context, 'Cannot open this attachment', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF4F5FC),
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          title: const Text('Request', style: TextStyle(fontWeight: FontWeight.w800)),
          leading: BackButton(onPressed: () => Navigator.of(context).pop(_changed)),
        ),
        body: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: AppLoader());
            if (snap.hasError) return Center(child: GlassPanelRetry(message: '${snap.error}', onRetry: _reload));
            final t = snap.data!;
            final status = asStr(t['status']);
            final closed = status == 'closed';
            final replies = asList(t['replies']).map(asMap).toList();
            final firstAttach = asList(t['attachments']).map(asMap).where((a) => a['support_ticket_reply_id'] == null).toList();

            return Column(children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                color: Colors.white,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(asStr(t['subject']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kInk)),
                  const SizedBox(height: 2),
                  Text('${asStr(t['ticket_number'])} · Opened ${ref.when(t['created_at'])}${asStr(asMap(t['category'])['name']).isEmpty ? '' : ' · ${asStr(asMap(t['category'])['name'])}'}', style: const TextStyle(fontSize: 12, color: kMuted)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, children: [
                    _pill(_statusLabel(status), _statusColors[status] ?? kMuted),
                    _pill(_priorityLabel(asStr(t['priority'])), _priorityColors[asStr(t['priority'])] ?? kMuted),
                  ]),
                ]),
              ),
              Expanded(
                child: ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [
                  _bubble(own: true, name: asStr(asMap(t['user'])['name']).isEmpty ? 'You' : asStr(asMap(t['user'])['name']), when: ref.when(t['created_at'], time: true), text: asStr(t['description']), attachments: firstAttach),
                  for (final r in replies)
                    if (r['is_system'] == true || r['is_system'] == 1)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(20)),
                            child: Text('${asStr(r['message'])} · ${ref.when(r['created_at'], time: true)}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: kMuted)),
                          ),
                        ),
                      )
                    else
                      _bubble(
                        own: asStr(r['author_type']) == 'reporter',
                        name: asStr(asMap(r['user'])['name']).isEmpty ? (asStr(r['author_type']) == 'super_admin' ? 'NidusTime Support' : 'Support') : asStr(asMap(r['user'])['name']),
                        tag: asStr(r['author_type']) == 'reporter' ? null : (asStr(r['author_type']) == 'super_admin' ? 'NidusTime Support' : 'Support'),
                        when: ref.when(r['created_at'], time: true),
                        text: asStr(r['message']),
                        attachments: asList(r['attachments']).map(asMap).toList(),
                      ),
                ]),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 10),
                decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, -3))]),
                child: closed
                    ? Row(children: [
                        const Expanded(child: Text('This request is closed. Reopen it to continue the conversation.', style: TextStyle(color: kMuted, fontSize: 13))),
                        const SizedBox(width: 10),
                        OutlinedButton(onPressed: _busy ? null : () => _act(() => ref.api.post('my-support/tickets/${widget.id}/reopen'), 'Request reopened'), child: const Text('Reopen')),
                      ])
                    : StatefulBuilder(builder: (context, set) {
                        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          if (_files.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Wrap(spacing: 8, children: [
                                for (var i = 0; i < _files.length; i++)
                                  InputChip(
                                    avatar: const Icon(Icons.insert_drive_file_rounded, size: 16),
                                    label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 130), child: Text(_files[i].name, overflow: TextOverflow.ellipsis)),
                                    onDeleted: () => set(() => _files.removeAt(i)),
                                  ),
                              ]),
                            ),
                          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                            IconButton(
                              tooltip: 'Attach',
                              onPressed: _files.length >= _maxAttachments ? null : () => _pickInto(context, _files, (f) => set(() => _files.add(f))),
                              icon: const Icon(Icons.attach_file_rounded),
                            ),
                            Expanded(child: TextField(controller: _msg, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'Add more details or answer the team...', contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12)))),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              onPressed: _busy ? null : _send,
                              icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded),
                            ),
                          ]),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy ? null : () => _act(() => ref.api.post('my-support/tickets/${widget.id}/close', body: {}), 'Request closed'),
                              child: Text(status == 'resolved' ? 'Close request' : 'Mark as closed'),
                            ),
                          ),
                        ]);
                      }),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _bubble({required bool own, required String name, required String when, required String text, List<Map<String, dynamic>> attachments = const [], String? tag}) {
    final bg = own ? null : Colors.white;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: own ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
          child: Column(crossAxisAlignment: own ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 3, left: 4, right: 4),
              child: Text('$name${tag == null ? '' : ' · $tag'} · $when', style: const TextStyle(fontSize: 11, color: kMuted, fontWeight: FontWeight.w600)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: bg,
                gradient: own ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF8B7CFF)]) : null,
                border: own ? null : Border.all(color: kTileBorder),
                borderRadius: BorderRadius.only(topLeft: const Radius.circular(16), topRight: const Radius.circular(16), bottomLeft: Radius.circular(own ? 16 : 4), bottomRight: Radius.circular(own ? 4 : 16)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SelectableText(text, style: TextStyle(color: own ? Colors.white : kInk, fontSize: 14, height: 1.35)),
                for (final a in attachments)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Pressable(
                      onTap: asStr(a['url']).isEmpty ? null : () => _open(asStr(a['url'])),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: own ? 0.9 : 1), border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(10)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.attach_file_rounded, size: 15, color: kMuted),
                          const SizedBox(width: 4),
                          Flexible(child: Text(asStr(a['original_name']), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kInk))),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
