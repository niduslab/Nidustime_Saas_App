import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

class WfhScreen extends ConsumerWidget {
  const WfhScreen({super.key});

  Future<bool> _form(BuildContext context, WidgetRef ref) {
    String? start, end;
    var mode = 'remote';
    final reason = TextEditingController();
    final today = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();
    return showFormSheet(
      context,
      title: 'New Work Arrangement Request',
      submitLabel: 'Submit Request',
      fields: (set) => [
        DropdownButtonFormField<String>(
          initialValue: mode,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Work mode *'),
          items: const [DropdownMenuItem(value: 'remote', child: Text('Remote')), DropdownMenuItem(value: 'field', child: Text('Field'))],
          onChanged: (v) => set(() => mode = v ?? mode),
        ),
        Row(children: [
          Expanded(child: DateField(label: 'Start Date', value: start, first: today, onChanged: (v) => set(() => start = v))),
          const SizedBox(width: 10),
          Expanded(child: DateField(label: 'End Date', value: end, first: today, onChanged: (v) => set(() => end = v))),
        ]),
        TextField(controller: reason, maxLength: 1000, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason', hintText: 'Why do you need to work away from the office?')),
      ],
      onSubmit: () async {
        if (start == null || end == null || reason.text.trim().isEmpty) throw 'Dates and reason are required';
        if (end!.compareTo(start!) < 0) throw 'End date must be on or after start date';
        await ref.api.post('work-from-home-requests', body: {
          'employee_id': ref.session.employeeId,
          'start_date': start,
          'end_date': end,
          'work_mode': mode,
          'reason': reason.text.trim(),
        });
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RequestList(
      title: 'Work From Home',
      path: (id) => 'employee/$id/work-from-home-requests',
      statusParam: 'status',
      onCreate: (c) => _form(c, ref),
      itemBuilder: (context, r, reload) {
        final status = asStr(r['status']);
        final cancellable = status == 'pending' || status == 'approved';
        return GlassCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text('${asStr(r['start_date']).split('T').first} → ${asStr(r['end_date']).split('T').first}', style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              StatusChip(status),
            ]),
            Text(asStr(r['work_mode'])),
            if (asStr(r['reason']).isNotEmpty) Text(asStr(r['reason']), style: Theme.of(context).textTheme.bodySmall),
            if (cancellable)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    if (!await confirm(context, 'Cancel this request?', action: 'Cancel request')) return;
                    try {
                      await ref.api.post('work-from-home-requests/${r['id']}/cancel');
                      await reload();
                    } catch (e) {
                      if (context.mounted) toast(context, '$e', error: true);
                    }
                  },
                  child: const Text('Cancel'),
                ),
              ),
          ]),
        );
      },
    );
  }
}
