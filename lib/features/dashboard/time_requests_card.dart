import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/json.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';

const _wallets = <String, ({String label, IconData icon, Color color})>{
  'annual_leave': (label: 'Annual Leave', icon: Icons.beach_access_rounded, color: Color(0xFF2563EB)),
  'sick_leave': (label: 'Sick Leave', icon: Icons.medical_services_rounded, color: Color(0xFFE5484D)),
  'comp_time': (label: 'Overtime (Comp)', icon: Icons.more_time_rounded, color: Color(0xFFF08A24)),
};

/// Annual-leave bar, pending chips and recent requests. Flip to true to restore.
const _showDetails = false;

const _pending = Color(0xFFE09A1A);
const _rejected = Color(0xFFE5484D);

/// One card for time you hold and what you asked for: wallet balances (tap to
/// open the matching request screen), annual-leave use, pending counts per
/// request type, and the 5 most recent leave / punch / overtime requests.
/// All wallet figures arrive in minutes and are shown as hours.
class TimeRequestsCard extends ConsumerStatefulWidget {
  const TimeRequestsCard({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  ConsumerState<TimeRequestsCard> createState() => _TimeRequestsCardState();
}

class _TimeRequestsCardState extends ConsumerState<TimeRequestsCard> {
  late Future<List<_Recent>> _recent = _loadRecent();

  Future<List<_Recent>> _loadRecent() async {
    final id = ref.session.employeeId;
    if (id == null) return const [];
    Future<List<_Recent>> one(String path, String kind, String route) async {
      try {
        final res = await ref.api.get(path, query: {'page': 1, 'limit': 5, 'per_page': 5});
        return parsePage(res).rows.take(5).map((r) => _Recent(kind, route, r)).toList();
      } catch (_) {
        return const [];
      }
    }

    final all = (await Future.wait([
      one('employees/$id/leave-requests', 'leave', '/leave-request'),
      one('employee/$id/punch-requests', 'punch', '/punch-request'),
      one('employee/$id/overtime-requests', 'overtime', '/overtime-request'),
    ]))
        .expand((e) => e)
        .toList()
      ..sort((a, b) => b.created.compareTo(a.created));
    return all.take(5).toList();
  }

  @override
  void didUpdateWidget(covariant TimeRequestsCard old) {
    super.didUpdateWidget(old);
    if (_showDetails && !identical(old.data, widget.data)) _recent = _loadRecent(); // pull-to-refresh
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final wallets = asList(data['wallets']).map(asMap).toList();
    final total = wallets.fold<double>(0, (a, w) => a + asDouble(w['balance']));
    final annual = asMap(data['annual_leave_usage']);
    final summary = asMap(data['request_summary']);

    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader('Time Balance & Requests', subtitle: 'Tap a balance to open its requests', onViewAll: () => context.go('/time-wallet')),
        const SizedBox(height: 14),
        _total(total, wallets.length),
        if (wallets.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            for (var i = 0; i < wallets.length && i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _wallet(context, wallets[i])),
            ],
          ]),
        ],
        if (!_showDetails) const SizedBox(height: 4),
        if (_showDetails) ...[
        if (annual.isNotEmpty && annual['entitlement_days'] != null) ...[
          const SizedBox(height: 14),
          _annual(annual),
        ],
        const SizedBox(height: 14),
        Row(children: [
          _chip(context, 'Leave', Icons.beach_access_rounded, const Color(0xFF2563EB), '/leave-request', asMap(summary['leave_requests'])),
          const SizedBox(width: 8),
          _chip(context, 'Punch', Icons.touch_app_rounded, const Color(0xFF6D5DF6), '/punch-request', asMap(summary['punch_requests'])),
          const SizedBox(width: 8),
          _chip(context, 'Overtime', Icons.more_time_rounded, const Color(0xFFF08A24), '/overtime-request', asMap(summary['overtime_requests'])),
        ]),
        const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1, color: Color(0xFFEDEFF7))),
        const Text('Recent requests', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk)),
        const SizedBox(height: 8),
        FutureBuilder<List<_Recent>>(
          future: _recent,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))));
            }
            final rows = snap.data ?? const [];
            if (rows.isEmpty) {
              return const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('No requests yet', style: TextStyle(color: kMuted, fontWeight: FontWeight.w600)));
            }
            return Column(children: [for (final r in rows) _recentRow(context, r)]);
          },
        ),
        const SizedBox(height: 4),
        ],
      ]),
    );
  }

  /// Compact "Leave / 2 pending" shortcut into a request screen.
  Widget _chip(BuildContext context, String label, IconData icon, Color c, String route, Map<String, dynamic> s) {
    final pending = asInt(s['pending']);
    return Expanded(
      child: InnerTile(
        onTap: () => context.go(route),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 15, color: c),
            const SizedBox(width: 4),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: kInk))),
          ]),
          const SizedBox(height: 2),
          Text(pending > 0 ? '$pending pending' : 'None pending', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pending > 0 ? _pending : kMuted)),
        ]),
      ),
    );
  }

  Widget _recentRow(BuildContext context, _Recent r) {
    final (icon, color) = switch (r.kind) {
      'leave' => (Icons.beach_access_rounded, const Color(0xFF2563EB)),
      'punch' => (Icons.touch_app_rounded, const Color(0xFF6D5DF6)),
      _ => (Icons.more_time_rounded, const Color(0xFFF08A24)),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.go(r.route),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Container(width: 34, height: 34, decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)), child: Icon(icon, size: 18, color: color)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: kInk)),
              Text(r.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w500)),
            ]),
          ),
          const SizedBox(width: 8),
          StatusChip(asStr(r.row['status'])),
        ]),
      ),
    );
  }

  Widget _total(double minutes, int count) {
    final negative = minutes < 0;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(colors: negative ? const [Color(0xFFE5484D), Color(0xFFF08A8A)] : const [Color(0xFF6D5DF6), Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
        boxShadow: [BoxShadow(color: (negative ? const Color(0xFFE5484D) : const Color(0xFF6D5DF6)).withValues(alpha: 0.32), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      child: Row(children: [
        Container(width: 46, height: 46, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 24)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Total Balance', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: minutes),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (_, v, _) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(fmtDuration(v), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, height: 1.1))),
            ),
            Text(count == 0 ? 'No wallets yet' : 'Across $count wallet${count == 1 ? '' : 's'}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500)),
          ]),
        ),
      ]),
    );
  }

  Widget _wallet(BuildContext context, Map<String, dynamic> w) {
    final meta = _wallets[asStr(w['type'])] ?? (label: asStr(w['type']).replaceAll('_', ' '), icon: Icons.schedule_rounded, color: const Color(0xFF6B7391));
    final balance = asDouble(w['balance']);
    final allocation = asDouble(w['monthly_allocation']);
    final route = switch (asStr(w['type'])) { 'comp_time' => '/overtime-request', 'annual_leave' || 'sick_leave' => '/leave-request', _ => '/time-wallet' };
    return InnerTile(
      onTap: () => context.go(route),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 26, height: 26, decoration: BoxDecoration(color: meta.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(9)), child: Icon(meta.icon, size: 15, color: meta.color)),
          const SizedBox(width: 6),
          Expanded(child: Text(meta.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: kMuted, fontWeight: FontWeight.w700, height: 1.15))),
        ]),
        const SizedBox(height: 8),
        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(fmtDuration(balance), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: balance < 0 ? _rejected : kInk))),
        const SizedBox(height: 2),
        Text(
          asStr(w['type']) == 'comp_time' ? 'Earned from overtime' : (allocation > 0 ? '+${fmtDuration(allocation)} / month' : 'No accrual'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 10.5, color: kMuted, fontWeight: FontWeight.w500),
        ),
      ]),
    );
  }

  Widget _annual(Map<String, dynamic> l) {
    final used = asDouble(l['used_days']);
    final ent = asDouble(l['entitlement_days']);
    final frac = ent > 0 ? (used / ent).clamp(0.0, 1.0) : 0.0;
    String n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(asStr(l['leave_type']).isEmpty ? 'Annual leave used this year' : '${asStr(l['leave_type'])} used this year', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: kInk))),
        Text('${n(used)} / ${n(ent)} days', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: kInk)),
      ]),
      const SizedBox(height: 6),
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: frac),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: v, minHeight: 8, backgroundColor: const Color(0xFFE9EAF7), valueColor: const AlwaysStoppedAnimation(Color(0xFF6D5DF6)))),
      ),
      const SizedBox(height: 4),
      Text('${n((ent - used).clamp(0, ent).toDouble())} days left', style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w600)),
    ]);
  }
}

