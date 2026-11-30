import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _regularColor = Color(0xFF6D5DF6);
const _extraColor = Color(0xFFF08A24);
const _good = Color(0xFF2E9E5B);
const _bad = Color(0xFFE5484D);

/// Last week's hours the way the tenant defines them: clock-in and clock-out
/// per day, net worked time (meal removed), the shift's required hours and the
/// flex window, with a running difference. Times are shown in the employee's
/// timezone (tenant timezone unless the admin set one for them); the backend
/// sends minutes and everything is rendered as hours.
class WorkHoursCard extends ConsumerWidget {
  const WorkHoursCard({super.key, required this.week, this.label = 'Last week'});
  final Map<String, dynamic> week;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = asList(week['days']).map(asMap).toList();
    if (days.isEmpty) return const SizedBox.shrink();
    final s = ref.session;
    final shift = asMap(week['shift']);
    final totals = asMap(week['totals']);
    final worked = asInt(totals['worked_minutes']);
    final required = asInt(totals['required_minutes']);
    final diff = worked - required;
    final today = tenantToday(s);
    final zone = s.tenantTimezone;

    String range() {
      final a = DateTime.tryParse(asStr(week['week_start'])), b = DateTime.tryParse(asStr(week['week_end']));
      if (a == null || b == null) return label;
      return '$label · ${a.day} ${_months[a.month - 1]} – ${b.day} ${_months[b.month - 1]}';
    }

    /// Shift clock times are tenant-local; show them in the employee's zone.
    String shiftTime(dynamic hhmm) {
      final d = tenantWall('$today ${asStr(hhmm)}:00');
      return d == null ? asStr(hhmm) : hm12(d);
    }

