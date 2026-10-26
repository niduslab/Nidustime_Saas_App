import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/json.dart';
import '../../core/ui/fx.dart';

const _wallets = <String, ({String label, IconData icon, Color color})>{
  'annual_leave': (label: 'Annual Leave', icon: Icons.beach_access_rounded, color: Color(0xFF2563EB)),
  'sick_leave': (label: 'Sick Leave', icon: Icons.medical_services_rounded, color: Color(0xFFE5484D)),
  'comp_time': (label: 'Overtime (Comp)', icon: Icons.more_time_rounded, color: Color(0xFFF08A24)),
};

const _approved = Color(0xFF2E9E5B);
const _pending = Color(0xFFE09A1A);
const _rejected = Color(0xFFE5484D);

/// One professional card for everything about time you hold and time you asked
/// for: wallet balances in hours with a total, annual-leave use, and the
/// approved / pending / rejected state of leave, punch and overtime requests.
/// All wallet figures arrive in minutes and are shown as hours.
class TimeRequestsCard extends StatelessWidget {
  const TimeRequestsCard({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final wallets = asList(data['wallets']).map(asMap).toList();
    final total = wallets.fold<double>(0, (a, w) => a + asDouble(w['balance']));
    final annual = asMap(data['annual_leave_usage']);
    final summary = asMap(data['request_summary']);

    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader('Time Balance & Requests', subtitle: 'Balances in hours, requests by status', onViewAll: () => context.go('/time-wallet')),
        const SizedBox(height: 14),
        _total(total, wallets.length),
        if (wallets.isNotEmpty) ...[
          const SizedBox(height: 10),
          Row(children: [
            for (var i = 0; i < wallets.length && i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _wallet(wallets[i])),
            ],
          ]),
        ],
        if (annual.isNotEmpty && annual['entitlement_days'] != null) ...[
          const SizedBox(height: 14),
          _annual(annual),
        ],
        const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1, color: Color(0xFFEDEFF7))),
        const Text('Requests', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kInk)),
        const SizedBox(height: 10),
        _request(context, 'Leave Requests', Icons.beach_access_rounded, const Color(0xFF2563EB), '/leave-request', asMap(summary['leave_requests'])),
        const SizedBox(height: 10),
        _request(context, 'Punch Requests', Icons.touch_app_rounded, const Color(0xFF6D5DF6), '/punch-request', asMap(summary['punch_requests'])),
        const SizedBox(height: 10),
        _request(context, 'Overtime Requests', Icons.more_time_rounded, const Color(0xFFF08A24), '/overtime-request', asMap(summary['overtime_requests'])),
        const SizedBox(height: 4),
      ]),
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

  Widget _wallet(Map<String, dynamic> w) {
    final meta = _wallets[asStr(w['type'])] ?? (label: asStr(w['type']).replaceAll('_', ' '), icon: Icons.schedule_rounded, color: const Color(0xFF6B7391));
    final balance = asDouble(w['balance']);
    final allocation = asDouble(w['monthly_allocation']);
    return InnerTile(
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

  Widget _request(BuildContext context, String title, IconData icon, Color c, String route, Map<String, dynamic> s) {
    Widget stat(String label, dynamic v, Color color) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
            child: Column(children: [
              Text('${asInt(v)}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color, height: 1.1)),
              Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: color.withValues(alpha: 0.9))),
            ]),
          ),
        );
    return InnerTile(
      onTap: () => context.go(route),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(children: [
        Row(children: [
          Container(width: 30, height: 30, decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)), child: Icon(icon, size: 17, color: c)),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: kInk))),
          const Icon(Icons.chevron_right_rounded, color: kMuted, size: 20),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          stat('Approved', s['approved'], _approved),
          const SizedBox(width: 6),
          stat('Pending', s['pending'], _pending),
          const SizedBox(width: 6),
          stat('Rejected', s['disapproved'], _rejected),
        ]),
      ]),
    );
  }
}