class _Recent {
  _Recent(this.kind, this.route, this.row);
  final String kind, route;
  final Map<String, dynamic> row;

  String get created => asStr(row['created_at']);

  static const _punch = {'clock_in': 'Clock in', 'clock_out': 'Clock out', 'meal_start': 'Meal start', 'meal_end': 'Meal end'};
  static String _d(dynamic v) => asStr(v).split(' ').first.split('T').first;
  static String _t(dynamic v) {
    final s = asStr(v);
    final m = RegExp(r'(\d{2}):(\d{2})').firstMatch(s.length > 8 ? s.substring(11) : s);
    return m == null ? '' : '${m[1]}:${m[2]}';
  }

  String get title {
    switch (kind) {
      case 'leave':
        final t = asMap(row['leaveType'] ?? row['leave_type']);
        return asStr(t['name']).isEmpty ? 'Leave request' : asStr(t['name']);
      case 'punch':
        return _punch[asStr(row['request_type'])] ?? 'Punch request';
      default:
        return 'Overtime request';
    }
  }

  String get subtitle {
    switch (kind) {
      case 'leave':
        final s = _d(row['start_date']), e = _d(row['end_date']);
        return s == e ? s : '$s → $e';
      case 'punch':
        return '${_d(row['requested_date'])} at ${_t(row['requested_time'])}'.trim();
      default:
        return '${_d(row['date'])}  ${_t(row['start_time'])}-${_t(row['end_time'])}'.trim();
    }
  }
}
