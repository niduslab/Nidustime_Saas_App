import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/json.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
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
  const MonthCalendarCard({super.key, required this.data});
  final Map<String, dynamic> data;
  @override
  ConsumerState<MonthCalendarCard> createState() => _MonthCalendarCardState();
}

class _MonthCalendarCardState extends ConsumerState<MonthCalendarCard> {
  late DateTime _month;
  late String _today;
  String? _selected;
  int _dir = 1; // slide direction of the last month change

  @override
  void initState() {
    super.initState();
    _today = tenantToday(ref.session);
    final t = DateTime.parse(_today);
    _month = DateTime(t.year, t.month);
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
  }

  void _goToday() {
    final t = DateTime.parse(_today);
    final target = DateTime(t.year, t.month);
    if (target == _month) return;
    setState(() {
      _dir = target.isAfter(_month) ? 1 : -1;
      _month = target;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isCurrent = _month.year == int.parse(_today.substring(0, 4)) && _month.month == int.parse(_today.substring(5, 7));
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(child: SectionHeader('Attendance Calendar', subtitle: 'Your month at a glance')),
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
  Widget _summary() {
    final prefix = '${_month.year}-${_two(_month.month)}-';
    final counts = {'present': 0, 'late': 0, 'absent': 0, 'leave': 0};
    final holidays = _holidays(_month);
    for (final e in _att.entries) {
      if (!e.key.startsWith(prefix)) continue;
      var g = _attendance[asStr(e.value)]?.group;
      final day = int.tryParse(e.key.substring(8, 10));
      if (g == 'absent' && ((day != null && holidays.containsKey(day)) || asStr(asMap(_computed[e.key])['day_status']) == 'holiday')) g = 'holiday';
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
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 7, mainAxisSpacing: 6, crossAxisSpacing: 4, mainAxisExtent: 48),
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
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            width: dot == null ? 0 : 6,
            height: dot == null ? 0 : 6,
            decoration: BoxDecoration(color: isToday ? Colors.white : dot, shape: BoxShape.circle),
          ),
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
