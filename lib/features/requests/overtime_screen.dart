import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

const _comp = {'pay': 'Pay', 'time-off': 'Time off', 'comp-time': 'Comp time'};

class OvertimeScreen extends ConsumerWidget {
  const OvertimeScreen({super.key});

  Future<bool> _form(BuildContext context, WidgetRef ref, [Map<String, dynamic>? existing]) {
    String? date = existing == null ? tenantToday(ref.session) : asStr(existing['date']).split('T').first;
    String? start = existing == null ? null : asStr(existing['start_time']).padRight(5).substring(0, 5).trim();
    String? end = existing == null ? null : asStr(existing['end_time']).padRight(5).substring(0, 5).trim();
    var comp = _comp.containsKey(existing?['compensation_type']) ? existing!['compensation_type'] as String : 'pay';
    var voluntary = existing?['voluntary'] == true || existing?['voluntary'] == 1;
    final reason = TextEditingController(text: asStr(existing?['reason']));
    return showFormSheet(
      context,
      title: existing == null ? 'New Overtime Request' : 'Edit Overtime Request',
      submitLabel: existing == null ? 'Submit Request' : 'Save Changes',
      fields: (set) {
        // Live duration so the employee sees what will be requested.
        String duration() {
          if (start == null || end == null) return '--';
          int m(String t) => int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3, 5));
          final d = m(end!) - m(start!);
          return d <= 0 ? 'End must be after start' : fmtMinutes(d);
        }

        return [
          DateField(label: 'Select Date', value: date, first: DateTime(2020), onChanged: (v) => set(() => date = v)),
          Row(children: [
            Expanded(child: TimeField(label: 'Start Time', value: start, onChanged: (v) => set(() => start = v))),
            const SizedBox(width: 10),
            Expanded(child: TimeField(label: 'End Time', value: end, onChanged: (v) => set(() => end = v))),
          ]),
          InputDecorator(
            decoration: const InputDecoration(labelText: 'Duration Display *'),
            child: Text(duration(), style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          DropdownButtonFormField<String>(
            initialValue: comp,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Compensation Type'),
            items: [for (final e in _comp.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => set(() => comp = v ?? comp),
          ),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Voluntary'), value: voluntary, onChanged: (v) => set(() => voluntary = v)),
          TextField(controller: reason, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason', hintText: 'Enter reason for overtime request')),
        ];
      },
      onSubmit: () async {
        if (date == null || start == null || end == null || reason.text.trim().isEmpty) {
          throw 'Date, start, end and reason are required';
        }
        if (end!.compareTo(start!) <= 0) throw 'End time must be after start time';
        final body = {
          'date': date,
          'start_time': start,
          'end_time': end,
          'compensation_type': comp,
          'voluntary': voluntary,
          'reason': reason.text.trim(),
        };
        if (existing == null) {
          // Backend trusts employee_id from the body: always send our own.
          await ref.api.post('overtime-requests', body: {'employee_id': ref.session.employeeId, ...body});
        } else {
          await ref.api.put('overtime-requests/${existing['id']}', body: body);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RequestList(
      title: 'Overtime Request',
      path: (id) => 'employee/$id/overtime-requests',
      onCreate: (c) => _form(c, ref),
      itemBuilder: (context, r, reload) {
        final pending = asStr(r['status']) == 'pending';
        final approved = r['approved_hours_minutes'];
        return GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(asStr(r['date']).split('T').first, style: const TextStyle(fontWeight: FontWeight.w600))),
              StatusChip(asStr(r['status'])),
            ]),
            const SizedBox(height: 4),
            Text('${asStr(r['start_time']).padRight(5).substring(0, 5).trim()} - ${asStr(r['end_time']).padRight(5).substring(0, 5).trim()} · ${_comp[r['compensation_type']] ?? asStr(r['compensation_type'])}'),
            if (approved != null) Text('Approved: ${fmtMinutes(asInt(approved))}'),
            if (asStr(r['reason']).isNotEmpty) Text(asStr(r['reason']), style: Theme.of(context).textTheme.bodySmall),
            if (asStr(r['rejection_reason']).isNotEmpty) Text('Rejected: ${asStr(r['rejection_reason'])}', style: TextStyle(color: statusColor('rejected'))),
            if (pending)
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                TextButton(
                  onPressed: () async {
                    if (await _form(context, ref, r)) await reload();
                  },
                  child: const Text('Edit'),
                ),
                TextButton(
                  onPressed: () async {
                    if (!await confirm(context, 'Delete this request?', action: 'Delete')) return;
                    try {
                      await ref.api.delete('overtime-requests/${r['id']}');
                      await reload();
                    } catch (e) {
                      if (context.mounted) toast(context, '$e', error: true);
                    }
                  },
                  child: const Text('Delete'),
                ),
              ]),
          ]),
        );
      },
    );
  }
}
