import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

String _money(dynamic v) => asDouble(v).toStringAsFixed(2);

class ExpenseClaimsScreen extends ConsumerStatefulWidget {
  const ExpenseClaimsScreen({super.key});
  @override
  ConsumerState<ExpenseClaimsScreen> createState() => _ExpenseClaimsScreenState();
}

class _ExpenseClaimsScreenState extends ConsumerState<ExpenseClaimsScreen> {
  Map<String, dynamic> _summary = {};
  final _key = GlobalKey();

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    try {
      final d = asMap(unwrap(await ref.api.get('my/expense-claims/summary')));
      if (mounted) setState(() => _summary = d);
    } catch (_) {
      // Header is informational; the list reports its own errors.
    }
  }

  /// Categories endpoint needs accounting.view, which employees may lack:
  /// category stays optional and the picker is hidden when it 403s.
  Future<List<Map<String, dynamic>>> _categories() async {
    try {
      final d = unwrap(await ref.api.get('accounting/categories', query: {'kind': 'expense'}));
      return (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
    } catch (_) {
      return [];
    }
  }

  Future<bool> _form(BuildContext context, [Map<String, dynamic>? existing]) async {
    final cats = await _categories();
    if (!context.mounted) return false;
    final title = TextEditingController(text: asStr(existing?['title']));
    final amount = TextEditingController(text: existing == null ? '' : _money(existing['amount']));
    final vendor = TextEditingController(text: asStr(existing?['vendor_name']));
    final desc = TextEditingController(text: asStr(existing?['description']));
    String? date = existing == null ? tenantToday(ref.session) : asStr(existing['expense_date']).split('T').first;
    int? cat = existing?['category_id'] == null ? null : asInt(existing!['category_id']);
    final files = <PlatformFile>[];
    final today = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();

    return showFormSheet(
      context,
      title: existing == null ? 'New expense claim' : 'Edit claim',
      fields: (set) => [
        TextField(controller: title, maxLength: 255, decoration: const InputDecoration(labelText: 'Title')),
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Amount')),
        // expense_date must be <= today, evaluated in the tenant timezone.
        DateField(label: 'Expense date', value: date, last: today, onChanged: (v) => set(() => date = v)),
        if (cats.isNotEmpty)
          DropdownButtonFormField<int>(
            initialValue: cat,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [for (final c in cats) DropdownMenuItem(value: asInt(c['id']), child: Text(asStr(c['name'])))],
            onChanged: (v) => set(() => cat = v),
          ),
        TextField(controller: vendor, decoration: const InputDecoration(labelText: 'Vendor (optional)')),
        TextField(controller: desc, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
        if (existing == null)
          OutlinedButton.icon(
            icon: const Icon(Icons.attach_file_rounded),
            label: Text(files.isEmpty ? 'Attach receipts (max 10 MB each)' : '${files.length} receipt(s)'),
            onPressed: () async {
              final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp']);
              set(() => files
                ..clear()
                ..addAll(picked));
            },
          ),
      ],
      onSubmit: () async {
        final amt = double.tryParse(amount.text.trim());
        if (title.text.trim().isEmpty || amt == null || amt < 0.01 || date == null) {
          throw 'Title, amount (at least 0.01) and date are required';
        }
        for (final f in files) {
          if ((await f.length() ?? 0) > 10 * 1024 * 1024) throw '${f.name} is larger than 10 MB';
        }
        final body = {
          'title': title.text.trim(),
          'amount': amt,
          'expense_date': date,
          'category_id': ?cat,
          if (vendor.text.trim().isNotEmpty) 'vendor_name': vendor.text.trim(),
          if (desc.text.trim().isNotEmpty) 'description': desc.text.trim(),
        };
        if (existing != null) {
          await ref.api.put('my/expense-claims/${existing['id']}', body: body);
          return;
        }
        final created = asMap(unwrap(await ref.api.post('my/expense-claims', body: body)));
        final id = created['id'];
        // Two-step like the web: claim first, then receipts. A failed upload
        // must not hide that the claim itself was created.
        final failed = <String>[];
        for (final f in files) {
          try {
            await ref.api.post('my/expense-claims/$id/attachments',
                body: FormData.fromMap({'file': MultipartFile.fromBytes(await f.readAsBytes(), filename: f.name)}));
          } catch (_) {
            failed.add(f.name);
          }
        }
        if (failed.isNotEmpty) throw 'Claim created, but these receipts failed: ${failed.join(', ')}. Open the claim to add them again.';
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final taxable = _summary['taxable_policy'] == true;
    return RequestList(
      key: _key,
      title: 'My Expense Claims',
      path: (_) => 'my/expense-claims',
      statuses: const ['Pending', 'Approved', 'Rejected', 'Paid'],
      onCreate: (c) async {
        final ok = await _form(c);
        if (ok) _loadSummary();
        return ok;
      },
      header: (c) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: GlassCard(
          padding: const EdgeInsets.all(12),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Due in next payslip', style: Theme.of(c).textTheme.labelMedium),
              Text(_money(_summary['awaiting_reimbursement']), style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: brand)),
            ]),
            if (taxable) const Text('Taxable', style: TextStyle(fontSize: 12)),
          ]),
        ),
      ),
      itemBuilder: (context, r, reload) {
        final status = asStr(r['status']);
        final editable = status == 'Draft' || status == 'Pending';
        return GlassCard(
          onTap: () => _detail(context, r, reload),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(asStr(r['title']), style: const TextStyle(fontWeight: FontWeight.w600))),
              StatusChip(status),
            ]),
            Text('${_money(r['amount'])} · ${asStr(r['expense_date']).split('T').first}'),
            if (asStr(asMap(r['category'])['name']).isNotEmpty) Text(asStr(asMap(r['category'])['name']), style: Theme.of(context).textTheme.bodySmall),
            if (asMap(r['payrollEntry'] ?? r['payroll_entry']).isNotEmpty) Text('In payslip', style: Theme.of(context).textTheme.labelSmall),
            if (asStr(r['rejection_reason']).isNotEmpty) Text('Rejected: ${asStr(r['rejection_reason'])}', style: TextStyle(color: statusColor('rejected'))),
            if (editable)
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(
                  onPressed: () async {
                    if (await _form(context, r)) {
                      await reload();
                      _loadSummary();
                    }
                  },
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () async {
                    if (!await confirm(context, 'Withdraw this claim? It will be deleted.', action: 'Withdraw')) return;
                    try {
                      await ref.api.delete('my/expense-claims/${r['id']}');
                      await reload();
                      _loadSummary();
                    } catch (e) {
                      if (context.mounted) toast(context, '$e', error: true);
                    }
                  },
                  child: const Text('Withdraw'),
                ),
              ]),
          ]),
        );
      },
    );
  }

  Future<void> _detail(BuildContext context, Map<String, dynamic> claim, Future<void> Function() reload) {
    return showModalBottomSheet(
      useRootNavigator: true, // above the shell nav bar, not under it
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ClaimDetail(claim: claim, onChanged: reload),
    );
  }
}