    final hasShift = shift.isNotEmpty;
    final flex = asInt(shift['flex_minutes']);
    final flexible = hasShift && asStr(shift['basis']) == 'schedule_with_flex' && flex > 0;

    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader('Work Hours', subtitle: range()),
        if (hasShift) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip(Icons.schedule_rounded, '${shiftTime(shift['start'])} – ${shiftTime(shift['end'])}', _regularColor),
            _chip(flexible ? Icons.swap_horiz_rounded : Icons.lock_clock_rounded, flexible ? 'Flex up to ${fmtDuration(flex)}' : 'Fixed hours', flexible ? _good : const Color(0xFF7A869A)),
          ]),
          if (flexible)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Arrive up to ${fmtDuration(flex)} later and your day ends that much later (until ${shiftTime(shift['latest_end'])}).',
                style: const TextStyle(fontSize: 11.5, color: kMuted, height: 1.35),
              ),
            ),
        ],
        const SizedBox(height: 14),
        Row(children: [
          _total('Worked', fmtDuration(worked), kInk),
          const SizedBox(width: 8),
          _total('Required', fmtDuration(required), kInk),
          const SizedBox(width: 8),
          _total(diff >= 0 ? 'Extra' : 'Short', '${diff > 0 ? '+' : ''}${fmtDuration(diff)}', diff >= 0 ? _good : _bad),
        ]),
        const SizedBox(height: 14),
        for (var i = 0; i < days.length; i++) _day(days[i], s, today, i),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _legend(_regularColor, 'Required'),
          const SizedBox(width: 14),
          _legend(_extraColor, 'Extra'),
          const SizedBox(width: 14),
          Container(width: 2, height: 11, color: kInk),
          const SizedBox(width: 5),
          const Text('Target', style: TextStyle(fontSize: 11, color: kMuted, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 6),
        Text('Clock-in to clock-out · times in ${zoneLabel(zone)}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, color: kMuted)),
      ]),
    );
  }

  Widget _chip(IconData icon, String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.11), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: c),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
        ]),
      );

  Widget _total(String label, String value, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(14)),
          child: Column(children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: c))),
            Text(label, style: const TextStyle(fontSize: 10.5, color: kMuted, fontWeight: FontWeight.w700)),
          ]),
        ),
      );

  Widget _legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 5),
        Text(t, style: const TextStyle(fontSize: 11, color: kMuted, fontWeight: FontWeight.w600)),
      ]);

  Widget _day(Map<String, dynamic> d, Session s, String today, int index) {
    final date = DateTime.tryParse(asStr(d['date']));
    final worked = asInt(d['worked_minutes']);
    final required = asInt(d['required_minutes']);
    final extra = asInt(d['extra_minutes']);
    final holiday = d['is_holiday'] == true;
    final onLeave = d['on_leave'] == true;
    final scheduled = d['is_scheduled'] == true;
    final inAt = tenantWall(asStr(d['clock_in']));
    final outAt = tenantWall(asStr(d['clock_out']));
    final past = asStr(d['date']).compareTo(today) <= 0;

    // "Casual · morning" / "Casual · 09:00–13:00 + 13:00–17:30" etc.
    final leaves = asList(d['leaves']).map(asMap).toList();
    String hhmm(String v) => v.length >= 5 ? v.substring(0, 5) : v;
    final leaveText = leaves.map((l) {
      final type = asStr(l['type']);
      final s = asStr(l['start']), e = asStr(l['end']);
      final part = l['full_day'] == true ? '' : (s.isNotEmpty && e.isNotEmpty ? '${hhmm(s)}–${hhmm(e)}' : (s.isNotEmpty ? 'from ${hhmm(s)}' : 'until ${hhmm(e)}'));
      return [if (type.isNotEmpty) type, if (part.isNotEmpty) part].join(' · ');
    }).where((t) => t.isNotEmpty).join(' + ');

    String info;
    Color infoColor = kInk;
    if (holiday) {
      info = asStr(d['holiday_name']).isEmpty ? 'Holiday' : 'Holiday · ${asStr(d['holiday_name'])}';
      infoColor = _extraColor;
    } else if (onLeave) {
      info = leaveText.isEmpty ? 'On leave' : 'On leave · $leaveText';
      infoColor = const Color(0xFFE09A1A);
    } else if (inAt != null) {
      info = '${hm12(inAt)} – ${outAt == null ? 'no clock-out' : hm12(outAt)}';
      if (outAt == null) infoColor = _bad;
    } else if (!scheduled) {
      info = 'Weekly off';
      infoColor = const Color(0xFF9AA1BC);
    } else {
      info = past ? 'No attendance' : 'Upcoming';
      infoColor = past ? _bad : kMuted;
    }

    final showBar = !holiday && !onLeave && (scheduled || worked > 0);
    final den = [required, worked, 1].reduce((a, b) => a > b ? a : b).toDouble();
    final regular = asInt(d['regular_minutes']);
    final short = d['shortfall_minutes'] == null ? 0 : asInt(d['shortfall_minutes']);
    final hasOut = outAt != null;
    final ext = asInt(d['extension_minutes']);
    final endAt = tenantWall(asStr(d['expected_end']));

    return FadeSlideIn(
      index: index.clamp(0, 6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 40,
            child: Column(children: [
              Text(asStr(d['label']), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: kInk)),
              Text(date == null ? '' : '${date.day}', style: const TextStyle(fontSize: 11, color: kMuted, fontWeight: FontWeight.w600)),
            ]),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(info, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: infoColor)),
              if (showBar) ...[
                const SizedBox(height: 6),
                LayoutBuilder(builder: (context, c) {
                  final w = c.maxWidth;
                  return SizedBox(
                    height: 10,
                    child: Stack(clipBehavior: Clip.none, children: [
                      Container(decoration: BoxDecoration(color: const Color(0xFFE9EAF7), borderRadius: BorderRadius.circular(6))),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (_, t, _) => Row(children: [
                          Container(width: w * regular / den * t, height: 10, decoration: BoxDecoration(color: _regularColor, borderRadius: BorderRadius.horizontal(left: const Radius.circular(6), right: Radius.circular(extra > 0 ? 0 : 6)))),
                          Container(width: w * extra / den * t, height: 10, decoration: const BoxDecoration(color: _extraColor, borderRadius: BorderRadius.horizontal(right: Radius.circular(6)))),
                        ]),
                      ),
                      if (required > 0) Positioned(left: w * required / den - 1, top: -2, bottom: -2, child: Container(width: 2, color: kInk)),
                    ]),
                  );
                }),
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    [
                      if (endAt != null) 'Ends ${hm12(endAt)}' else 'Required ${fmtDuration(required)}',
                      if (ext > 0) 'incl. flex +${fmtDuration(ext)}',
                      if (leaveText.isNotEmpty) 'Leave: $leaveText',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 10.5, color: kMuted, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 66,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(worked > 0 ? fmtDuration(worked) : '—', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: worked > 0 ? kInk : const Color(0xFFB8BDD0))),
              if (hasOut && required > 0)
                Text(extra > 0 ? '+${fmtDuration(extra)}' : (short > 0 ? '-${fmtDuration(short)}' : 'On target'), style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: short > 0 ? _bad : _good)),
            ]),
          ),
        ]),
      ),
    );
  }
}
