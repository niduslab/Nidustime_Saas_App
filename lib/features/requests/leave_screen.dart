import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

class LeaveScreen extends ConsumerStatefulWidget {
  const LeaveScreen({super.key});
  @override
  ConsumerState<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends ConsumerState<LeaveScreen> {
  List<Map<String, dynamic>> _wallets = [];

  @override
  void initState() {
    super.initState();
    _loadWallets();
  }

  Future<void> _loadWallets() async {
    try {
      final id = ref.session.employeeId;
      final res = await ref.api.get('time-wallet-balances/employee/$id');
      final d = unwrap(res);
      final list = d is Map ? asList(d['wallets'] ?? d['data']) : asList(d);
      if (mounted) setState(() => _wallets = list.map(asMap).toList());
    } catch (_) {
      // Balance chips are informational; the list below still works.
    }
  }

  Future<bool> _form(BuildContext context) async {
    List<Map<String, dynamic>> types = [];
    try {
      final res = await ref.api.get('leave-types/active');
      final d = unwrap(res);
      types = (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
    } catch (e) {
      if (context.mounted) toast(context, 'Could not load leave types: $e', error: true);
      return false;
    }
    if (!context.mounted) return false;

    int? typeId;
    String? start, end, startT, endT;
    var fullDay = true;
    final reason = TextEditingController();
    final files = <PlatformFile>[];
    final today = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();

    return showFormSheet(
      context,
      title: 'Apply for leave',
      fields: (set) => [
        DropdownButtonFormField<int>(
          initialValue: typeId,
          decoration: const InputDecoration(labelText: 'Leave type'),
          items: [for (final t in types) DropdownMenuItem(value: asInt(t['id']), child: Text(asStr(t['name'])))],
          onChanged: (v) => set(() => typeId = v),
        ),
        DateField(label: 'From', value: start, first: today, onChanged: (v) => set(() => start = v)),
        DateField(label: 'To', value: end, first: today, onChanged: (v) => set(() => end = v)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Full day'), value: fullDay, onChanged: (v) => set(() => fullDay = v)),
        if (!fullDay)
          Row(children: [
            Expanded(child: TimeField(label: 'Start time', value: startT, onChanged: (v) => set(() => startT = v))),
            const SizedBox(width: 12),
            Expanded(child: TimeField(label: 'End time', value: endT, onChanged: (v) => set(() => endT = v))),
          ]),
        TextField(controller: reason, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason')),
        OutlinedButton.icon(
          icon: const Icon(Icons.attach_file_rounded),
          label: Text(files.isEmpty ? 'Attach files (jpg, png, pdf)' : '${files.length} attached'),
          onPressed: () async {
            final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf']);
            set(() => files
              ..clear()
              ..addAll(picked));
          },
        ),
      ],
      onSubmit: () async {
        if (typeId == null || start == null || end == null || reason.text.trim().isEmpty) {
          throw 'Type, dates and reason are required';
        }
        if (end!.compareTo(start!) < 0) throw 'End date must be on or after start date';
        if (!fullDay && (startT == null || endT == null || endT!.compareTo(startT!) <= 0)) {
          throw 'End time must be after start time';
        }
        final form = FormData.fromMap({
          'leave_type_id': typeId,
          'start_date': start,
          'end_date': end,
          'is_full_day': fullDay ? 1 : 0,
          if (!fullDay) 'start_time': startT,
          if (!fullDay) 'end_time': endT,
          'reason': reason.text.trim(),
        });
        for (final f in files) {
          form.files.add(MapEntry('attachments[]', MultipartFile.fromBytes(await f.readAsBytes(), filename: f.name)));
        }
        await ref.api.post('leave-requests', body: form);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return RequestList(
      title: 'Leave Request',
      path: (id) => 'employees/$id/leave-requests',
      onCreate: (c) async {
        final ok = await _form(c);
        if (ok) _loadWallets();
        return ok;
      },
      header: (c) => _wallets.isEmpty
          ? const SizedBox.shrink()
          : SizedBox(
              height: 64,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                for (final w in _wallets)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, bottom: 8),
                    child: GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      radius: 18,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(asStr(w['type']).replaceAll('_', ' '), style: const TextStyle(fontSize: 11)),
                        Text(asStr(w['balance']), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
              ]),
            ),
      itemBuilder: (context, r, reload) {
        final pending = asStr(r['status']) == 'pending';
        final type = asMap(r['leave_type'] ?? r['leaveType']);
        return GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(asStr(type['name']).isEmpty ? 'Leave' : asStr(type['name']), style: const TextStyle(fontWeight: FontWeight.w600))),
              StatusChip(asStr(r['status'])),
            ]),
            Text('${asStr(r['start_date']).split('T').first} → ${asStr(r['end_date']).split('T').first}'),
            if (asStr(r['reason']).isNotEmpty) Text(asStr(r['reason']), style: Theme.of(context).textTheme.bodySmall),
            if (asStr(r['rejection_reason']).isNotEmpty) Text('Rejected: ${asStr(r['rejection_reason'])}', style: TextStyle(color: statusColor('rejected'))),
            // Backend cancel route is disabled; DELETE only works while pending.
            if (pending)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    if (!await confirm(context, 'Withdraw this leave request?', action: 'Withdraw')) return;
                    try {
                      await ref.api.delete('leave-requests/${r['id']}');
                      await reload();
                      _loadWallets();
                    } catch (e) {
                      if (context.mounted) toast(context, '$e', error: true);
                    }
                  },
                  child: const Text('Withdraw'),
                ),
              ),
          ]),
        );
      },
    );
  }
}
