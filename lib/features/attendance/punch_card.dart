import '../../core/ui/reveal.dart';
import '../../core/ui/loader.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/time/shift_rules.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import '../profile/profile.dart';

enum _Punch { timeIn, timeOut, mealStart, mealEnd }

const _label = {
  _Punch.timeIn: 'Time In',
  _Punch.timeOut: 'Time Out',
  _Punch.mealStart: 'Meal Start',
  _Punch.mealEnd: 'Meal End',
};
const _icon = {
  _Punch.timeIn: Icons.login_rounded,
  _Punch.timeOut: Icons.logout_rounded,
  _Punch.mealStart: Icons.coffee_rounded,
  _Punch.mealEnd: Icons.restaurant_rounded,
};
const _tint = {
  _Punch.timeIn: Color(0xFF3D4FE0),
  _Punch.timeOut: Color(0xFFE5484D),
  _Punch.mealStart: Color(0xFFF08A24),
  _Punch.mealEnd: Color(0xFFE0A526),
};

Map<String, dynamic> _device() => {'platform': 'mobile', 'os': defaultTargetPlatform.name}; // dart:io Platform throws on web

/// Best-effort position: a slow or missing fix must never block a punch. Falls
/// back to the last known fix, then to no location at all; the server still
/// enforces the geofence and answers with its own message if one is required.
Future<Map<String, double>?> _location(BuildContext context) async {
  String? why;
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      why = 'Location services are off';
    } else {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
        why = 'Location permission denied';
      } else {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 10)),
        );
        return {'latitude': pos.latitude, 'longitude': pos.longitude};
      }
    }
  } catch (_) {
    why = 'Could not get your location';
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return {'latitude': last.latitude, 'longitude': last.longitude};
    } catch (_) {}
  }
  if (context.mounted) toast(context, '$why. Punching without location.');
  return null;
}

Future<String?> askEarlyLeaveReason(BuildContext context, String minutes) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Leaving early'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (minutes.isNotEmpty) Text('You are leaving $minutes min before your shift ends. A reason is required.'),
        const SizedBox(height: 12),
        TextField(controller: c, maxLength: 1000, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => c.text.trim().length >= 3 ? Navigator.pop(ctx, c.text.trim()) : null, child: const Text('Save')),
      ],
    ),
  );
}

class _Today {
  _Today(this.attendance, this.brk);
  final Map<String, dynamic> attendance, brk;
}

/// Punch clock: live time, shift, late alert, break control and the four
/// punch types. Shared by the dashboard and the attendance screen.
class PunchClockCard extends ConsumerStatefulWidget {
  const PunchClockCard({super.key, this.onChanged});
  final VoidCallback? onChanged;
  @override
  ConsumerState<PunchClockCard> createState() => _PunchClockCardState();
}

class _PunchClockCardState extends ConsumerState<PunchClockCard> {
  late Future<_Today> _future = _load();
  Timer? _tick;
  DateTime _now = DateTime.now();
  bool _acting = false;

