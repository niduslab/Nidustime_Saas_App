import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import '../dashboard/calendar_events.dart';
import '../dashboard/day_sheet.dart';
import '../dashboard/month_calendar.dart';

const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _weekdayShort = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

class _CalData {
  const _CalData(this.dash, this.events);
  final Map<String, dynamic> dash;
  final Map<String, List<CalEvent>> events;
}

/// My Calendar: the dashboard calendar at full size, plus an agenda of what is
/// coming up that month and a week view. Tap any day for the full record
/// (punches, meal, leave, requests, meetings, notices, deadlines).
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});
  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  late Future<_CalData> _future = _load();
  late DateTime _month = _firstOfMonth(tenantToday(ref.session));
  late DateTime _weekStart = _sundayOf(DateTime.parse(tenantToday(ref.session)));
  bool _week = false;

  static DateTime _firstOfMonth(String ymdStr) {
    final d = DateTime.parse(ymdStr);
    return DateTime(d.year, d.month);
  }

  static DateTime _sundayOf(DateTime d) => DateTime(d.year, d.month, d.day - d.weekday % 7);

  Future<_CalData> _load() async {
    final id = ref.session.employeeId;
    final dash = asMap(unwrap(await ref.api.get('dashboard/employee-dashboard')));

    // Secondary sources: a failure here must not blank the calendar.
    var meetings = <Map<String, dynamic>>[];
    var leaves = <Map<String, dynamic>>[];
    var notes = <Map<String, dynamic>>[];
    try {
      final d = unwrap(await ref.api.get('meetings', query: {'view': 'employee', 'per_page': 200}));
      meetings = (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
    } catch (_) {}
    try {
      leaves = parsePage(await ref.api.get('employees/$id/leave-requests', query: {'limit': 200, 'page': 1})).rows;
    } catch (_) {}
    try {
      final d = unwrap(await ref.api.get('notes'));
      notes = (d is Map ? asList(d['data']) : asList(d)).map(asMap).toList();
    } catch (_) {}

    return _CalData(dash, buildCalendarEvents(dashboard: dash, session: ref.session, meetings: meetings, leaves: leaves, notes: notes));
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => const _CalData({}, {}));
  }

  @override
  Widget build(BuildContext context) {
    return ScreenFrame(
      title: 'My Calendar',
      child: AsyncBody<_CalData>(
        future: _future,
        onRetry: _reload,
        builder: (context, data) => RefreshIndicator(
          onRefresh: _reload,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 120), children: [
            const Text('Punches, leave, meetings, notes and deadlines. Tap any day for the full record.', style: TextStyle(color: kMuted, fontSize: 13, height: 1.3)),
            const SizedBox(height: 12),
            _toggle(),
            const SizedBox(height: 12),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
              child: _week ? KeyedSubtree(key: const ValueKey('week'), child: _weekView(data)) : KeyedSubtree(key: const ValueKey('month'), child: _monthView(data)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _toggle() {
    Widget seg(String label, IconData icon, bool value) {
      final on = _week == value;
      return Expanded(
        child: Pressable(
          onTap: () => setState(() => _week = value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              gradient: on ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)]) : null,
              borderRadius: BorderRadius.circular(14),
              boxShadow: on ? [BoxShadow(color: const Color(0xFF6D5DF6).withValues(alpha: 0.3), blurRadius: 10, offset: const Offset(0, 4))] : null,
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 18, color: on ? Colors.white : kMuted),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: on ? Colors.white : kMuted)),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.8), border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(18)),
      child: Row(children: [seg('Month', Icons.calendar_view_month_rounded, false), seg('Week', Icons.calendar_view_week_rounded, true)]),
    );
  }

  // ----------------------------------------------------------------- month

  Widget _monthView(_CalData data) {
    final prefix = '${_month.year}-${two(_month.month)}-';
    final keys = data.events.keys.where((k) => k.startsWith(prefix)).toList()..sort();
    final today = tenantToday(ref.session);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MonthCalendarCard(data: data.dash, events: data.events, full: true, onMonthChanged: (m) => setState(() => _month = m)),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(child: Text('${_monthNames[_month.month - 1]} agenda', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kInk))),
        Text('${keys.fold<int>(0, (a, k) => a + data.events[k]!.length)} items', style: const TextStyle(color: kMuted, fontWeight: FontWeight.w600, fontSize: 12.5)),
      ]),
      const SizedBox(height: 10),
      if (keys.isEmpty)
        const GlassPanel(padding: EdgeInsets.symmetric(vertical: 26), child: Center(child: Text('Nothing scheduled this month', style: TextStyle(color: kMuted))))
      else
        for (var i = 0; i < keys.length; i++)
          FadeSlideIn(index: i.clamp(0, 6), child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _agendaDay(keys[i], data.events[keys[i]]!, today))),
    ]);
  }

  Widget _agendaDay(String k, List<CalEvent> evs, String today) {
    final d = DateTime.parse(k);
    final isToday = k == today;
    final past = k.compareTo(today) < 0;
    return Pressable(
      onTap: () => showDaySheet(context, k, isToday),
      child: Opacity(
        opacity: past ? 0.72 : 1,
        child: GlassPanel(
          radius: 18,
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 50,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                gradient: isToday ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                color: isToday ? null : const Color(0xFFF1F2F8),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(children: [
                Text(_weekdayShort[d.weekday % 7].toUpperCase(), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: isToday ? Colors.white : kMuted)),
                Text('${d.day}', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, height: 1.1, color: isToday ? Colors.white : kInk)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(children: [for (final e in evs) _eventRow(e)]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _eventRow(CalEvent e) {
    final kind = calKinds[e.kind] ?? calKinds['note']!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Container(width: 30, height: 30, decoration: BoxDecoration(color: kind.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)), child: Icon(kind.icon, size: 16, color: kind.color)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: kInk)),
            if (e.sub.isNotEmpty) Text(e.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kMuted)),
          ]),
        ),
      ]),
    );
  }

  // ------------------------------------------------------------------ week

  Widget _weekView(_CalData data) {
    final today = tenantToday(ref.session);
    final days = [for (var i = 0; i < 7; i++) DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i)];
    final att = asMap(data.dash['attendance_calendar']);
    final last = days.last;
    final range = _weekStart.month == last.month
        ? '${_weekStart.day} – ${last.day} ${_monthNames[last.month - 1]} ${last.year}'
        : '${_weekStart.day} ${_monthNames[_weekStart.month - 1].substring(0, 3)} – ${last.day} ${_monthNames[last.month - 1].substring(0, 3)} ${last.year}';
    final thisWeek = ymd(_sundayOf(DateTime.parse(today))) == ymd(_weekStart);

    Widget nav(IconData icon, int delta) => Pressable(
          onTap: () => setState(() => _weekStart = DateTime(_weekStart.year, _weekStart.month, _weekStart.day + delta * 7)),
          child: Container(width: 38, height: 38, decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: kInk)),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      GlassPanel(
        radius: 18,
        padding: const EdgeInsets.all(10),
        child: Row(children: [
          nav(Icons.chevron_left_rounded, -1),
          Expanded(
            child: Column(children: [
              Text(range, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: kInk)),
              if (!thisWeek)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Pressable(
                    onTap: () => setState(() => _weekStart = _sundayOf(DateTime.parse(today))),
                    child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: BoxDecoration(color: const Color(0xFF6D5DF6), borderRadius: BorderRadius.circular(20)), child: const Text('This week', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700))),
                  ),
                ),
            ]),
          ),
          nav(Icons.chevron_right_rounded, 1),
        ]),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < days.length; i++)
        FadeSlideIn(index: i, child: Padding(padding: const EdgeInsets.only(bottom: 10), child: _weekDay(days[i], data.events[ymd(days[i])] ?? const [], asStr(att[ymd(days[i])]), today))),
    ]);
  }

  Widget _weekDay(DateTime d, List<CalEvent> evs, String status, String today) {
    final k = ymd(d);
    final isToday = k == today;
    final holiday = evs.any((e) => e.kind == 'holiday');
    // A public holiday is never an absence.
    final effective = holiday && (status.isEmpty || status == 'absent') ? 'holiday' : status;
    final (label, color) = dayStatusStyle(effective);
    final others = evs.where((e) => e.kind != 'holiday').toList();
    return Pressable(
      onTap: () => showDaySheet(context, k, isToday),
      child: GlassPanel(
        radius: 18,
        padding: const EdgeInsets.all(12),
        tint: isToday ? const Color(0xFFEFEBFF) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 46,
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                gradient: isToday ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                color: isToday ? null : const Color(0xFFF1F2F8),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Column(children: [
                Text(_weekdayShort[d.weekday % 7].toUpperCase(), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: isToday ? Colors.white : kMuted)),
                Text('${d.day}', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.1, color: isToday ? Colors.white : kInk)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(isToday ? 'Today' : '${_monthNames[d.month - 1]} ${d.day}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk))),
            if (label.isNotEmpty)
              Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)), child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 12))),
          ]),
          if (holiday) Padding(padding: const EdgeInsets.only(top: 8), child: _eventRow(evs.firstWhere((e) => e.kind == 'holiday'))),
          for (final e in others) Padding(padding: const EdgeInsets.only(top: 2), child: _eventRow(e)),
          if (!holiday && others.isEmpty) const Padding(padding: EdgeInsets.only(top: 8, left: 2), child: Text('Nothing scheduled', style: TextStyle(fontSize: 12.5, color: kMuted))),
        ]),
      ),
    );
  }
}