class _ClaimDetail extends ConsumerStatefulWidget {
  const _ClaimDetail({required this.claim, required this.onChanged});
  final Map<String, dynamic> claim;
  final Future<void> Function() onChanged;
  @override
  ConsumerState<_ClaimDetail> createState() => _ClaimDetailState();
}

class _ClaimDetailState extends ConsumerState<_ClaimDetail> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final d = unwrap(await ref.api.get('my/expense-claims/${widget.claim['id']}/attachments'));
    return (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
  }

  Future<void> _open(Map<String, dynamic> a) async {
    try {
      final bytes = await ref.api.bytes('my/expense-claims/${widget.claim['id']}/attachments/${a['id']}/download');
      // Receipts can hold card data: write to the OS temp dir only, never to
      // shared storage or the gallery.
      final dir = await getTemporaryDirectory();
      final name = asStr(a['original_name']).replaceAll(RegExp(r'[^\w.\-]'), '_');
      final file = File('${dir.path}/${name.isEmpty ? 'receipt' : name}');
      await file.writeAsBytes(bytes);
      await OpenFilex.open(file.path);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.claim;
    final editable = asStr(c['status']) == 'Draft' || asStr(c['status']) == 'Pending';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(asStr(c['title']), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text('${_money(c['amount'])} · ${asStr(c['expense_date']).split('T').first}'),
        if (asStr(c['vendor_name']).isNotEmpty) Text('Vendor: ${asStr(c['vendor_name'])}'),
        if (asStr(c['description']).isNotEmpty) Text(asStr(c['description'])),
        const SizedBox(height: 12),
        Text('Receipts', style: Theme.of(context).textTheme.titleMedium),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
            if (snap.hasError) return Text('${snap.error}');
            final list = snap.data!;
            if (list.isEmpty) return const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No receipts'));
            return Column(children: [
              for (final a in list)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.receipt_rounded),
                  title: Text(asStr(a['original_name'])),
                  onTap: () => _open(a),
                  trailing: editable
                      ? IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            try {
                              await ref.api.delete('my/expense-claims/${c['id']}/attachments/${a['id']}');
                              setState(() { _future = _load(); });
                            } catch (e) {
                              if (context.mounted) toast(context, '$e', error: true);
                            }
                          },
                        )
                      : null,
                ),
            ]);
          },
        ),
        if (editable)
          OutlinedButton.icon(
            icon: const Icon(Icons.add_a_photo_rounded),
            label: const Text('Add receipt'),
            onPressed: () async {
              final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp']);
              for (final f in picked) {
                if ((await f.length() ?? 0) > 10 * 1024 * 1024) {
                  if (context.mounted) toast(context, '${f.name} is larger than 10 MB', error: true);
                  continue;
                }
                try {
                  await ref.api.post('my/expense-claims/${c['id']}/attachments',
                      body: FormData.fromMap({'file': MultipartFile.fromBytes(await f.readAsBytes(), filename: f.name)}));
                } catch (e) {
                  if (context.mounted) toast(context, '$e', error: true);
                }
              }
              setState(() { _future = _load(); });
            },
          ),
      ]),
    );
  }
}
