import '../../core/ui/loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/json.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _weekdays = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

const _green = Color(0xFF2E9E5B);
const _amber = Color(0xFFE09A1A);
const _red = Color(0xFFE5484D);
const _orange = Color(0xFFF08A24);
const _blue = Color(0xFF2563EB);
const _purple = Color(0xFF6D5DF6);
const _grey = Color(0xFF7A869A);

/// Label + colour for an attendance / day status.
(String, Color) dayStatusStyle(String status) {
  switch (status) {
    case 'present':
    case 'early':
      return ('Present', _green);
    case 'paid_leave':
      return ('Paid Leave', _green);
    case 'late':
      return ('Late', _amber);
    case 'half_day':
      return ('Half Day', _amber);
    case 'on_leave':
      return ('On Leave', _amber);
    case 'absent':
      return ('Absent', _red);
    case 'holiday':
      return ('Holiday', _orange);
    default:
      return (status.isEmpty ? '' : status[0].toUpperCase() + status.substring(1).replaceAll('_', ' '), _grey);
  }
}

Color _requestColor(String s) => switch (s) {
      'approved' => _green,
      'rejected' || 'disapproved' => _red,
      'pending' => _amber,
      _ => _grey,
    };

String _cap(String s) => s.isEmpty ? '' : s[0].toUpperCase() + s.substring(1).replaceAll('_', ' ');

String _mins(dynamic v) {
  final m = asInt(v);
  if (m <= 0) return '';
  return m >= 60 ? '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m' : '${m}m';
}

/// Opens the full record of one day as a bottom sheet above the floating nav bar.
Future<void> showDaySheet(BuildContext context, String dateKey, bool isToday) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => DaySheet(dateKey: dateKey, isToday: isToday),
  );
}

