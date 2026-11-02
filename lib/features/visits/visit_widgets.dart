import 'package:flutter/material.dart';

import '../../core/auth/auth_state.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';

/// The server stamps visit times as the tenant's wall clock (no zone suffix); this
/// turns them into the real UTC instant. Text that carries a zone is parsed as-is.
DateTime? utcOf(dynamic v, Session session) {
  var s = '${v ?? ''}'.trim();
  if (s.length < 16) return null;
  if (RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(s)) return DateTime.tryParse(s.replaceFirst(' ', 'T'))?.toUtc();
  return wallToInstant(s, session.tenantTimezone);
}

/// A real instant on the clock the employee sees everywhere else in the app.
DateTime shown(DateTime utc, Session s) {
  final zone = (s.employeeTimezone ?? '').isNotEmpty ? s.employeeTimezone! : s.tenantTimezone;
  return instantInZone(utc, zone);
}

String clock(DateTime? utc, Session s, {bool seconds = false}) => utc == null ? '--' : hm12(shown(utc, s), seconds: seconds);

String dayLabel(DateTime? utc, Session s) {
  if (utc == null) return '--';
  final d = shown(utc, s);
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}

String distanceLabel(num meters) => meters >= 1000 ? '${(meters / 1000).toStringAsFixed(meters >= 10000 ? 1 : 2)} km' : '${meters.round()} m';

String durationLabel(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '${m}m';
  return '${h}h ${two(m)}m';
}

({String label, IconData icon, Color color}) eventInfo(String event) => switch (event) {
      'start' => (label: 'Visit started', icon: Icons.play_arrow_rounded, color: kGreen),
      'end' => (label: 'Visit ended', icon: Icons.flag_rounded, color: kInk),
      'offline' => (label: 'Lost internet', icon: Icons.wifi_off_rounded, color: kAmber),
      'online' => (label: 'Internet back', icon: Icons.wifi_rounded, color: kGreen),
      'gps_off' => (label: 'Location turned off', icon: Icons.location_off_rounded, color: kRed),
      'gps_on' => (label: 'Location turned on', icon: Icons.location_on_rounded, color: kGreen),
      'permission_denied' => (label: 'Location permission removed', icon: Icons.block_rounded, color: kRed),
      'permission_granted' => (label: 'Location permission restored', icon: Icons.verified_user_rounded, color: kGreen),
      'battery_low' => (label: 'Battery low', icon: Icons.battery_alert_rounded, color: kAmber),
      'battery_critical' => (label: 'Battery critical', icon: Icons.battery_0_bar_rounded, color: kRed),
      'charging_started' => (label: 'Charger connected', icon: Icons.battery_charging_full_rounded, color: kGreen),
      'charging_stopped' => (label: 'Charger removed', icon: Icons.battery_std_rounded, color: kMuted),
      'app_background' => (label: 'App sent to background', icon: Icons.visibility_off_rounded, color: kMuted),
      'app_foreground' => (label: 'App opened again', icon: Icons.visibility_rounded, color: kBlue),
      'tracking_resumed' => (label: 'Tracking resumed', icon: Icons.restart_alt_rounded, color: kBlue),
      _ => (label: event.replaceAll('_', ' '), icon: Icons.circle, color: kMuted),
    };

IconData batteryIcon(int? level, bool? charging) {
  if (charging == true) return Icons.battery_charging_full_rounded;
  final l = level ?? 100;
  if (l <= 10) return Icons.battery_0_bar_rounded;
  if (l <= 25) return Icons.battery_2_bar_rounded;
  if (l <= 50) return Icons.battery_4_bar_rounded;
  if (l <= 75) return Icons.battery_5_bar_rounded;
  return Icons.battery_full_rounded;
}

Color batteryColor(int? level, bool? charging) {
  if (charging == true) return kGreen;
  final l = level ?? 100;
  return l <= 5 ? kRed : (l <= 20 ? kAmber : kGreen);
}

/// A small labelled value with an icon, used in the health grid and stat rows.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.icon, required this.label, required this.value, this.color = kInk, this.sub});
  final IconData icon;
  final String label, value;
  final String? sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: kTile, borderRadius: BorderRadius.circular(16), border: Border.all(color: kTileBorder)),
      child: Row(children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, size: 19, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: const TextStyle(color: kMuted, fontSize: 11.5, fontWeight: FontWeight.w600)),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color == kInk ? kInk : color, fontSize: 14.5, fontWeight: FontWeight.w800)),
            if (sub != null) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 11)),
          ]),
        ),
      ]),
    );
  }
}
