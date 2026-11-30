import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/loader.dart';
import '../dashboard/work_hours_card.dart';

/// The dashboard's Work Hours card for any week: starts on this week, swipe
/// right (or tap the arrow) to go back one week at a time, swipe left to return.
class WeeklyHoursPager extends ConsumerStatefulWidget {
  const WeeklyHoursPager({super.key});
  @override
  ConsumerState<WeeklyHoursPager> createState() => _WeeklyHoursPagerState();
}

class _WeeklyHoursPagerState extends ConsumerState<WeeklyHoursPager> {
  static const _maxBack = 52;
  int _back = 0; // 0 = this week, 1 = last week, ...
  bool _older = true; // direction of the last move, for the slide animation
  final Map<int, Future<Map<String, dynamic>>> _cache = {};

  Future<Map<String, dynamic>> _week(int back) => _cache.putIfAbsent(back, () async {
        try {
          final res = await ref.read(authProvider.notifier).client.get('dashboard/employee-work-hours', query: {'week_offset': back == 0 ? 0 : -back}); // plain `-back` sends "-0" on web
          return asMap(unwrap(res));
        } catch (e) {
          _cache.remove(back); // let a retry hit the network again
          rethrow;
        }
      });

  void _go(int to) {
    if (to < 0 || to > _maxBack || to == _back) return;
    HapticFeedback.selectionClick();
    setState(() {
      _older = to > _back;
      _back = to;
    });
    // Warm the neighbour so the next swipe is instant.
    if (to + 1 <= _maxBack) _week(to + 1).catchError((_) => <String, dynamic>{});
  }

  String get _label => _back == 0 ? 'This week' : (_back == 1 ? 'Last week' : '$_back weeks ago');

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v > 250) _go(_back + 1); // finger moved right: older week
        if (v < -250) _go(_back - 1); // finger moved left: newer week
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Previous week',
            onPressed: _back >= _maxBack ? null : () => _go(_back + 1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(child: Text('Swipe for other weeks', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w600))),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Next week',
            onPressed: _back <= 0 ? null : () => _go(_back - 1),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ]),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, anim) {
            final incoming = child.key == ValueKey<int>(_back);
            // Going older: new week enters from the left; going newer: from the right.
            final from = incoming ? (_older ? const Offset(-0.25, 0) : const Offset(0.25, 0)) : (_older ? const Offset(0.25, 0) : const Offset(-0.25, 0));
            return FadeTransition(opacity: anim, child: SlideTransition(position: Tween(begin: from, end: Offset.zero).animate(anim), child: child));
          },
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, children: [...previous, ?current]),
          child: KeyedSubtree(
            key: ValueKey<int>(_back),
            child: FutureBuilder<Map<String, dynamic>>(
              future: _week(_back),
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const GlassPanel(child: SizedBox(height: 220, child: Center(child: AppLoader())));
                }
                if (snap.hasError) {
                  final msg = snap.error is ApiException ? (snap.error as ApiException).message : '${snap.error}';
                  return GlassPanel(
                    child: Column(children: [
                      const Icon(Icons.cloud_off_rounded, color: kMuted),
                      const SizedBox(height: 8),
                      Text(msg, textAlign: TextAlign.center),
                      const SizedBox(height: 8),
                      FilledButton(onPressed: () => setState(() {}), child: const Text('Retry')),
                    ]),
                  );
                }
                final week = snap.data ?? const <String, dynamic>{};
                if (asList(week['days']).isEmpty) {
                  return const GlassPanel(child: SizedBox(height: 80, child: Center(child: Text('No data for this week', style: TextStyle(color: kMuted)))));
                }
                return WorkHoursCard(week: week, label: _label);
              },
            ),
          ),
        ),
      ]),
    );
  }
}
