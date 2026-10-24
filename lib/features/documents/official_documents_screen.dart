import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

List<Map<String, dynamic>> _list(dynamic res) {
  final d = unwrap(res);
  return (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
}

bool _truthy(dynamic v) => v == true || v == 1 || v == '1';

/// Employees can list, view, download and upload (self-uploadable types only).
/// No edit or delete: the server offers none to employees.
class OfficialDocumentsScreen extends ConsumerStatefulWidget {
  const OfficialDocumentsScreen({super.key});
  @override
  ConsumerState<OfficialDocumentsScreen> createState() => _OfficialDocumentsScreenState();
}

class _OfficialDocumentsScreenState extends ConsumerState<OfficialDocumentsScreen> {
  late Future<List<Map<String, dynamic>>> _future = _load();
  Future<List<Map<String, dynamic>>> _load() async => _list(await ref.api.get('employee/documents'));
  void _reload() => setState(() { _future = _load(); });

  Future<void> _upload() async {
    List<Map<String, dynamic>> types;
    try {
      types = _list(await ref.api.get('employee-document-types'));
    } catch (e) {
      if (mounted) toast(context, 'Could not load document types: $e', error: true);
      return;
    }
    // Hide types the server would reject (when the flag is present in the payload).
    types = types.where((t) => !t.containsKey('employee_uploadable') || _truthy(t['employee_uploadable'])).toList();
    if (!mounted) return;
    if (types.isEmpty) {
      toast(context, 'No document types allow self-upload', error: true);
      return;
    }
    int? typeId;
    String? issued, expires;
    PlatformFile? file;
    final title = TextEditingController();
    final desc = TextEditingController();
    final ok = await showFormSheet(
      context,
      title: 'Upload document',
      fields: (set) => [
        DropdownButtonFormField<int>(
          initialValue: typeId,
          decoration: const InputDecoration(labelText: 'Document type'),
          items: [for (final t in types) DropdownMenuItem(value: asInt(t['id']), child: Text(asStr(t['name'])))],
          onChanged: (v) => set(() => typeId = v),
        ),
        TextField(controller: title, maxLength: 255, decoration: const InputDecoration(labelText: 'Title')),
        TextField(controller: desc, decoration: const InputDecoration(labelText: 'Description (optional)')),
        DateField(label: 'Issued on (optional)', value: issued, first: DateTime(2000), onChanged: (v) => set(() => issued = v)),
        DateField(label: 'Expires on (optional)', value: expires, first: DateTime(2000), onChanged: (v) => set(() => expires = v)),
        OutlinedButton.icon(
          icon: const Icon(Icons.attach_file_rounded),
          label: Text(file?.name ?? 'Choose file (max 10 MB)'),
          onPressed: () async {
            final picked = await FilePicker.pickFiles();
            if (picked.isNotEmpty) set(() => file = picked.first);
          },
        ),
      ],
      onSubmit: () async {
        if (typeId == null || title.text.trim().isEmpty || file == null) throw 'Type, title and file are required';
        if ((await file!.length() ?? 0) > 10 * 1024 * 1024) throw 'File is larger than 10 MB';
        await ref.api.post('employee/documents',
            body: FormData.fromMap({
              'employee_document_type_id': typeId,
              'title': title.text.trim(),
              if (desc.text.trim().isNotEmpty) 'description': desc.text.trim(),
              'issued_at': ?issued,
              'expires_at': ?expires,
              'file': MultipartFile.fromBytes(await file!.readAsBytes(), filename: file!.name),
            }));
      },
    );
    if (ok) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final today = tenantToday(ref.session);
    return ScreenFrame(
      title: 'Official Documents',
      action: FloatingActionButton.extended(onPressed: _upload, icon: const Icon(Icons.upload_file_rounded), label: const Text('Upload')),
      child: AsyncBody<List<Map<String, dynamic>>>(
        future: _future,
        onRetry: _reload,
        isEmpty: (l) => l.isEmpty,
        builder: (context, docs) => RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 160),
            itemCount: docs.length,
            itemBuilder: (c, i) {
              final d = docs[i];
              final exp = asStr(d['expires_at']).split('T').first;
              final expired = exp.isNotEmpty && exp.compareTo(today) < 0;
              final name = asStr(d['title']);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600))),
                      StatusChip(asStr(d['status']).isEmpty ? 'approved' : asStr(d['status'])),
                    ]),
                    Text(asStr(asMap(d['documentType'] ?? d['document_type'])['name']), style: Theme.of(context).textTheme.bodySmall),
                    if (exp.isNotEmpty) Text(expired ? 'Expired $exp' : 'Expires $exp', style: TextStyle(fontSize: 12, color: expired ? statusColor('rejected') : null)),
                    if (asStr(d['rejection_reason'] ?? d['review_comments']).isNotEmpty) Text('Rejected: ${asStr(d['rejection_reason'] ?? d['review_comments'])}', style: TextStyle(color: statusColor('rejected'))),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        label: const Text('Open'),
                        onPressed: () => openRemoteFile(ref, context, 'employee/documents/${d['id']}/download', asStr(d['original_name']).isEmpty ? name : asStr(d['original_name'])),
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
