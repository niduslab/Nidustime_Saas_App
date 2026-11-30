import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _date(dynamic v) {
  final d = DateTime.tryParse(asStr(v).split(' ').first.split('T').first);
  return d == null ? asStr(v) : '${_months[d.month - 1]} ${d.day}, ${d.year}';
}

String _timeOnly(dynamic v) {
  final s = asStr(v);
  if (s.isEmpty) return '';
  final m = RegExp(r'(\d{2}):(\d{2})').firstMatch(s.length > 8 ? s.substring(11) : s);
  return m == null ? '' : '${m[1]}:${m[2]}';
}

String _t12(String hhmm) {
  if (hhmm.length < 5) return hhmm;
  final h = int.parse(hhmm.substring(0, 2));
  return '${h % 12 == 0 ? 12 : h % 12}:${hhmm.substring(3, 5)} ${h >= 12 ? 'PM' : 'AM'}';
}

int _mins(String hhmm) => int.parse(hhmm.substring(0, 2)) * 60 + int.parse(hhmm.substring(3, 5));

/// Same rule as the web table: values above 24 are minutes, otherwise hours.
String _duration(dynamic v) {
  if (asStr(v).isEmpty) return '0h 0m';
  final n = asDouble(v);
  final total = n > 24 ? n.round() : (n * 60).round();
  return '${total ~/ 60}h ${total % 60}m';
}

String _slug(dynamic v) {
  if (v == null) return '';
  if (v is Map) return _slug(v['name']);
  return '$v'.toLowerCase().replaceAll(RegExp(r'\s+'), '_');
}

/// Paid / excused leave never touches a wallet.
bool _isPaid(Map<String, dynamic>? type) => type != null && (type['paid'] == true || type['paid'] == 1 || asStr(type['types']) == 'excused_leave');

String _walletTitle(Map<String, dynamic> w) {
  switch (asStr(w['type'])) {
    case 'annual_leave':
      return 'Annual Leave Balance';
    case 'sick_leave':
      return 'Sick Leave Balance';
    case 'comp_time':
      return 'Compensatory Time Balance';
    default:
      return asStr(w['type']).split('_').map((p) => p.isEmpty ? p : '${p[0].toUpperCase()}${p.substring(1)}').join(' ');
  }
}

bool _isMinute(Map<String, dynamic> w) => asStr(w['currency_type']) == 'minute';

