import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

List<Map<String, dynamic>> _list(dynamic res) {
  final d = unwrap(res);
  return (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
}

/// Create, list, view, download. The backend has no cancel or edit endpoint,
/// so a submitted request cannot be withdrawn from the app.
class DocumentRequestsScreen extends ConsumerStatefulWidget {
  const DocumentRequestsScreen({super.key});
  @override
  ConsumerState<DocumentRequestsScreen> createState() => _DocumentRequestsScreenState();
}

class _DocumentRequestsScreenState extends ConsumerState<DocumentRequestsScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  Future<List<Map<String, dynamic>>> _load() async => _list(await ref.api.get('employee/document-requests'));
  void _reload() => setState(() { _future = _load(); });

  Future<void> _new() async {
    List<Map<String, dynamic>> types;
    try {
      types = _list(await ref.api.get('employee/document-request-types'));
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
      return;
    }
    if (!mounted) return;
    int? typeId;
    final reason = TextEditingController();
    final ok = await showFormSheet(
      context,
      title: 'Request a document',
      fields: (set) {
        final sel = types.where((t) => asInt(t['id']) == typeId).firstOrNull;
        return [
          DropdownButtonFormField<int>(
            initialValue: typeId,
            decoration: const InputDecoration(labelText: 'Document type'),
            items: [for (final t in types) DropdownMenuItem(value: asInt(t['id']), child: Text(asStr(t['name'])))],
            onChanged: (v) => set(() => typeId = v),
          ),
          if (sel != null && asStr(sel['description']).isNotEmpty) Text(asStr(sel['description']), style: Theme.of(context).textTheme.bodySmall),
          TextField(controller: reason, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason (optional)')),
        ];
      },
      onSubmit: () async {
        if (typeId == null) throw 'Please select a document type';
        await ref.api.post('employee/document-requests', body: {
          'document_request_type_id': typeId,
          if (reason.text.trim().isNotEmpty) 'reason': reason.text.trim(),
        });
      },
    );
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'Document Requests',
      action: FloatingActionButton.extended(onPressed: _new, icon: const Icon(Icons.add_rounded), label: const Text('Request')),
      child: AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _reload,
        isEmpty: (l) => l.isEmpty,
        builder: (context, rows) => RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
            itemCount: rows.length,
            itemBuilder: (c, i) {
              final r = rows[i];
              final typeName = asStr(asMap(r['documentType'] ?? r['document_type'])['name']);
              final status = asStr(r['status']);
              final ready = status == 'approved' && asStr(r['generated_at']).isNotEmpty;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(typeName.isEmpty ? 'Document' : typeName, style: const TextStyle(fontWeight: FontWeight.w600))),
                      StatusChip(status),
                    ]),
                    Text('Requested ${asStr(r['created_at']).split('T').first}', style: Theme.of(context).textTheme.bodySmall),
                    if (asStr(r['reason']).isNotEmpty) Text(asStr(r['reason'])),
                    if (status == 'rejected' && asStr(r['review_comments']).isNotEmpty) Text('Rejected: ${asStr(r['review_comments'])}', style: TextStyle(color: statusColor('rejected'))),
                    if (ready)
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonalIcon(
                          icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                          label: const Text('Open'),
                          onPressed: () => openRemoteFile(ref, context, 'employee/document-requests/${r['id']}/download', asStr(r['original_name']).isEmpty ? '${typeName.isEmpty ? 'document' : typeName}.pdf' : asStr(r['original_name'])),
                        ),
                      ),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
