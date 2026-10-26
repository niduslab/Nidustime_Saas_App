import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/json.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import 'calendar_events.dart';
import 'day_sheet.dart';

const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const _weekdayLong = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

const _cGreen = Color(0xFF2E9E5B);
const _cAmber = Color(0xFFE09A1A);
const _cRed = Color(0xFFE5484D);
const _cOrange = Color(0xFFF08A24);
const _cPurple = Color(0xFF6D5DF6);

class _Att {
  const _Att(this.label, this.color, this.group);
  final String label;
  final Color color;

  /// present | late | absent | leave | holiday — what the monthly summary counts.
  final String group;
}

/// Same vocabulary as the web dashboard calendar.
const _attendance = <String, _Att>{
  'present': _Att('Present', _cGreen, 'present'),
  'early': _Att('Early', _cGreen, 'present'),
  'paid_leave': _Att('Paid Leave', _cGreen, 'leave'),
  'late': _Att('Late', _cAmber, 'late'),
  'half_day': _Att('Half Day', _cAmber, 'late'),
  'on_leave': _Att('On Leave', _cAmber, 'leave'),
  'absent': _Att('Absent', _cRed, 'absent'),
  'holiday': _Att('Holiday', _cOrange, 'holiday'),
};

String _two(int n) => n.toString().padLeft(2, '0');
String _key(int y, int m, int d) => '$y-${_two(m)}-${_two(d)}';

/// Month-at-a-glance calendar for the dashboard: attendance dots, holidays,
/// weekly off days, today ring, swipe between months, and a detail sheet per day.
/// Built from the dashboard payload alone, no extra request.
class MonthCalendarCard extends ConsumerStatefulWidget {
  const MonthCalendarCard({super.key, required this.data, this.events = const {}, this.full = false, this.onMonthChanged});
  final Map<String, dynamic> data;

  /// Extra things to mark on each day (meetings, deadlines, leave, notes ...). Empty on the dashboard.
  final Map<String, List<CalEvent>> events;

  /// The My Calendar page: bigger cells with event markers, no "Full calendar" link.
  final bool full;

  /// Called with the first day of the month whenever the visible month changes.
  final ValueChanged<DateTime>? onMonthChanged;
  @override
  ConsumerState<MonthCalendarCard> createState() => _MonthCalendarCardState();
}

class _MonthCalendarCardState extends ConsumerState<MonthCalendarCard> {
  late DateTime _month;
  late String _today;
  String? _selected;

  /// The dashboard opens on the week; the My Calendar page is month-only (it has its own switch).
  late bool _week = !widget.full;
  late DateTime _weekStart;
  String? _weekSel;
  int _dir = 1; // slide direction of the last month change

  @override
  void initState() {
    super.initState();
    _today = tenantToday(ref.session);
    final t = DateTime.parse(_today);
    _month = DateTime(t.year, t.month);
    _weekStart = _sundayOf(t);
    _weekSel = _today;
  }

  Map<String, dynamic> get _att => asMap(widget.data['attendance_calendar']);
  Map<String, dynamic> get _computed => asMap(widget.data['computed_schedule_calendar']);
  Map<String, dynamic> get _yearly => asMap(widget.data['yearly_calendar']);

  Set<int> get _offWeekdays {
    final off = asList(_yearly['weekly_off_days']).map((e) => asStr(e).toLowerCase()).toSet();
    return {for (var i = 0; i < 7; i++) if (off.contains(_weekdayLong[i].toLowerCase())) i};
  }

  /// day-of-month -> holiday names, for the visible month.
  Map<int, List<String>> _holidays(DateTime m) {
    final out = <int, List<String>>{};
    final list = asList(asMap(_yearly['holidays_by_month'])[_monthNames[m.month - 1]]);
    for (final h in list.map(asMap)) {
      final raw = asStr(h['date']);
      final day = raw.length >= 10 ? int.tryParse(raw.substring(8, 10)) : null;
      if (day != null) (out[day] ??= []).add(asStr(h['name']));
    }
    return out;
  }