String _walletBalance(Map<String, dynamic> w) =>
    _isMinute(w) ? '${(asDouble(w['balance']) / 60 * 10).round() / 10}h' : '${asStr(w['balance'])} units';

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

  Future<List<Map<String, dynamic>>> _fetchWallets() async {
    final id = ref.session.employeeId;
    final d = unwrap(await ref.api.get('time-wallet-balances/employee/$id'));
    return (d is Map ? asList(d['wallets'] ?? d['data']) : asList(d)).map(asMap).toList();
  }

  Future<void> _loadWallets() async {
    try {
      final w = await _fetchWallets();
      if (mounted) setState(() => _wallets = w);
    } catch (_) {
      // Balance chips are informational; the list below still works.
    }
  }

  /// Employee's current shift hours, used to bound optional leave times.
  Future<({String start, String end})?> _shift() async {
    // Login snapshot first (what the web uses); the employees/{id} endpoint
    // returned 404 for employee accounts, so it is only a fallback.
    final s = ref.session;
    if (s.shiftStart != null && s.shiftEnd != null) return (start: s.shiftStart!, end: s.shiftEnd!);
    try {
      final emp = asMap(unwrap(await ref.api.get('employees/${ref.session.employeeId}')));
      final info = asMap(emp['employeeInfo']);
      final shift = asMap(info['current_shift'] ?? emp['current_shift'] ?? asMap(emp['shift']));
      final s = _timeOnly(shift['start_time']), e = _timeOnly(shift['end_time']);
      return s.isEmpty || e.isEmpty ? null : (start: s, end: e);
    } catch (_) {
      return null;
    }
  }

  /// Web rule: wallet whose type matches the leave type (highest balance), else the highest overall.
  int? _autoWallet(Map<String, dynamic>? type, List<Map<String, dynamic>> wallets) {
    if (type == null || _isPaid(type) || wallets.isEmpty) return null;
    final slug = _slug(type['types'] ?? type['type'] ?? type['name']);
    Map<String, dynamic> highest(List<Map<String, dynamic>> l) => l.reduce((a, b) => asDouble(a['balance']) >= asDouble(b['balance']) ? a : b);
    final match = wallets.where((w) => _slug(w['type']) == slug).toList();
    return asInt(highest(match.isNotEmpty ? match : wallets)['id']);
  }

  Future<bool> _form(BuildContext context, [Map<String, dynamic>? existing]) async {
    final edit = existing != null;
    List<Map<String, dynamic>> types = [];
    List<Map<String, dynamic>> wallets = _wallets;
    ({String start, String end})? shift;
    try {
      if (!edit) {
        final d = unwrap(await ref.api.get('leave-types'));
        types = (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
        wallets = await _fetchWallets().catchError((_) => _wallets);
      }
      shift = await _shift();
    } catch (e) {
      if (context.mounted) toast(context, 'Could not load leave types: $e', error: true);
      return false;
    }
    if (!context.mounted) return false;

    int? typeId = edit ? asInt(existing['leave_type_id']) : null;
    int? walletId;
    String? start = edit ? asStr(existing['start_date']).split('T').first : null;
    String? end = edit ? asStr(existing['end_date']).split('T').first : null;
    String? startT = edit && _timeOnly(existing['start_time']).isNotEmpty ? _timeOnly(existing['start_time']) : null;
    String? endT = edit && _timeOnly(existing['end_time']).isNotEmpty ? _timeOnly(existing['end_time']) : null;
    final reason = TextEditingController(text: asStr(existing?['reason']));
    final files = <PlatformFile>[];
    final today = DateTime.tryParse(tenantToday(ref.session)) ?? DateTime.now();
    Map<String, dynamic>? typeOf(int? id) => types.where((t) => asInt(t['id']) == id).firstOrNull;

    String? timeError() {
      if (startT == null || endT == null) return null;
      if (_mins(endT!) <= _mins(startT!)) return 'End time must be after start time';
      if (shift != null && (_mins(startT!) < _mins(shift.start) || _mins(endT!) > _mins(shift.end))) {
        return 'Times must be within your shift hours (${_t12(shift.start)} – ${_t12(shift.end)})';
      }
      return null;
    }

    return showFormSheet(
      context,
      title: edit ? 'Edit Leave Request' : 'New Leave Request',
      submitLabel: edit ? 'Update Request' : 'Submit',
      fields: (set) {
        final type = typeOf(typeId);
        final paid = _isPaid(type);
        final slug = _slug(type?['types'] ?? type?['type'] ?? type?['name']);
        final walletLabel = slug == 'annual_leave' ? 'Choose Annual Leave Balance' : (slug == 'sick_leave' ? 'Choose Sick Leave Balance' : 'Select Wallet');
        final tErr = timeError();
        return [
          if (edit)
            InputDecorator(
              decoration: const InputDecoration(labelText: 'Leave Type'),
              child: Text('${asStr(asMap(existing['leaveType'] ?? existing['leave_type'])['name'])}  (cannot be changed)'),
            )
          else
            DropdownButtonFormField<int>(
              initialValue: typeId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Leave Type', hintText: 'Select Leave Type'),
              items: [for (final t in types) DropdownMenuItem(value: asInt(t['id']), child: Text(asStr(t['name'])))],
              onChanged: (v) => set(() {
                typeId = v;
                walletId = _autoWallet(typeOf(v), wallets);
              }),
            ),
          if (!edit && typeId != null && paid)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFFE8F6EF), borderRadius: BorderRadius.circular(14)),
              child: const Row(children: [
                Icon(Icons.check_circle_rounded, color: Color(0xFF1E9E63), size: 18),
                SizedBox(width: 8),
                Expanded(child: Text('This is a paid leave — no leave balance will be deducted.', style: TextStyle(color: Color(0xFF1E9E63), fontSize: 13))),
              ]),
            ),
          if (!edit && !paid) ...[
            Text(walletLabel, style: const TextStyle(fontWeight: FontWeight.w700)),
            if (wallets.isEmpty)
              const GlassCard(
                padding: EdgeInsets.all(14),
                child: Column(children: [
                  Icon(Icons.account_balance_wallet_outlined, color: Colors.black45),
                  SizedBox(height: 4),
                  Text('No Wallets Available', style: TextStyle(fontWeight: FontWeight.w600)),
                  Text('Contact your administrator to set up wallet balances.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54)),
                ]),
              )
            else
              SizedBox(
                height: 142,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final w in wallets)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => set(() => walletId = asInt(w['id'])),
                        child: Container(
                          width: 118,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: walletId == asInt(w['id']) ? brand.withValues(alpha: 0.10) : const Color(0xFFF6F7FB),
                            border: Border.all(color: walletId == asInt(w['id']) ? brand : const Color(0xFFE3E7F2), width: walletId == asInt(w['id']) ? 1.6 : 1),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                            Column(children: [
                              Text(_walletTitle(w), textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                              Text(_isMinute(w) ? 'Time-based' : 'Credit-based', style: const TextStyle(fontSize: 11, color: Color(0xFF8A91AD))),
                            ]),
                            Text(_walletBalance(w), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                            Icon(walletId == asInt(w['id']) ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 20, color: walletId == asInt(w['id']) ? brand : Colors.black26),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
          ],
          Row(children: [
            Expanded(
              child: DateField(
                label: 'Start Date',
                value: start,
                first: DateTime(2020),
                onChanged: (v) => set(() {
                  start = v;
                  // Like the web: end date follows the start date when empty or earlier.
                  if (end == null || end!.compareTo(v) < 0) end = v;
                }),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: DateField(label: 'End Date', value: end, first: DateTime.tryParse(start ?? '') ?? today, onChanged: (v) => set(() => end = v))),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: TimeField(label: 'Start Time (Optional)', value: startT, onChanged: (v) => set(() => startT = v))),
              const SizedBox(width: 10),
              Expanded(child: TimeField(label: 'End Time (Optional)', value: endT, onChanged: (v) => set(() => endT = v))),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 4),
              child: Text(
                tErr ?? (shift == null ? '' : 'Shift hours: ${_t12(shift.start)} – ${_t12(shift.end)}'),
                style: TextStyle(fontSize: 12, color: tErr != null ? const Color(0xFFD64545) : const Color(0xFF8A91AD)),
              ),
            ),
          ]),
          TextField(
            controller: reason,
            maxLength: 200,
            maxLines: 3,
            onChanged: (_) => set(() {}),
            decoration: const InputDecoration(labelText: 'Reason', hintText: 'Please provide a reason for your leave request'),
          ),
          if (!edit)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Attachments (Optional)', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Row(children: [
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.attach_file_rounded, size: 18),
                  label: const Text('Attach Files'),
                  onPressed: () async {
                    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf']);
                    for (final f in picked) {
                      if ((await f.length() ?? 0) > 2 * 1024 * 1024) {
                        if (context.mounted) toast(context, '${f.name} exceeds the maximum file size of 2MB.', error: true);
                      } else {
                        set(() => files.add(f));
                      }
                    }
                  },
                ),
                const SizedBox(width: 10),
                const Expanded(child: Text('JPG, JPEG, PNG, PDF (max 2MB)', style: TextStyle(fontSize: 11.5, color: Color(0xFF8A91AD)))),
              ]),
              if (files.isNotEmpty)
                Wrap(spacing: 8, children: [
                  for (var i = 0; i < files.length; i++)
                    InputChip(
                      avatar: Icon(files[i].name.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_rounded : Icons.image_rounded, size: 16),
                      label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Text(files[i].name, overflow: TextOverflow.ellipsis)),
                      onDeleted: () => set(() => files.removeAt(i)),
                    ),
                ]),
            ]),
        ];
      },
      onSubmit: () async {
        if (typeId == null) throw 'Select a leave type';
        if (start == null || end == null) throw 'Start and end dates are required';
        if (end!.compareTo(start!) < 0) throw 'End date must be on or after start date';
        if (reason.text.trim().isEmpty) throw 'Reason is required';
        final tErr = timeError();
        if (tErr != null) throw tErr;
        if ((startT == null) != (endT == null)) throw 'Enter both times, or clear both for a full day';

        if (edit) {
          // Web edit sends only dates, times and reason as JSON.
          await ref.api.put('leave-requests/${existing['id']}', body: {
            'start_date': start,
            'end_date': end,
            'reason': reason.text.trim(),
            'start_time': ?startT,
            'end_time': ?endT,
          });
          return;
        }
        final paid = _isPaid(typeOf(typeId));
        final form = FormData.fromMap({
          'leave_type_id': typeId,
          'start_date': start,
          'end_date': end,
          'start_time': ?startT,
          'end_time': ?endT,
          if (!paid && walletId != null) 'wallet_id': walletId,
          'reason': reason.text.trim(),
        });
        for (var i = 0; i < files.length; i++) {
          form.files.add(MapEntry('attachments[$i]', MultipartFile.fromBytes(await files[i].readAsBytes(), filename: files[i].name)));
        }
        await ref.api.post('leave-requests', body: form);
      },
    ).then((ok) {
      if (ok && context.mounted) toast(context, edit ? 'Leave request updated successfully' : 'Leave request created successfully');
      return ok;
    });
  }

  List<Map<String, dynamic>> _attachments(dynamic raw) {
    try {
      final v = raw is String ? jsonDecode(raw) : raw;
      return asList(v).map(asMap).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _details(BuildContext context, Map<String, dynamic> r) {
    final files = _attachments(r['attachments']);
    final type = asMap(r['leaveType'] ?? r['leave_type']);
    return showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(asStr(type['name']).isEmpty ? 'Leave request' : asStr(type['name']), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
              StatusChip(asStr(r['status'])),
            ]),
            const SizedBox(height: 12),
            _kv('Period', '${_date(r['start_date'])} → ${_date(r['end_date'])}'),
            if (_timeOnly(r['start_time']).isNotEmpty) _kv('Time', '${_t12(_timeOnly(r['start_time']))} – ${_t12(_timeOnly(r['end_time']))}'),
            _kv('Duration', _duration(r['duration'])),
            _kv('Submitted', _date(r['created_at'])),
            const SizedBox(height: 8),
            const Text('Reason', style: TextStyle(fontWeight: FontWeight.w700)),
            Text(asStr(r['reason'])),
            if (asStr(r['rejection_reason']).isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Rejected: ${asStr(r['rejection_reason'])}', style: TextStyle(color: statusColor('rejected'))),
            ],
            const SizedBox(height: 12),
            Text('Attachments', style: Theme.of(context).textTheme.titleSmall),
            if (files.isEmpty) const Text('No attachments provided', style: TextStyle(color: Colors.black54)),
            for (var i = 0; i < files.length; i++)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.attach_file_rounded),
                title: Text(asStr(files[i]['name'] ?? 'Attachment ${i + 1}')),
                onTap: () => openRemoteFile(ref, context, 'leave-requests/${r['id']}/attachments/$i/download', asStr(files[i]['name'] ?? 'attachment')),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: Text(k, style: const TextStyle(color: Colors.black54))),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return RequestList(
      title: 'Leave Request',
      path: (id) => 'employees/$id/leave-requests',
      statuses: const ['pending', 'approved', 'rejected'],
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
                        Text(_walletTitle(w), style: const TextStyle(fontSize: 11)),
                        Text(_walletBalance(w), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
              ]),
            ),
      itemBuilder: (context, r, reload) {
        final pending = asStr(r['status']) == 'pending';
        final type = asMap(r['leaveType'] ?? r['leave_type']);
        final nFiles = _attachments(r['attachments']).length;
        return GlassCard(
          onTap: () => _details(context, r),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(asStr(type['name']).isEmpty ? 'Leave' : asStr(type['name']), style: const TextStyle(fontWeight: FontWeight.w700))),
              StatusChip(asStr(r['status'])),
            ]),
            const SizedBox(height: 2),
            Text('${_date(r['start_date'])} → ${_date(r['end_date'])}  ·  ${_duration(r['duration'])}'),
            if (asStr(r['reason']).isNotEmpty) Text(asStr(r['reason']), maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            if (asStr(r['rejection_reason']).isNotEmpty) Text('Rejected: ${asStr(r['rejection_reason'])}', style: TextStyle(color: statusColor('rejected'))),
            Row(children: [
              if (nFiles > 0) ...[const Icon(Icons.attach_file_rounded, size: 14), Text(' $nFiles file${nFiles > 1 ? 's' : ''}   ', style: Theme.of(context).textTheme.labelSmall)],
              Text('Submitted ${_date(r['created_at'])}', style: Theme.of(context).textTheme.labelSmall),
              const Spacer(),
              // Web offers Edit on pending requests only (no cancel/withdraw).
              if (pending)
                TextButton.icon(
                  icon: const Icon(Icons.edit_rounded, size: 16),
                  label: const Text('Edit'),
                  onPressed: () async {
                    if (await _form(context, r)) {
                      await reload();
                      _loadWallets();
                    }
                  },
                ),
            ]),
          ]),
        );
      },
    );
  }
}