  @override
  void initState() {
    super.initState();
    _now = tenantNow(ref.session);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && TickerMode.valuesOf(context).enabled) setState(() => _now = tenantNow(ref.session)); // idle while its tab is hidden
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<_Today> _load() async {
    final s = ref.session;
    final id = s.employeeId;
    final att = asMap(unwrap(await ref.api.post('employee/get-attendance', body: {'employee_id': id, 'date': tenantToday(s)})));
    Map<String, dynamic> brk = {};
    try {
      brk = asMap(unwrap(await ref.api.get('attendances/break-status', query: {'employee_id': id})));
    } catch (_) {}
    return _Today(asMap(att['attendance']), brk);
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _load();
    });
    widget.onChanged?.call();
  }

  Set<_Punch> _available(Map<String, dynamic> a) {
    final hasIn = asStr(a['clock_in']).isNotEmpty;
    final hasOut = asStr(a['clock_out']).isNotEmpty;
    final mealStart = asStr(a['meal_start']).isNotEmpty;
    final mealEnd = asStr(a['meal_end']).isNotEmpty;
    final inNow = hasIn && !hasOut;
    return {
      if (!hasIn) _Punch.timeIn,
      if (inNow) _Punch.timeOut,
      if (inNow && !mealStart) _Punch.mealStart,
      if (inNow && mealStart && !mealEnd) _Punch.mealEnd,
    };
  }


  Future<void> _run(Future<void> Function() action, String done) async {
    if (_acting) return; // block duplicate taps
    if (mounted) setState(() => _acting = true);
    try {
      await action();
      if (mounted) toast(context, done);
      _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
    } catch (e) {
      if (mounted) toast(context, 'Could not complete the punch. Please try again.', error: true);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _save(_Punch p) async {
    final s = ref.session;
    switch (p) {
      case _Punch.timeIn:
        if (s.shiftId == null) {
          toast(context, 'No shift assigned to your account', error: true);
          return;
        }
        final loc = await _location(context);
        await _run(() async {
          await ref.api.post('attendances/punch-in', body: {
            'employee_id': s.employeeId,
            'shift_id': s.shiftId,
            'clock_in': DateTime.now().toUtc().toIso8601String(),
            'clock_in_method': 'mobile',
            'clock_in_location': ?loc,
            'clock_in_device': _device(),
          });
        }, 'Clocked in');
      case _Punch.timeOut:
        final loc = await _location(context);
        Future<void> send([String? reason]) => ref.api.put('attendances/punch-out', body: {
              'employee_id': s.employeeId,
              'clock_out_method': 'mobile',
              'clock_out_device': _device(),
              'clock_out_location': ?loc,
              'early_leave_reason': ?reason,
            });
        await _run(() async {
          try {
            await send();
          } on ApiException catch (e) {
            // Server asks for a reason when leaving early: collect it and resend.
            if (e.statusCode == 422 && '${e.errors?['code']}'.contains('early_leave_reason_required')) {
              if (!mounted) return;
              final reason = await askEarlyLeaveReason(context, '${e.errors?['early_leave_minutes'] ?? ''}');
              if (reason == null) throw ApiException('Clock out cancelled');
              await send(reason);
            } else {
              rethrow;
            }
          }
        }, 'Clocked out');
      case _Punch.mealStart:
      case _Punch.mealEnd:
        final start = p == _Punch.mealStart;
        final loc = await _location(context);
        final k = start ? 'meal_start' : 'meal_end';
        await _run(() async {
          await ref.api.put(start ? 'attendances/meal-in' : 'attendances/meal-out', body: {
            'employee_id': s.employeeId,
            '${k}_location': ?loc,
            '${k}_device': _device(),
          });
        }, start ? 'Meal started' : 'Meal ended');
    }
  }

  Future<void> _break(String path) => _run(() async {
        await ref.api.post('attendances/$path', body: {'employee_id': ref.session.employeeId, 'source': 'mobile'});
      }, path == 'break-start' ? 'Break started' : 'Back to work');

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// Live clock: tenant wall time, the same frame the server stamps every punch in
  /// (and the one the web dashboard's punch times are shown in).
  DateTime get _shown => _now;

  /// Raw tenant wall clock (no timezone conversion) so it can be subtracted from [_now].
  DateTime? _wall(dynamic v) {
    final s = asStr(v);
    return s.length < 19 ? null : DateTime.tryParse(s.substring(0, 19).replaceFirst(' ', 'T'));
  }

  /// Confirm first so a stray tap can never record a punch.
  Future<void> _confirm(_Punch p) async {
    if (_acting) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        backgroundColor: Colors.white,
        title: Text(_label[p]!, style: const TextStyle(fontWeight: FontWeight.w700)),
        content: Text('Record ${_label[p]!.toLowerCase()} at ${hm12(_shown)}?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: _tint[p], shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _save(p);
  }

  @override
  Widget build(BuildContext context) => RefreshOnReveal(onReveal: _reload, child: _buildCard(context));

  Widget _buildCard(BuildContext context) {
    return FutureBuilder<_Today>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done && !snap.hasData) {
          return const GlassPanel(child: SizedBox(height: 120, child: Center(child: AppLoader())));
        }
        if (snap.hasError) {
          return GlassPanel(
            child: Column(children: [
              const Icon(Icons.cloud_off_rounded),
              const SizedBox(height: 6),
              Text('${snap.error}', textAlign: TextAlign.center),
              const SizedBox(height: 8),
              FilledButton(onPressed: _reload, child: const Text('Retry')),
            ]),
          );
        }
        final t = snap.data!;
        final a = t.attendance;
        final shift = asMap(a['shift']);
        // Punch and shift times are tenant wall clock, shown exactly as stored.
        final clockIn = tenantWall(asStr(a['clock_in']));
        final clockOut = tenantWall(asStr(a['clock_out']));
        final mealStart = tenantWall(asStr(a['meal_start']));
        final mealEnd = tenantWall(asStr(a['meal_end']));

        // Late / flex follow the tenant's own settings (Employee Management > flexible
        // time), not just the status stamped at punch time.
        final settings = asMap(ref.watch(profileProvider).valueOrNull?['tenantSettings']);
        final rules = settings.isEmpty ? null : ShiftRules.fromSettings(settings);
        final shiftStartAt = clockIn == null ? null : shiftAt(clockIn, asStr(shift['start_time']));
        var shiftEndAt = clockIn == null ? null : shiftAt(clockIn, asStr(shift['end_time']));
        if (shiftEndAt != null && shiftStartAt != null && !shiftEndAt.isAfter(shiftStartAt)) shiftEndAt = shiftEndAt.add(const Duration(days: 1));
        final shiftFlex = shift['flex_minutes'] == null ? null : asInt(shift['flex_minutes']);
        int lateMin;
        int flexExt = 0;
        if (rules != null && clockIn != null && shiftStartAt != null) {
          lateMin = rules.lateMinutesFromStart(schedStart: shiftStartAt, clockIn: clockIn, buffer: asInt(shift['buffer_time']), shiftFlex: shiftFlex);
          flexExt = rules.extension(schedStart: shiftStartAt, clockIn: clockIn, shiftFlex: shiftFlex);
        } else {
          final sched = tenantWall(asStr(a['scheduled_clock_in']));
          lateMin = (asStr(a['status']) == 'late' && clockIn != null && sched != null) ? clockIn.difference(sched).inMinutes : 0;
        }
        final dayEnds = (clockIn != null && shiftEndAt != null) ? shiftEndAt.add(Duration(minutes: flexExt)) : null;
        final available = _available(a);
        final inNow = clockIn != null && clockOut == null;
        final finished = clockIn != null && clockOut != null;
        final onBreak = t.brk['on_break'] == true;
        final recorded = {_Punch.timeIn: clockIn, _Punch.timeOut: clockOut, _Punch.mealStart: mealStart, _Punch.mealEnd: mealEnd};
        final early = asInt(a['early_leave_minutes']);
        final sub = {
          _Punch.timeIn: clockIn == null ? 'Tap to clock in' : (lateMin > 0 ? 'Late · $lateMin min' : 'On Time'),
          _Punch.timeOut: clockOut == null ? (inNow ? 'Tap to clock out' : 'Not yet') : (early > 0 ? 'Left $early min early' : 'On Time'),
          _Punch.mealStart: mealStart == null ? (available.contains(_Punch.mealStart) ? 'Tap to start' : 'Not yet') : 'Started',
          _Punch.mealEnd: mealEnd == null ? (available.contains(_Punch.mealEnd) ? 'Tap to end' : 'Not yet') : 'Ended',
        };

        // Elapsed (live while in) or total worked (once out), from the raw wall clock.
        final rawIn = _wall(a['clock_in']);
        final rawOut = _wall(a['clock_out']);
        int? workedMin;
        if (rawIn != null) workedMin = (rawOut ?? _now).difference(rawIn).inMinutes;
        if (finished && a['total_worked_minutes'] != null) workedMin = asInt(a['total_worked_minutes']);

        Widget tile(_Punch p, int i) => Expanded(
              child: FadeSlideIn(
                index: i,
                child: _tile(p, enabled: available.contains(p), time: recorded[p], status: sub[p]!, late: p == _Punch.timeIn && lateMin > 0, compact: p == _Punch.mealStart || p == _Punch.mealEnd),
              ),
            );

        return Column(children: [
          Row(children: [tile(_Punch.timeIn, 0), const SizedBox(width: 12), tile(_Punch.timeOut, 1)]),
          const SizedBox(height: 12),
          // Meal: just the "Meal start" line until it is used. "Meal end" appears once
          // the meal has started, and the row is dropped for a finished day with no meal.
          if (!(finished && mealStart == null)) ...[
            Row(children: [
              tile(_Punch.mealStart, 2),
              if (mealStart != null || mealEnd != null) ...[const SizedBox(width: 12), tile(_Punch.mealEnd, 3)],
            ]),
            const SizedBox(height: 12),
          ],
          if (lateMin > 0 && inNow) _lateBanner(lateMin),
          _infoBar(shift: shift, inNow: inNow, finished: finished, onBreak: onBreak, workedMin: workedMin, brk: t.brk, clockIn: clockIn, lateMin: lateMin, dayEnds: dayEnds, flexExt: flexExt),
        ]);
      },
    );
  }

  Widget _lateBanner(int minutes) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0xFFFFF1F1), border: Border.all(color: const Color(0xFFF7C9C9)), borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.error_outline_rounded, color: kRed, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Late Arrival', style: TextStyle(color: Color(0xFFB42318), fontWeight: FontWeight.w800, fontSize: 13.5)),
              Text('You clocked in ${fmtDuration(minutes)} after your allowed start time.', style: const TextStyle(color: Color(0xFFB42318), fontSize: 12, height: 1.3)),
            ]),
          ),
        ]),
      );

  Widget _infoBar({
    required Map<String, dynamic> shift,
    required bool inNow,
    required bool finished,
    required bool onBreak,
    required int? workedMin,
    required Map<String, dynamic> brk,
    required DateTime? clockIn,
    int lateMin = 0,
    DateTime? dayEnds,
    int flexExt = 0,
  }) {
    final String status;
    final Color c;
    if (clockIn == null) {
      status = 'Not clocked in yet';
      c = const Color(0xFF7A869A);
    } else if (finished) {
      status = 'Day complete · ${fmtDuration(workedMin ?? 0)} worked';
      c = kGreen;
    } else if (onBreak) {
      status = 'On break';
      c = const Color(0xFFE09A1A);
    } else {
      status = 'Working · ${fmtDuration((workedMin ?? 0) < 0 ? 0 : workedMin ?? 0)}';
      c = kGreen;
    }
    return GlassPanel(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(children: [
        _PulseDot(color: c, live: inNow && !onBreak),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hm12(_shown, seconds: true),
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: kInk, fontFeatures: [FontFeature.tabularFigures()])),
            Text(
              '${_days[_shown.weekday - 1]}, ${_months[_shown.month - 1]} ${_shown.day}'
              '${shift.isNotEmpty ? ' · ${_shiftTime(shift['start_time'])} – ${_shiftTime(shift['end_time'])}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 2),
            Text(status, style: TextStyle(fontSize: 12, color: c, fontWeight: FontWeight.w700)),
            if (dayEnds != null && !finished)
              Text(
                'Day ends ${hm12(dayEnds)}${flexExt > 0 ? ' · flex +${fmtDuration(flexExt)}' : ''}',
                style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w600),
              ),
          ]),
        ),
        if (inNow)
          TextButton.icon(
            onPressed: _acting ? null : () => _break(onBreak ? 'break-resume' : 'break-start'),
            icon: Icon(onBreak ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18),
            label: Text(onBreak ? 'Resume' : 'Break'),
          ),
      ]),
    );
  }

  /// Shift times are the tenant's own clock times, shown as configured.
  String _shiftTime(dynamic v) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(asStr(v));
    if (m == null) return asStr(v);
    return hm12(DateTime(2000, 1, 1, int.parse(m[1]!), int.parse(m[2]!)));
  }

  /// Image-style punch card: icon + label, ring/check top-right, bold time, status.
  Widget _tile(_Punch p, {required bool enabled, required String status, DateTime? time, bool late = false, bool compact = false}) {
    final c = _tint[p]!;
    final done = time != null;
    final bare = compact && !done; // unused meal tile: header line only
    final statusColor = late ? kAmber : (done ? kInk.withValues(alpha: 0.7) : kMuted);
    return Semantics(
      button: true,
      enabled: enabled,
      label: '${_label[p]}${done ? ', recorded ${hm12(time)}' : ''}',
      child: Pressable(
        onTap: enabled && !_acting ? () => _confirm(p) : null,
        child: Opacity(
          opacity: enabled || done ? 1 : 0.55,
          child: GlassPanel(
            radius: 16,
            padding: EdgeInsets.fromLTRB(14, bare ? 14 : 12, 12, bare ? 14 : 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(_icon[p], color: c, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(_label[p]!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: kMuted))),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  transitionBuilder: (w, a) => ScaleTransition(scale: a, child: w),
                  child: _acting && enabled
                      ? SizedBox(key: const ValueKey('busy'), width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c))
                      : done
                          ? Icon(Icons.check_circle_rounded, key: const ValueKey('done'), size: 20, color: kGreen)
                          : Icon(Icons.circle_outlined, key: const ValueKey('idle'), size: 20, color: enabled ? c : const Color(0xFFB8BDD0)),
                ),
              ]),
              if (!bare) ...[
              const SizedBox(height: 10),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: Text(
                  done ? hm12(time, seconds: true) : '--:--',
                  key: ValueKey(done ? time.toIso8601String() : 'none'),
                  maxLines: 1,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: done ? kInk : const Color(0xFFB8BDD0), fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              const SizedBox(height: 4),
              Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: statusColor)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Small status dot that breathes while the employee is actively working.
class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color, required this.live});
  final Color color;
  final bool live;
  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState();
    if (widget.live) _c.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_PulseDot old) {
    super.didUpdateWidget(old);
    if (widget.live && !_c.isAnimating) _c.repeat(reverse: true);
    if (!widget.live) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) => Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.5 * _c.value), blurRadius: 10 * _c.value, spreadRadius: 3 * _c.value)],
        ),
      ),
    );
  }
}
