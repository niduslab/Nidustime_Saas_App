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

    int? typeId, walletId;
    String? start, end, startT, endT;
    final reason = TextEditingController();
    final files = <PlatformFile>[];
    final today = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();

    String walletTitle(Map<String, dynamic> w) {
      final t = asStr(w['type']).split('_').map((p) => p.isEmpty ? p : '${p[0].toUpperCase()}${p.substring(1)}').join(' ');
      return '$t Balance';
    }

    return showFormSheet(
      context,
      title: 'New Leave Request',
      submitLabel: 'Submit Request',
      fields: (set) => [
        DropdownButtonFormField<int>(
          initialValue: typeId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Leave Type', hintText: 'Select Leave Type'),
          items: [for (final t in types) DropdownMenuItem(value: asInt(t['id']), child: Text(asStr(t['name'])))],
          onChanged: (v) => set(() => typeId = v),
        ),
        if (_wallets.isNotEmpty) ...[
          const Text('Select Wallet', style: TextStyle(fontWeight: FontWeight.w700)),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final w in _wallets.take(3))
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => set(() => walletId = walletId == asInt(w['id']) ? null : asInt(w['id'])),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: walletId == asInt(w['id']) ? brand.withValues(alpha: 0.10) : const Color(0xFFF6F7FB),
                        border: Border.all(color: walletId == asInt(w['id']) ? brand : const Color(0xFFE3E7F2), width: walletId == asInt(w['id']) ? 1.6 : 1),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(children: [
                        Text(walletTitle(w), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                        const Text('Time-based', style: TextStyle(fontSize: 11, color: Color(0xFF8A91AD))),
                        const SizedBox(height: 6),
                        Text('${asStr(w['balance'])}h', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        const SizedBox(height: 4),
                        Icon(walletId == asInt(w['id']) ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 20, color: walletId == asInt(w['id']) ? brand : Colors.black38),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ],
        Row(children: [
          Expanded(child: DateField(label: 'Start Date', value: start, first: today, onChanged: (v) => set(() => start = v))),
          const SizedBox(width: 10),
          Expanded(child: DateField(label: 'End Date', value: end, first: today, onChanged: (v) => set(() => end = v))),
        ]),
        Row(children: [
          Expanded(child: TimeField(label: 'Start Time (Optional)', value: startT, onChanged: (v) => set(() => startT = v))),
          const SizedBox(width: 10),
          Expanded(child: TimeField(label: 'End Time (Optional)', value: endT, onChanged: (v) => set(() => endT = v))),
        ]),
        TextField(
          controller: reason,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Reason', hintText: 'Please provide a reason for your leave request'),
        ),
        Row(children: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.attach_file_rounded, size: 18),
            label: Text(files.isEmpty ? 'Attach Files' : '${files.length} attached'),
            onPressed: () async {
              final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf']);
              set(() => files
                ..clear()
                ..addAll(picked));
            },
          ),
          const SizedBox(width: 10),
          const Expanded(child: Text('JPG, JPEG, PNG, PDF (max 2MB)', style: TextStyle(fontSize: 11.5, color: Color(0xFF8A91AD)))),
        ]),
      ],
      onSubmit: () async {
        if (typeId == null || start == null || end == null || reason.text.trim().isEmpty) {
          throw 'Leave type, dates and reason are required';
        }
        if (end!.compareTo(start!) < 0) throw 'End date must be on or after start date';
        // Times are optional, but a partial-day request needs both.
        final partial = startT != null || endT != null;
        if (partial && (startT == null || endT == null || endT!.compareTo(startT!) <= 0)) {
          throw 'Enter both times, with the end after the start (or clear both for a full day)';
        }
        for (final f in files) {
          if ((await f.length() ?? 0) > 2 * 1024 * 1024) throw '${f.name} is larger than 2 MB';
        }
        final form = FormData.fromMap({
          'leave_type_id': typeId,
          'start_date': start,
          'end_date': end,
          'is_full_day': partial ? 0 : 1,
          if (partial) 'start_time': startT,
          if (partial) 'end_time': endT,
          'wallet_id': ?walletId,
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
