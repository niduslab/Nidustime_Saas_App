import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/kit.dart';

const _types = {
  'clock_in': 'Clock in',
  'clock_out': 'Clock out',
  'meal_start': 'Meal start',
  'meal_end': 'Meal end',
};

class PunchRequestScreen extends ConsumerWidget {
  const PunchRequestScreen({super.key});

  Future<bool> _form(BuildContext context, WidgetRef ref, [Map<String, dynamic>? existing]) {
    var type = asStr(existing?['request_type']).isEmpty ? 'clock_in' : asStr(existing!['request_type']);
    String? date = existing == null ? null : asStr(existing['requested_date']).split('T').first;
    String? time = existing == null ? null : asStr(existing['requested_time']).padRight(5).substring(0, 5).trim();
    final reason = TextEditingController(text: asStr(existing?['reason']));
    return showFormSheet(
      context,
      title: existing == null ? 'New Punch Request' : 'Edit Punch Request',
      submitLabel: existing == null ? 'Submit Request' : 'Save Changes',
      fields: (set) => [
        if (existing == null)
          DropdownButtonFormField<String>(
            initialValue: type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Request Type *'),
            items: [for (final e in _types.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => set(() => type = v ?? type),
          ),
        Row(children: [
          Expanded(child: DateField(label: 'Select Date', value: date, onChanged: (v) => set(() => date = v), first: DateTime(2020), last: DateTime.now())),
          const SizedBox(width: 10),
          Expanded(child: TimeField(label: 'Time', value: time, onChanged: (v) => set(() => time = v))),
        ]),
        TextField(controller: reason, maxLength: 255, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason', hintText: 'Please provide a reason for your punch request')),
      ],
      onSubmit: () async {
        if (date == null || time == null || reason.text.trim().isEmpty) {
          throw 'Date, time and reason are required';
        }
        final body = {'requested_date': date, 'requested_time': time, 'reason': reason.text.trim()};
        if (existing == null) {
          await ref.api.post('punch-requests', body: {'request_type': type, ...body});
        } else {
          await ref.api.put('punch-requests/${existing['id']}', body: body);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RequestList(
      title: 'Punch Request',
      path: (id) => 'employee/$id/punch-requests',
      statusParam: 'status',
      onCreate: (c) => _form(c, ref),
      itemBuilder: (context, r, reload) {
        final pending = asStr(r['status']) == 'pending';
        return GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(_types[r['request_type']] ?? asStr(r['request_type']), style: const TextStyle(fontWeight: FontWeight.w600))),
              StatusChip(asStr(r['status'])),
            ]),
            const SizedBox(height: 4),
            Text('${asStr(r['requested_date']).split('T').first} at ${asStr(r['requested_time']).padRight(5).substring(0, 5).trim()}'),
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
                      await ref.api.delete('punch-requests/${r['id']}');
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
