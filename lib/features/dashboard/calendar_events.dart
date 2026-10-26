import 'package:flutter/material.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/time/tenant_time.dart';

/// One thing on the calendar: a meeting, an event, a deadline, a leave day, a note or a holiday.
class CalEvent {
  const CalEvent(this.kind, this.title, [this.sub = '']);
  final String kind;
  final String title;
  final String sub;
}

class CalKind {
  const CalKind(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

const calKinds = <String, CalKind>{
  'holiday': CalKind('Holiday', Color(0xFFF08A24), Icons.celebration_rounded),
  'meeting': CalKind('Meeting', Color(0xFF2563EB), Icons.videocam_rounded),
  'event': CalKind('Event', Color(0xFF6D5DF6), Icons.campaign_rounded),
  'deadline': CalKind('Deadline', Color(0xFF2E9E5B), Icons.flag_rounded),
  'leave': CalKind('Leave', Color(0xFFE09A1A), Icons.beach_access_rounded),
  'note': CalKind('Note', Color(0xFF9B59B6), Icons.sticky_note_2_rounded),
};

/// Merges everything the calendar shows into `date -> events`. Sources are the
/// dashboard payload plus the full meeting list, leave requests and notes.
/// Meeting times are re-expressed for the viewer's timezone; every other date is
/// already a calendar date.
Map<String, List<CalEvent>> buildCalendarEvents({
  required Map<String, dynamic> dashboard,
  required Session session,
  List<Map<String, dynamic>> meetings = const [],
  List<Map<String, dynamic>> leaves = const [],
  List<Map<String, dynamic>> notes = const [],
}) {
  final out = <String, List<CalEvent>>{};
  void add(String date, CalEvent e) {
    final key = date.length >= 10 ? date.substring(0, 10) : date;
    if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key)) (out[key] ??= []).add(e);
  }

  // Holidays are grouped by month name in the dashboard payload.
  for (final list in asMap(asMap(dashboard['yearly_calendar'])['holidays_by_month']).values) {
    for (final h in asList(list).map(asMap)) {
      add(asStr(h['date']), CalEvent('holiday', asStr(h['name']), 'Public holiday'));
    }
  }

  // Meetings: prefer the complete list (it includes past ones); fall back to the dashboard's upcoming few.
  final seen = <String>{};
  for (final m in [...meetings, ...asList(dashboard['meeting_schedules']).map(asMap)]) {
    final id = asStr(m['id']);
    if (id.isNotEmpty && !seen.add(id)) continue;
    final start = asStr(m['start_time']).isNotEmpty ? asStr(m['start_time']) : '${asStr(m['date']).split('T').first} ${asStr(m['time'])}:00';
    final st = displayWall(start, session);
    if (st == null) continue;
    final end = st.add(Duration(minutes: asInt(m['duration'])));
    add(ymd(st), CalEvent('meeting', asStr(m['title']), '${hm12(st)} - ${hm12(end)}'));
  }

  // Notices flagged as events.
  for (final n in asList(dashboard['notices']).map(asMap)) {
    if (asStr(n['type']) == 'event') add(asStr(n['date']), CalEvent('event', asStr(n['title']), 'Company event'));
  }

  for (final t in asList(dashboard['recent_tasks']).map(asMap)) {
    if (asStr(t['due_date']).isNotEmpty) add(asStr(t['due_date']), CalEvent('deadline', asStr(t['title']), 'Task due'));
  }
  for (final p in asList(dashboard['recent_projects']).map(asMap)) {
    if (asStr(p['due_date']).isNotEmpty) add(asStr(p['due_date']), CalEvent('deadline', asStr(p['name']), 'Project deadline'));
  }

  // Leave: one entry per day of the range, rejected ones left out.
  for (final l in leaves) {
    final status = asStr(l['status']);
    if (status == 'rejected') continue;
    final s = DateTime.tryParse(asStr(l['start_date']).split('T').first);
    final e = DateTime.tryParse(asStr(l['end_date']).split('T').first);
    if (s == null || e == null) continue;
    for (var d = s; !d.isAfter(e) && d.difference(s).inDays < 62; d = d.add(const Duration(days: 1))) {
      add(ymd(d), CalEvent('leave', status == 'pending' ? 'Leave (pending)' : 'Leave', asStr(asMap(l['leave_type'])['name'] ?? l['leave_type_name'] ?? '')));
    }
  }

  for (final n in notes) {
    // created_at is a real instant: place it on the tenant's calendar day, not the device's.
    final at = DateTime.tryParse(asStr(n['created_at']));
    if (at != null) add(ymd(instantInZone(at, session.tenantTimezone)), CalEvent('note', asStr(n['title']).isEmpty ? '(note)' : asStr(n['title']), 'Note'));
  }
  return out;
}