/// Full record of one day: punches, meal and breaks, leave, requests,
/// meetings, notices and events, holidays and deadlines. Loaded from
/// `dashboard/employee-day`.
class DaySheet extends ConsumerStatefulWidget {
  const DaySheet({super.key, required this.dateKey, required this.isToday});
  final String dateKey;
  final bool isToday;
  @override
  ConsumerState<DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends ConsumerState<DaySheet> {
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async => asMap(unwrap(await ref.api.get('dashboard/employee-day', query: {'date': widget.dateKey})));

  /// Attendance and break times are tenant wall clock, shown as stored.
  DateTime? _t(dynamic wall) => tenantWall(asStr(wall));

  String _hm(dynamic wall) {
    final d = _t(wall);
    return d == null ? '—' : hm12(d);
  }

  @override
  Widget build(BuildContext context) {
    final d = DateTime.parse(widget.dateKey);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (context, snap) {
            final data = snap.data;
            return Column(mainAxisSize: MainAxisSize.min, children: [
              _header(d, data),
              Flexible(
                child: snap.connectionState != ConnectionState.done
                    ? const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: Center(child: AppLoader()))
                    : snap.hasError
                        ? Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.cloud_off_rounded, size: 36),
                              const SizedBox(height: 8),
                              Text('${snap.error}', textAlign: TextAlign.center),
                              const SizedBox(height: 10),
                              FilledButton(onPressed: () => setState(() => _future = _load()), child: const Text('Retry')),
                            ]),
                          )
                        : _content(data!),
              ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _header(DateTime d, Map<String, dynamic>? data) {
    final status = asStr(data?['status']);
    final (label, color) = dayStatusStyle(status);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(children: [
        Container(
          width: 58,
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(gradient: const LinearGradient(colors: [_purple, Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Text(_months[d.month - 1].substring(0, 3).toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
            Text('${d.day}', style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800, height: 1.05)),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_weekdays[d.weekday % 7], style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kInk)),
            Text('${d.day} ${_months[d.month - 1]} ${d.year}${widget.isToday ? ' · Today' : ''}', style: const TextStyle(color: kMuted, fontWeight: FontWeight.w500)),
          ]),
        ),
        if (label.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
            child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ),
      ]),
    );
  }

  Widget _content(Map<String, dynamic> d) {
    final att = asMap(d['attendance']);
    final holidays = asList(d['holidays']).map(asMap).toList();
    final leaves = asList(d['leaves']).map(asMap).toList();
    final wfh = asList(d['work_from_home']).map(asMap).toList();
    final punches = asList(d['punch_requests']).map(asMap).toList();
    final overtime = asList(d['overtime_requests']).map(asMap).toList();
    final meetings = asList(d['meetings']).map(asMap).toList();
    final notices = asList(d['notices']).map(asMap).toList();
    final tasks = asList(d['tasks_due']).map(asMap).toList();
    final projects = asList(d['projects_due']).map(asMap).toList();
    final isHoliday = d['is_holiday'] == true;
    final isOff = d['day_type'] == 'off';
    final anything = att.isNotEmpty || holidays.isNotEmpty || leaves.isNotEmpty || wfh.isNotEmpty || punches.isNotEmpty || overtime.isNotEmpty || meetings.isNotEmpty || notices.isNotEmpty || tasks.isNotEmpty || projects.isNotEmpty;

    final children = <Widget>[
      for (final h in holidays) _banner(Icons.celebration_rounded, _orange, asStr(h['name']), asStr(h['description']).isEmpty ? 'Public holiday' : asStr(h['description'])),
      if (isHoliday && holidays.isEmpty) _banner(Icons.celebration_rounded, _orange, 'Holiday', 'Non-working day'),
      if (isOff && !isHoliday) _banner(Icons.weekend_rounded, _grey, 'Weekly off day', att.isNotEmpty ? 'You worked on this day' : 'No work scheduled'),
      if (att.isNotEmpty) _attendanceCard(att),
      if (att.isEmpty && !isHoliday && !isOff && widget.dateKey.compareTo(tenantToday(ref.session)) <= 0) _banner(Icons.fingerprint_rounded, _grey, 'No punches recorded', 'No clock in or out was recorded for this day'),
      if (leaves.isNotEmpty)
        _card(Icons.beach_access_rounded, _amber, 'Leave', [
          for (final l in leaves)
            _line(
              title: asStr(l['type']).isEmpty ? 'Leave' : asStr(l['type']),
              sub: [
                asStr(l['start_date']) == asStr(l['end_date']) ? '1 day' : '${_short(l['start_date'])} – ${_short(l['end_date'])}',
                if (_mins(l['duration_minutes']).isNotEmpty) _mins(l['duration_minutes']),
              ].join(' · '),
              note: asStr(l['reason']),
              chip: _cap(asStr(l['status'])),
              chipColor: _requestColor(asStr(l['status'])),
            ),
        ]),
      if (wfh.isNotEmpty)
        _card(Icons.home_work_rounded, _blue, 'Work arrangement', [
          for (final w in wfh) _line(title: _cap(asStr(w['mode']).isEmpty ? 'Work from home' : asStr(w['mode'])), sub: '', note: asStr(w['reason']), chip: _cap(asStr(w['status'])), chipColor: _requestColor(asStr(w['status']))),
        ]),
      if (punches.isNotEmpty)
        _card(Icons.touch_app_rounded, _purple, 'Punch requests', [
          for (final p in punches) _line(title: '${_cap(asStr(p['type']))} · ${_clock(p['time'])}', sub: '', note: asStr(p['reason']), chip: _cap(asStr(p['status'])), chipColor: _requestColor(asStr(p['status']))),
        ]),
      if (overtime.isNotEmpty)
        _card(Icons.more_time_rounded, _orange, 'Overtime', [
          for (final o in overtime)
            _line(
              title: '${_clock(o['start_time'])} – ${_clock(o['end_time'])}',
              sub: [if (_mins(o['minutes']).isNotEmpty) 'Requested ${_mins(o['minutes'])}', if (_mins(o['approved_minutes']).isNotEmpty) 'Approved ${_mins(o['approved_minutes'])}', _cap(asStr(o['compensation_type']))].where((e) => e.isNotEmpty).join(' · '),
              note: asStr(o['reason']),
              chip: _cap(asStr(o['status'])),
              chipColor: _requestColor(asStr(o['status'])),
            ),
        ]),
      if (meetings.isNotEmpty)
        _card(Icons.videocam_rounded, _blue, 'Meetings', [
          for (final m in meetings)
            _meeting(m),
        ]),
      if (notices.isNotEmpty)
        _card(Icons.campaign_rounded, _purple, 'Notices & events', [
          for (final n in notices)
            _line(
              title: asStr(n['title']),
              sub: [
                _cap(asStr(n['type'])),
                if (asStr(n['time']).isNotEmpty) _clock(asStr(n['time'])) + (asStr(n['end_time']).isEmpty ? '' : ' – ${_clock(n['end_time'])}'),
                if (asStr(n['location']).isNotEmpty) asStr(n['location']),
              ].where((e) => e.isNotEmpty).join(' · '),
              note: asStr(n['description']),
            ),
        ]),
      if (tasks.isNotEmpty || projects.isNotEmpty)
        _card(Icons.flag_rounded, _green, 'Deadlines', [
          for (final t in tasks) _line(title: asStr(t['title']), sub: ['Task', asStr(t['project']), _cap(asStr(t['status']))].where((e) => e.isNotEmpty).join(' · '), chip: asStr(t['priority']).isEmpty ? null : _cap(asStr(t['priority'])), chipColor: _grey),
          for (final p in projects) _line(title: asStr(p['name']), sub: 'Project deadline', chip: asStr(p['priority']).isEmpty ? null : _cap(asStr(p['priority'])), chipColor: _grey),
        ]),
      if (!anything && !isHoliday && !isOff) const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: Text('Nothing recorded for this day', style: TextStyle(color: kMuted)))),
    ];

    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      itemCount: children.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, i) => FadeSlideIn(index: i.clamp(0, 6), child: children[i]),
    );
  }

  String _short(dynamic v) {
    final d = DateTime.tryParse(asStr(v));
    return d == null ? '' : '${d.day} ${_months[d.month - 1].substring(0, 3)}';
  }

  /// `13:30:00` / `13:30` -> `1:30 PM`.
  String _clock(dynamic v) {
    final m = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(asStr(v));
    return m == null ? '' : hm12(DateTime(2000, 1, 1, int.parse(m[1]!), int.parse(m[2]!)));
  }

  Widget _banner(IconData icon, Color c, String title, String sub) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.10), border: Border.all(color: c.withValues(alpha: 0.25)), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 20, color: c)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: c)),
              Text(sub, style: const TextStyle(fontSize: 12.5, color: kMuted)),
            ]),
          ),
        ]),
      );

  Widget _card(IconData icon, Color c, String title, List<Widget> rows) => Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 30, height: 30, decoration: BoxDecoration(color: c.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(10)), child: Icon(icon, size: 17, color: c)),
            const SizedBox(width: 10),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kInk)),
          ]),
          const SizedBox(height: 8),
          ...rows,
        ]),
      );

  Widget _line({required String title, String sub = '', String note = '', String? chip, Color chipColor = _grey}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kInk)),
              if (sub.isNotEmpty) Text(sub, style: const TextStyle(fontSize: 12.5, color: kMuted)),
              if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(note, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kMuted, height: 1.3))),
            ]),
          ),
          if (chip != null && chip.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(left: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: chipColor.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
              child: Text(chip, style: TextStyle(color: chipColor, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
        ]),
      );

  Widget _meeting(Map<String, dynamic> m) {
    // Meetings are re-expressed for the viewer's timezone (override, else tenant).
    final st = displayWall(asStr(m['start_time']), ref.session);
    final end = st?.add(Duration(minutes: asInt(m['duration'])));
    final link = asStr(m['meeting_link']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(asStr(m['title']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kInk)),
            Text(st == null ? '' : '${hm12(st)} - ${hm12(end!)}${asInt(m['attendee_count']) > 0 ? ' · ${asInt(m['attendee_count'])} attendees' : ''}', style: const TextStyle(fontSize: 12.5, color: kMuted)),
          ]),
        ),
        if (link.isNotEmpty)
          Pressable(
            onTap: () async {
              final uri = Uri.tryParse(link);
              if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                if (mounted) toast(context, 'Cannot open meeting link', error: true);
              }
            },
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), decoration: BoxDecoration(color: _blue, borderRadius: BorderRadius.circular(20)), child: const Text('Join', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5))),
          ),
      ]),
    );
  }

  /// One plain sentence explaining how the day's arrival / departure was judged.
  String _attendanceNote(Map<String, dynamic> a, int late, int delay, bool withinFlex, String state, String expectedEnd) {
    if (delay <= 0) return '';
    final flex = asInt(a['flex_minutes']);
    final end = expectedEnd.isEmpty ? '' : _clock(expectedEnd);
    final lead = withinFlex
        ? 'Arrived ${_mins(delay)} after shift start, within the ${_mins(flex)} flex window. Counted as on time.'
        : 'Arrived ${_mins(delay)} after shift start (${_mins(late)} past the allowed time). Counted as late.';
    final tail = switch (state) {
      'covered' => ' Stayed long enough to make up the time.',
      'short' => ' Left before making up the time${end.isEmpty ? '' : ' (expected $end)'}.',
      'pending' => end.isEmpty ? '' : ' Work until $end to make up the time.',
      _ => '',
    };
    return '$lead$tail';
  }

  /// Punch timeline: clock in -> meal start -> meal end -> clock out, then worked time and breaks.
  Widget _attendanceCard(Map<String, dynamic> a) {
    final late = asInt(a['late_minutes']);
    final early = asInt(a['early_leave_minutes']);
    final delay = asInt(a['arrival_delay_minutes']);
    final withinFlex = a['within_flex'] == true;
    final makeup = asMap(a['makeup']);
    final state = asStr(makeup['state']);
    final expectedEnd = asStr(makeup['expected_end']).isNotEmpty ? asStr(makeup['expected_end']) : asStr(a['expected_end']);
    final breaks = asList(a['breaks']).map(asMap).toList();
    final hasIn = asStr(a['clock_in']).isNotEmpty;

    // Arrival: late is judged against the shift's flex / buffer, not the bare start time.
    final String? inChip = late > 0 ? 'Late ${_mins(late)}' : (withinFlex ? 'Within flex · +${_mins(delay)}' : (hasIn ? 'On time' : null));
    final Color inColor = late > 0 ? _amber : _green;
    // Departure: a late or flex arrival has to be made up at the end of the day.
    String? outChip;
    Color outColor = _grey;
    if (state == 'covered') {
      outChip = 'Time made up';
      outColor = _green;
    } else if (state == 'short') {
      outChip = '${_mins(makeup['short_minutes'])} short';
      outColor = _amber;
    } else if (state == 'pending' && expectedEnd.isNotEmpty) {
      outChip = 'Stay till ${_clock(expectedEnd)}';
      outColor = _blue;
    } else if (early > 0) {
      outChip = 'Left ${_mins(early)} early';
      outColor = _amber;
    }
    final steps = <(IconData, String, String, String?, Color?, Color)>[
      (Icons.login_rounded, 'Clock In', _hm(a['clock_in']), inChip, inColor, _blue),
      (Icons.restaurant_rounded, 'Meal Start', _hm(a['meal_start']), null, null, _orange),
      (Icons.coffee_rounded, 'Meal End', _hm(a['meal_end']), _mins(a['meal_minutes']).isEmpty ? null : _mins(a['meal_minutes']), _grey, _orange),
      (Icons.logout_rounded, 'Clock Out', _hm(a['clock_out']), outChip, outColor, _red),
    ];
    final note = _attendanceNote(a, late, delay, withinFlex, state, expectedEnd);
    return _card(Icons.fingerprint_rounded, _blue, 'Attendance', [
      for (var i = 0; i < steps.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: steps[i].$6.withValues(alpha: steps[i].$3 == '—' ? 0.06 : 0.14), shape: BoxShape.circle),
              child: Icon(steps[i].$1, size: 18, color: steps[i].$3 == '—' ? const Color(0xFFB8BDD0) : steps[i].$6),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(steps[i].$2, style: const TextStyle(fontWeight: FontWeight.w600, color: kMuted, fontSize: 13.5))),
            if (steps[i].$4 != null)
              Container(
                margin: const EdgeInsets.only(right: 8),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: (steps[i].$5 ?? _grey).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
                child: Text(steps[i].$4!, style: TextStyle(color: steps[i].$5 ?? _grey, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            Text(steps[i].$3, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: steps[i].$3 == '—' ? const Color(0xFFB8BDD0) : kInk)),
          ]),
        ),
      if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 46, top: 2, bottom: 6), child: Text(note, style: const TextStyle(fontSize: 12.5, color: kMuted, height: 1.3))),
      if (asStr(a['early_leave_reason']).isNotEmpty) Padding(padding: const EdgeInsets.only(left: 46, bottom: 4), child: Text('Reason: ${asStr(a['early_leave_reason'])}', style: const TextStyle(fontSize: 12, color: kMuted))),
      if (breaks.isNotEmpty) ...[
        const Divider(height: 18, color: kTileBorder),
        const Text('Breaks', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: kMuted)),
        for (final b in breaks)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('${_hm(b['start'])} – ${asStr(b['end']).isEmpty ? 'ongoing' : _hm(b['end'])}${_mins(b['minutes']).isEmpty ? '' : '  ·  ${_mins(b['minutes'])}'}', style: const TextStyle(fontSize: 13, color: kInk)),
          ),
      ],
      const Divider(height: 18, color: kTileBorder),
      Row(children: [
        const Icon(Icons.timer_outlined, size: 18, color: kMuted),
        const SizedBox(width: 8),
        const Text('Worked', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600)),
        const Spacer(),
        Text(_mins(a['worked_minutes']).isEmpty ? '—' : _mins(a['worked_minutes']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kInk)),
        if (asStr(a['work_mode']).isNotEmpty) ...[
          const SizedBox(width: 10),
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: _blue.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)), child: Text(_cap(asStr(a['work_mode'])), style: const TextStyle(color: _blue, fontSize: 11, fontWeight: FontWeight.w700))),
        ],
      ]),
      const SizedBox(height: 4),
    ]);
  }
}