  void _go(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _dir = delta;
      _month = DateTime(_month.year, _month.month + delta);
      _selected = null;
    });
    widget.onMonthChanged?.call(_month);
  }

  void _goToday() {
    final t = DateTime.parse(_today);
    final target = DateTime(t.year, t.month);
    if (target == _month) return;
    setState(() {
      _dir = target.isAfter(_month) ? 1 : -1;
      _month = target;
    });
    widget.onMonthChanged?.call(_month);
  }

  @override
  Widget build(BuildContext context) {
    final isCurrent = _month.year == int.parse(_today.substring(0, 4)) && _month.month == int.parse(_today.substring(5, 7));
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!widget.full) ...[
          Row(children: [
            Expanded(child: SectionHeader('Attendance Calendar', subtitle: _week ? 'Your week at a glance' : 'Your month at a glance')),
            Pressable(
              onTap: () => context.go('/calendar'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: _cPurple.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Full calendar', style: TextStyle(color: _cPurple, fontWeight: FontWeight.w700, fontSize: 12)),
                  Icon(Icons.chevron_right_rounded, size: 16, color: _cPurple),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 14),
        ],
        if (!widget.full) ...[_viewToggle(), const SizedBox(height: 14)],
        if (_week && !widget.full) ..._weekChildren() else ..._monthChildren(isCurrent),
      ]),
    );
  }

  List<Widget> _monthChildren(bool isCurrent) => [
        _monthBar(isCurrent),
        const SizedBox(height: 12),
        _summary(),
        const SizedBox(height: 12),
        _weekdayRow(),
        const SizedBox(height: 6),
        // Swipe left / right to change month.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v < -250) _go(1);
            if (v > 250) _go(-1);
          },
          child: AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, a) {
                final incoming = child.key == ValueKey('${_month.year}-${_month.month}');
                final begin = Offset(incoming ? 0.25 * _dir : -0.25 * _dir, 0);
                return FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: begin, end: Offset.zero).animate(a), child: child));
              },
              child: KeyedSubtree(key: ValueKey('${_month.year}-${_month.month}'), child: _grid()),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Divider(height: 1, color: Color(0xFFEDEFF7)),
        const SizedBox(height: 12),
        const Wrap(spacing: 14, runSpacing: 8, alignment: WrapAlignment.center, children: [
          _Legend(_cGreen, 'Present'),
          _Legend(_cAmber, 'Late / Leave'),
          _Legend(_cRed, 'Absent'),
          _Legend(_cOrange, 'Holiday'),
        ]),
        if (widget.full) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 8, alignment: WrapAlignment.center, children: [
            for (final k in const ['meeting', 'event', 'deadline', 'leave', 'note']) _Legend(calKinds[k]!.color, calKinds[k]!.label),
          ]),
        ],
      ];

  // ------------------------------------------------------------- week view

  static DateTime _sundayOf(DateTime d) => DateTime(d.year, d.month, d.day - d.weekday % 7);

  /// Everything dated on the calendar: the page passes its richer map, the dashboard builds one from its own payload.
  Map<String, List<CalEvent>> get _events => widget.events.isNotEmpty ? widget.events : buildCalendarEvents(dashboard: widget.data, session: ref.session);

  bool _isHolidayKey(String k) {
    if (_events[k]?.any((e) => e.kind == 'holiday') ?? false) return true;
    return asStr(asMap(_computed[k])['day_status']) == 'holiday';
  }

  Widget _viewToggle() {
    Widget seg(String label, IconData icon, bool week) {
      final on = _week == week;
      return Expanded(
        child: Pressable(
          onTap: () => setState(() => _week = week),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              gradient: on ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)]) : null,
              borderRadius: BorderRadius.circular(12),
              boxShadow: on ? [BoxShadow(color: _cPurple.withValues(alpha: 0.28), blurRadius: 8, offset: const Offset(0, 3))] : null,
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 16, color: on ? Colors.white : kMuted),
              const SizedBox(width: 6),
              Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: on ? Colors.white : kMuted)),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(15)),
      child: Row(children: [seg('Week', Icons.view_week_rounded, true), seg('Month', Icons.calendar_view_month_rounded, false)]),
    );
  }

  void _goWeek(int delta) {
    HapticFeedback.selectionClick();
    final next = DateTime(_weekStart.year, _weekStart.month, _weekStart.day + delta * 7);
    setState(() {
      _dir = delta;
      _weekStart = next;
      final today = DateTime.parse(_today);
      final inWeek = !today.isBefore(next) && today.isBefore(DateTime(next.year, next.month, next.day + 7));
      _weekSel = inWeek ? _today : ymd(next);
    });
  }

  void _thisWeek() {
    final start = _sundayOf(DateTime.parse(_today));
    if (ymd(start) == ymd(_weekStart)) {
      setState(() => _weekSel = _today);
      return;
    }
    setState(() {
      _dir = start.isAfter(_weekStart) ? 1 : -1;
      _weekStart = start;
      _weekSel = _today;
    });
  }

  List<Widget> _weekChildren() {
    final days = [for (var i = 0; i < 7; i++) DateTime(_weekStart.year, _weekStart.month, _weekStart.day + i)];
    final keys = [for (final d in days) ymd(d)];
    final first = days.first, last = days.last;
    final range = first.month == last.month
        ? '${first.day} – ${last.day} ${_monthNames[last.month - 1]} ${last.year}'
        : '${first.day} ${_monthNames[first.month - 1].substring(0, 3)} – ${last.day} ${_monthNames[last.month - 1].substring(0, 3)} ${last.year}';
    final thisWeek = ymd(_sundayOf(DateTime.parse(_today))) == ymd(_weekStart);
    final off = _offWeekdays;
    final id = ymd(_weekStart);

    Widget nav(IconData icon, VoidCallback onTap, String tip) => Pressable(
          onTap: onTap,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 22, color: kInk, semanticLabel: tip),
          ),
        );

    Widget cell(DateTime d, String k) {
      final isToday = k == _today;
      final sel = k == _weekSel;
      final holiday = _isHolidayKey(k);
      final rawAtt = _attendance[asStr(_att[k])];
      final att = (holiday && rawAtt?.group == 'absent') ? _attendance['holiday'] : rawAtt;
      final isOff = off.contains(d.weekday % 7) || asStr(asMap(_computed[k])['day_status']) == 'off';
      final dot = holiday ? _cOrange : att?.color;
      final kinds = {for (final e in _events[k] ?? const <CalEvent>[]) if (e.kind != 'holiday') e.kind}.take(3).toList();
      return Expanded(
        child: Pressable(
          onTap: () => setState(() => _weekSel = k),
          child: Column(children: [
            Text(_weekdays[d.weekday % 7], style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: off.contains(d.weekday % 7) ? _cRed.withValues(alpha: 0.75) : kMuted)),
            const SizedBox(height: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 40,
              height: 52,
              decoration: BoxDecoration(
                gradient: isToday ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                color: isToday ? null : (holiday ? _cOrange.withValues(alpha: 0.12) : (isOff ? const Color(0xFFF1F2F8) : Colors.white)),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: sel && !isToday ? _cPurple : (isToday ? Colors.transparent : kTileBorder), width: sel && !isToday ? 1.8 : 1),
                boxShadow: isToday ? [BoxShadow(color: _cPurple.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))] : null,
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('${d.day}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: isToday ? Colors.white : (isOff && !holiday ? const Color(0xFF9AA1BC) : kInk))),
                const SizedBox(height: 4),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (dot != null) Container(width: 6, height: 6, decoration: BoxDecoration(color: isToday ? Colors.white : dot, shape: BoxShape.circle)),
                  for (final kd in kinds) Container(width: 5, height: 5, margin: const EdgeInsets.only(left: 2), decoration: BoxDecoration(color: isToday ? Colors.white.withValues(alpha: 0.85) : calKinds[kd]!.color, shape: BoxShape.circle)),
                ]),
              ]),
            ),
          ]),
        ),
      );
    }

    return [
      Row(children: [
        nav(Icons.chevron_left_rounded, () => _goWeek(-1), 'Previous week'),
        Expanded(
          child: Column(children: [
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: Offset(0, 0.3 * _dir), end: Offset.zero).animate(a), child: c)),
              child: Text(range, key: ValueKey('wk-$id'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: kInk)),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: thisWeek
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Pressable(
                        onTap: _thisWeek,
                        child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: BoxDecoration(color: _cPurple, borderRadius: BorderRadius.circular(20)), child: const Text('Back to this week', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700))),
                      ),
                    ),
            ),
          ]),
        ),
        nav(Icons.chevron_right_rounded, () => _goWeek(1), 'Next week'),
      ]),
      const SizedBox(height: 12),
      _summary(keys),
      const SizedBox(height: 14),
      // Swipe left / right to change week.
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -250) _goWeek(1);
          if (v > 250) _goWeek(-1);
        },
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, a) {
            final incoming = child.key == ValueKey('strip-$id');
            return FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: Offset(incoming ? 0.25 * _dir : -0.25 * _dir, 0), end: Offset.zero).animate(a), child: child));
          },
          child: Row(key: ValueKey('strip-$id'), crossAxisAlignment: CrossAxisAlignment.start, children: [for (var i = 0; i < 7; i++) cell(days[i], keys[i])]),
        ),
      ),
      const SizedBox(height: 14),
      AnimatedSize(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: _dayCard(_weekSel ?? _today),
      ),
      const SizedBox(height: 12),
      const Divider(height: 1, color: Color(0xFFEDEFF7)),
      const SizedBox(height: 12),
      const Wrap(spacing: 14, runSpacing: 8, alignment: WrapAlignment.center, children: [
        _Legend(_cGreen, 'Present'),
        _Legend(_cAmber, 'Late / Leave'),
        _Legend(_cRed, 'Absent'),
        _Legend(_cOrange, 'Holiday'),
      ]),
    ];
  }

  /// The selected day of the week strip: status and what is scheduled, with a way into the full record.
  Widget _dayCard(String k) {
    final d = DateTime.parse(k);
    final holiday = _isHolidayKey(k);
    final raw = asStr(_att[k]);
    final status = holiday && (raw.isEmpty || raw == 'absent') ? 'holiday' : raw;
    final (label, color) = dayStatusStyle(status);
    final evs = _events[k] ?? const <CalEvent>[];
    final ordered = [...evs.where((e) => e.kind == 'holiday'), ...evs.where((e) => e.kind != 'holiday')];
    return Container(
      key: ValueKey('day-$k'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${_weekdayLong[d.weekday % 7]}, ${d.day} ${_monthNames[d.month - 1]}${k == _today ? ' · Today' : ''}', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: kInk))),
          if (label.isNotEmpty) Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: BoxDecoration(color: color.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)), child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11.5))),
        ]),
        const SizedBox(height: 8),
        if (ordered.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: Text('Nothing scheduled', style: TextStyle(color: kMuted, fontSize: 13))),
        for (final e in ordered)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Container(width: 28, height: 28, decoration: BoxDecoration(color: calKinds[e.kind]!.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(9)), child: Icon(calKinds[e.kind]!.icon, size: 15, color: calKinds[e.kind]!.color)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: kInk)),
                  if (e.sub.isNotEmpty) Text(e.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: kMuted)),
                ]),
              ),
            ]),
          ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: Pressable(
            onTap: () => showDaySheet(context, k, k == _today),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(color: _cPurple.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(20)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Text('Full day record', style: TextStyle(color: _cPurple, fontWeight: FontWeight.w800, fontSize: 12)),
                Icon(Icons.chevron_right_rounded, size: 16, color: _cPurple),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _monthBar(bool isCurrent) {
    Widget nav(IconData icon, VoidCallback onTap, String tip) => Pressable(
          onTap: onTap,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 22, color: kInk, semanticLabel: tip),
          ),
        );
    return Row(children: [
      nav(Icons.chevron_left_rounded, () => _go(-1), 'Previous month'),
      Expanded(
        child: Column(children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: Offset(0, 0.3 * _dir), end: Offset.zero).animate(a), child: c)),
            child: Text(
              '${_monthNames[_month.month - 1]} ${_month.year}',
              key: ValueKey('${_month.year}-${_month.month}-t'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: kInk),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            child: isCurrent
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Pressable(
                      onTap: _goToday,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(color: _cPurple, borderRadius: BorderRadius.circular(20)),
                        child: const Text('Back to today', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
          ),
        ]),
      ),
      nav(Icons.chevron_right_rounded, () => _go(1), 'Next month'),
    ]);
  }

  /// Counts for the visible month, as small colored pills.
  Widget _summary([List<String>? only]) {
    final prefix = only == null ? '${_month.year}-${_two(_month.month)}-' : '${only.first}~';
    final counts = {'present': 0, 'late': 0, 'absent': 0, 'leave': 0};
    for (final e in _att.entries) {
      if (only != null ? !only.contains(e.key) : !e.key.startsWith(prefix)) continue;
      var g = _attendance[asStr(e.value)]?.group;
      if (g == 'absent' && _isHolidayKey(e.key)) g = 'holiday';
      if (g != null && counts.containsKey(g)) counts[g] = counts[g]! + 1;
    }
    Widget pill(String label, int n, Color c) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: c.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              TweenAnimationBuilder<double>(
                key: ValueKey('$prefix$label$n'),
                tween: Tween(begin: 0, end: n.toDouble()),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => Text('${v.round()}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: c, height: 1.1)),
              ),
              Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: c.withValues(alpha: 0.9))),
            ]),
          ),
        );
    return Row(children: [
      pill('Present', counts['present']!, _cGreen),
      const SizedBox(width: 8),
      pill('Late', counts['late']!, _cAmber),
      const SizedBox(width: 8),
      pill('Absent', counts['absent']!, _cRed),
      const SizedBox(width: 8),
      pill('Leave', counts['leave']!, const Color(0xFF2563EB)),
    ]);
  }

  Widget _weekdayRow() {
    final off = _offWeekdays;
    return Row(children: [
      for (var i = 0; i < 7; i++)
        Expanded(
          child: Center(
            child: Text(_weekdays[i], style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: off.contains(i) ? _cRed.withValues(alpha: 0.75) : kMuted)),
          ),
        ),
    ]);
  }

  Widget _grid() {
    final y = _month.year, m = _month.month;
    final daysInMonth = DateTime(y, m + 1, 0).day;
    final lead = DateTime(y, m, 1).weekday % 7; // Sunday = 0
    final holidays = _holidays(_month);
    final off = _offWeekdays;
    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var d = 1; d <= daysInMonth; d++) _cell(d, y, m, DateTime(y, m, d).weekday % 7, holidays[d] ?? const [], off),
    ];
    return GridView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisSpacing: 6, crossAxisSpacing: 4, mainAxisExtent: widget.full ? 60 : 48),
      children: cells,
    );
  }

  Widget _cell(int day, int y, int m, int weekday, List<String> holidayNames, Set<int> off) {
    final k = _key(y, m, day);
    final comp = asMap(_computed[k]);
    final isToday = k == _today;
    final selected = k == _selected;
    final isHoliday = holidayNames.isNotEmpty || asStr(comp['day_status']) == 'holiday';
    // A public holiday is never an absence.
    final rawAtt = _attendance[asStr(_att[k])];
    final att = (isHoliday && rawAtt?.group == 'absent') ? _attendance['holiday'] : rawAtt;
    final isOff = off.contains(weekday) || (asStr(comp['day_status']) == 'off');
    final dot = isHoliday ? _cOrange : att?.color;
    final kinds = widget.full ? {for (final e in widget.events[k] ?? const <CalEvent>[]) if (e.kind != 'holiday') e.kind}.take(3).toList() : const <String>[];

    Color? bg;
    if (isToday) {
      bg = null;
    } else if (isHoliday) {
      bg = _cOrange.withValues(alpha: 0.12);
    } else if (isOff) {
      bg = const Color(0xFFF1F2F8);
    }

    return Pressable(
      onTap: () {
        setState(() => _selected = k);
        _openDay(k);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: bg,
          gradient: isToday ? const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
          borderRadius: BorderRadius.circular(14),
          border: selected && !isToday ? Border.all(color: _cPurple, width: 1.6) : null,
          boxShadow: isToday ? [BoxShadow(color: _cPurple.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))] : null,
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(
            '$day',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: isToday || att != null ? FontWeight.w800 : FontWeight.w600,
              color: isToday ? Colors.white : (isOff && !isHoliday ? const Color(0xFF9AA1BC) : kInk),
            ),
          ),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: dot == null ? 0 : 6,
              height: dot == null ? 0 : 6,
              decoration: BoxDecoration(color: isToday ? Colors.white : dot, shape: BoxShape.circle),
            ),
            // My Calendar: what else is on this day (meeting, event, deadline, leave, note).
            for (final k in kinds)
              Container(
                width: 5,
                height: 5,
                margin: const EdgeInsets.only(left: 2),
                decoration: BoxDecoration(color: isToday ? Colors.white.withValues(alpha: 0.85) : calKinds[k]!.color, shape: BoxShape.circle),
              ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _openDay(String k) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true, // above the floating bottom bar
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => DaySheet(dateKey: k, isToday: k == _today),
    );
    if (mounted) setState(() => _selected = null);
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.color, this.label);
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w600)),
      ]);
}
