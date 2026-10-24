import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/theme/glass.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/kit.dart';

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

Map<String, dynamic> _device() => {'platform': 'mobile', 'os': Platform.operatingSystem};

/// Punches are online-only: the server clock is authoritative.
Future<Map<String, double>?> _location(BuildContext context) async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) throw 'Location services are off';
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) throw 'Location permission denied';
    final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(accuracy: LocationAccuracy.high));
    return {'latitude': pos.latitude, 'longitude': pos.longitude};
  } catch (e) {
    if (context.mounted) toast(context, '$e', error: true);
    return null;
  }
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
  _Punch? _selected;
  bool _acting = false;

  @override
  void initState() {
    super.initState();
    _now = tenantNow(ref.session);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = tenantNow(ref.session));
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
    setState(() {
      _selected = null;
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

  _Punch? _default(Map<String, dynamic> a) {
    final av = _available(a);
    if (av.contains(_Punch.mealEnd)) return _Punch.mealEnd;
    if (av.contains(_Punch.timeIn)) return _Punch.timeIn;
    if (av.contains(_Punch.timeOut)) return _Punch.timeOut;
    return null;
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    if (_acting) return; // block duplicate taps
    setState(() => _acting = true);
    try {
      await action();
      if (mounted) toast(context, done);
      _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.message, error: true);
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
        if (loc == null) return;
        await _run(() async {
          await ref.api.post('attendances/punch-in', body: {
            'employee_id': s.employeeId,
            'shift_id': s.shiftId,
            'clock_in': DateTime.now().toUtc().toIso8601String(),
            'clock_in_method': 'mobile',
            'clock_in_location': loc,
            'clock_in_device': _device(),
          });
        }, 'Clocked in');
      case _Punch.timeOut:
        final loc = await _location(context);
        if (loc == null) return;
        Future<void> send([String? reason]) => ref.api.put('attendances/punch-out', body: {
              'employee_id': s.employeeId,
              'clock_out_method': 'mobile',
              'clock_out_device': _device(),
              'clock_out_location': loc,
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
        if (loc == null) return;
        final k = start ? 'meal_start' : 'meal_end';
        await _run(() async {
          await ref.api.put(start ? 'attendances/meal-in' : 'attendances/meal-out', body: {
            'employee_id': s.employeeId,
            '${k}_location': loc,
            '${k}_device': _device(),
          });
        }, start ? 'Meal started' : 'Meal ended');
    }
  }

  Future<void> _break(String path) => _run(() async {
        await ref.api.post('attendances/$path', body: {'employee_id': ref.session.employeeId, 'source': 'mobile'});
      }, path == 'break-start' ? 'Break started' : 'Back to work');

  static const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String _clockText() {
    final d = displayWall('${ymd(_now)} ${two(_now.hour)}:${two(_now.minute)}:${two(_now.second)}', ref.session) ?? _now;
    return '${_days[d.weekday - 1]}, ${two(d.month)}/${two(d.day)}/${d.year}   ${hm12(d, seconds: true)}';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Today>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const GlassCard(child: SizedBox(height: 120, child: Center(child: CircularProgressIndicator())));
        }
        if (snap.hasError) {
          return GlassCard(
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
        final s = ref.session;
        final shift = asMap(a['shift']);
        final clockIn = displayWall(asStr(a['clock_in']), s);
        final clockOut = displayWall(asStr(a['clock_out']), s);
        final mealStart = displayWall(asStr(a['meal_start']), s);
        final mealEnd = displayWall(asStr(a['meal_end']), s);
        final sched = displayWall(asStr(a['scheduled_clock_in']), s);
        final lateMin = (asStr(a['status']) == 'late' && clockIn != null && sched != null) ? clockIn.difference(sched).inMinutes : 0;
        final available = _available(a);
        final selected = _selected ?? _default(a);
        final inNow = clockIn != null && clockOut == null;
        final onBreak = t.brk['on_break'] == true;
        final recorded = {_Punch.timeIn: clockIn, _Punch.timeOut: clockOut, _Punch.mealStart: mealStart, _Punch.mealEnd: mealEnd};

        return GlassCard(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.access_time_rounded, color: brand, size: 28),
              const SizedBox(width: 10),
              Expanded(child: Text('Punch Clock', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
              if (shift.isNotEmpty)
                Flexible(
                  child: Text(
                    '${asStr(shift['name'])}: ${_shiftTime(shift['start_time'])} – ${_shiftTime(shift['end_time'])}',
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            Text('Logged Time:', style: Theme.of(context).textTheme.labelMedium),
            const SizedBox(height: 2),
            Text(_clockText(), style: const TextStyle(fontFamily: 'monospace', fontSize: 15, fontWeight: FontWeight.w600)),
            if (lateMin > 0) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFF1F1), border: Border.all(color: const Color(0xFFF7C9C9)), borderRadius: BorderRadius.circular(14)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.error_outline_rounded, color: Color(0xFFD64545), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Late Arrival', style: TextStyle(color: Color(0xFFB42318), fontWeight: FontWeight.w700)),
                      Text('You clocked in $lateMin min after your shift started.', style: const TextStyle(color: Color(0xFFD64545), fontSize: 12.5)),
                    ]),
                  ),
                ]),
              ),
            ],
            if (inNow) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, border: Border.all(color: const Color(0xFFE3E7F2)), borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(onBreak ? Icons.pause_circle_rounded : Icons.play_circle_outline_rounded, color: onBreak ? const Color(0xFFE09A1A) : Colors.black54),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(onBreak ? 'On break' : 'Working', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(asInt(t.brk['break_minutes_today']) > 0 ? 'Break today: ${fmtMinutes(asInt(t.brk['break_minutes_today']))}' : 'No breaks taken today', style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ),
                  OutlinedButton.icon(
                    onPressed: _acting ? null : () => _break(onBreak ? 'break-resume' : 'break-start'),
                    icon: Icon(onBreak ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18),
                    label: Text(onBreak ? 'Resume' : 'Break'),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            Text.rich(TextSpan(children: [
              TextSpan(text: '* ', style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w700)),
              const TextSpan(text: 'Punch Type:', style: TextStyle(fontWeight: FontWeight.w700)),
            ])),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.9,
              children: [
                for (final p in _Punch.values)
                  _tile(p, enabled: available.contains(p), selected: selected == p, time: recorded[p]),
              ],
            ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                flex: 3,
                child: FilledButton(
                  onPressed: _acting || selected == null || !available.contains(selected) ? null : () => _save(selected),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
                  child: _acting ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Save Punch', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  onPressed: _acting ? null : () => setState(() => _selected = null),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
                  child: const Text('Cancel'),
                ),
              ),
            ]),
          ]),
        );
      },
    );
  }

  String _shiftTime(dynamic v) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(asStr(v));
    if (m == null) return asStr(v);
    return hm12(DateTime(2000, 1, 1, int.parse(m[1]!), int.parse(m[2]!)));
  }

  Widget _tile(_Punch p, {required bool enabled, required bool selected, DateTime? time}) {
    final c = _tint[p]!;
    return Semantics(
      button: true,
      enabled: enabled,
      selected: selected,
      label: _label[p],
      child: GestureDetector(
        onTap: enabled ? () => setState(() => _selected = p) : null,
        child: Opacity(
          opacity: enabled || time != null ? 1 : 0.45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected ? brand.withValues(alpha: 0.10) : const Color(0xFFF4F5FA),
              border: Border.all(color: selected ? brand.withValues(alpha: 0.5) : const Color(0xFFE3E7F2), width: selected ? 1.5 : 1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 20, color: selected ? brand : Colors.black38),
              const SizedBox(width: 6),
              Icon(_icon[p], color: c, size: 20),
              const SizedBox(width: 6),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_label[p]!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  if (time != null) Text(hm12(time), style: TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, fontSize: 11, color: c)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
