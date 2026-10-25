import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/time/tenant_time.dart';
import '../../core/ui/fx.dart';
import '../../core/ui/kit.dart';
import '../attendance/punch_card.dart';
import '../notifications/notifications.dart';

const _pageBg = Color(0xFFF4F5FC);
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// `2026-04-25...` -> `25 Apr 2026`; empty when unparsable.
String _fmtDate(String raw) {
  final d = DateTime.tryParse(raw.length >= 10 ? raw.substring(0, 10) : raw);
  return d == null ? raw : '${d.day} ${_months[d.month - 1]} ${d.year}';
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});
  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  late Future<Map<String, dynamic>> _future = _load();

  Future<Map<String, dynamic>> _load() async {
    final res = await ref.read(authProvider.notifier).client.get('dashboard/employee-dashboard');
    return asMap(unwrap(res));
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
    await _future.catchError((_) => <String, dynamic>{});
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(authProvider).session?.userName ?? '';
    final top = MediaQuery.of(context).padding.top;
    return ColoredBox(
      color: _pageBg,
      child: Stack(children: [
        // Lavender wash behind the header; the glass panels refract it.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 300 + top,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF9A8BFF), Color(0xFFB9B0FF), Color(0xFFE4E1FF), _pageBg],
                stops: [0, 0.4, 0.8, 1],
              ),
            ),
          ),
        ),
        RefreshIndicator(
          edgeOffset: top,
          onRefresh: _reload,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, top + 14, 16, 130),
            children: [
              _header(context, name),
              const SizedBox(height: 22),
              const PunchClockCard(),
              const SizedBox(height: 16),
              FutureBuilder<Map<String, dynamic>>(
                future: _future,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: CircularProgressIndicator()));
                  }
                  if (snap.hasError) {
                    return GlassPanel(
                      child: Column(children: [
                        const Icon(Icons.cloud_off_rounded, size: 36),
                        const SizedBox(height: 8),
                        Text('${snap.error}', textAlign: TextAlign.center),
                        const SizedBox(height: 10),
                        FilledButton(onPressed: _reload, child: const Text('Retry')),
                      ]),
                    );
                  }
                  return _sections(context, snap.data!);
                },
              ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _header(BuildContext context, String name) {
    final first = name.trim();
    return Row(children: [
      Pressable(
        onTap: () => Scaffold.maybeOf(context)?.openDrawer(),
        child: Container(
          width: 54,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(colors: [Color(0xFF6D5DF6), Color(0xFF9A8BFF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: [BoxShadow(color: const Color(0xFF3B3F8F).withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 5))],
          ),
          child: Text(first.isEmpty ? '?' : first[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Hello $first', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w700, height: 1.15)),
          const Text('Welcome back again', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
        ]),
      ),
      const GlassOrb(child: NotificationBell()),
    ]);
  }

  Widget _sections(BuildContext context, Map<String, dynamic> d) {
    final sections = <Widget>[
      _requests(context, asMap(d['request_summary'])),
      _weekly(context, asMap(d['work_hours_weekly'])),
      _leave(context, asMap(d['annual_leave_usage'])),
      _wallets(context, asList(d['wallets'])),
      _todo(context, asList(d['recent_tasks'])),
      _meetings(context, asList(d['meeting_schedules'])),
      _notices(context, 'Notices', 'No notices right now', asList(d['notices']).map(asMap).where((n) => asStr(n['type']) != 'event').toList(), Icons.campaign_rounded),
      _quickActions(context),
      _notices(context, 'Announcements', 'No upcoming events', asList(d['notices']).map(asMap).where((n) => asStr(n['type']) == 'event').toList(), Icons.celebration_rounded),
      _activities(context, d),
    ];
    return Column(children: [
      for (var i = 0; i < sections.length; i++)
        Padding(padding: const EdgeInsets.only(bottom: 16), child: FadeSlideIn(index: i, child: sections[i])),
    ]);
  }

  // Current leave / punch / overtime requests awaiting a decision.
  Widget _requests(BuildContext context, Map<String, dynamic> s) {
    const kinds = [
      ('leave_requests', 'Leave', '/leave-request', Icons.beach_access_rounded, Color(0xFF2563EB)),
      ('punch_requests', 'Punch', '/punch-request', Icons.touch_app_rounded, Color(0xFFE5484D)),
      ('overtime_requests', 'Overtime', '/overtime-request', Icons.more_time_rounded, Color(0xFFF08A24)),
    ];
    return Row(children: [
      for (var i = 0; i < kinds.length; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: Pressable(
            onTap: () => context.go(kinds[i].$3),
            child: GlassPanel(
              radius: 16,
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(kinds[i].$4, color: kinds[i].$5, size: 22),
                const SizedBox(height: 8),
                _CountUp(asInt(asMap(s[kinds[i].$1])['pending'])),
                Text('${kinds[i].$2} pending', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: kMuted)),
              ]),
            ),
          ),
        ),
      ],
    ]);
  }

  Widget _card(Widget header, Widget body) => GlassPanel(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [header, const SizedBox(height: 14), body]),
      );

  /// The backend sends LAST week (Mon-Sun, tenant timezone), split into regular
  /// (scheduled time covered) and extra (beyond schedule) minutes; the web
  /// dashboard labels it "Last week" and so does this card.
  Widget _weekly(BuildContext context, Map<String, dynamic> w) {
    final days = asList(w['days']).map(asMap).toList();
    if (days.isEmpty) return const SizedBox.shrink();
    int reg(Map<String, dynamic> d) => asInt(d['regular_minutes']);
    int extra(Map<String, dynamic> d) => asInt(d['extra_minutes']);
    int tot(Map<String, dynamic> d) => reg(d) + extra(d);
    final maxM = days.map(tot).fold<int>(1, (a, b) => b > a ? b : a);
    final totalReg = days.fold<int>(0, (a, d) => a + reg(d));
    final totalExtra = days.fold<int>(0, (a, d) => a + extra(d));
    String day(String raw) {
      final d = DateTime.tryParse(raw);
      return d == null ? '' : '${d.day} ${_months[d.month - 1]}';
    }

    final range = asStr(w['week_start']).isEmpty ? 'Last week' : 'Last week · ${day(asStr(w['week_start']))} – ${day(asStr(w['week_end']))}';
    const regularColor = Color(0xFF6D5DF6);
    const extraColor = Color(0xFFF08A24);
    Widget legend(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 5),
          Text(t, style: const TextStyle(fontSize: 11.5, color: kMuted, fontWeight: FontWeight.w600)),
        ]);
    return _card(
      SectionHeader('Work Hours', subtitle: '$range · ${fmtMinutes(totalReg + totalExtra)} worked'),
      Column(children: [
        SizedBox(
          height: 150,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final d in days)
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text(tot(d) == 0 ? '' : fmtMinutes(tot(d)), style: const TextStyle(fontSize: 9.5, color: kMuted, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: tot(d) / maxM),
                    duration: const Duration(milliseconds: 800),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) {
                      final h = 84 * v; // full height of the tallest day
                      final share = tot(d) == 0 ? 0.0 : reg(d) / tot(d);
                      return Container(
                        width: double.infinity,
                        height: tot(d) == 0 ? 3 : h.clamp(6, 84),
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: tot(d) == 0 ? const Color(0xFFE3E5F2) : null),
                        clipBehavior: Clip.antiAlias,
                        child: tot(d) == 0
                            ? null
                            : Column(children: [
                                if (extra(d) > 0) Expanded(flex: ((1 - share) * 1000).round().clamp(1, 1000), child: const ColoredBox(color: extraColor, child: SizedBox.expand())),
                                if (reg(d) > 0) Expanded(flex: (share * 1000).round().clamp(1, 1000), child: const ColoredBox(color: regularColor, child: SizedBox.expand())),
                              ]),
                      );
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(asStr(d['label']), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: kInk)),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          legend(regularColor, 'Regular ${fmtMinutes(totalReg)}'),
          const SizedBox(width: 16),
          legend(extraColor, 'Extra ${fmtMinutes(totalExtra)}'),
        ]),
      ]),
    );
  }

  Widget _leave(BuildContext context, Map<String, dynamic> l) {
    if (l.isEmpty || l['entitlement_days'] == null) return const SizedBox.shrink();
    final used = asDouble(l['used_days']);
    final ent = asDouble(l['entitlement_days']);
    final frac = ent > 0 ? (used / ent).clamp(0.0, 1.0) : 0.0;
    String n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
    return Pressable(
      onTap: () => context.go('/leave-request'),
      child: _card(
        SectionHeader(asStr(l['leave_type']).isEmpty ? 'Annual Leave' : asStr(l['leave_type']), subtitle: '${n(used)} of ${n(ent)} days used'),
        Column(children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: frac),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(value: v, minHeight: 10, backgroundColor: const Color(0xFFE9EAF7), valueColor: const AlwaysStoppedAnimation(Color(0xFF6D5DF6))),
            ),
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('${n(used)} used', style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w600)),
            Text('${n((ent - used).clamp(0, ent))} left', style: const TextStyle(fontSize: 12.5, color: kInk, fontWeight: FontWeight.w700)),
          ]),
        ]),
      ),
    );
  }

  Widget _wallets(BuildContext context, List<dynamic> ws) {
    if (ws.isEmpty) return const SizedBox.shrink();
    return _card(
      SectionHeader('Time Wallets', onViewAll: () => context.go('/time-wallet')),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final w in ws.map(asMap))
          SizedBox(
            width: (MediaQuery.of(context).size.width - 32 - 32 - 10) / 2,
            child: InnerTile(
              onTap: () => context.go('/time-wallet'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(asStr(w['type']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('${asStr(w['balance'])} ${asStr(w['currency_type'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, color: kInk, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _todo(BuildContext context, List<dynamic> tasks) {
    final today = tenantToday(ref.read(authProvider).session!);
    final rows = tasks.map(asMap).take(3).toList();
    return _card(
      SectionHeader('To-Do List', onViewAll: () => context.go('/projects')),
      rows.isEmpty
          ? const _Empty('Nothing to do. Enjoy!')
          : Column(children: [
              for (final t in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Builder(builder: (_) {
                    final done = const ['completed', 'done'].contains(asStr(t['status']).toLowerCase());
                    final due = asStr(t['due_date']);
                    final dueText = due.isEmpty ? asStr(asMap(t['project'])['name']) : (due.startsWith(today) ? 'Due Today' : 'Due ${_fmtDate(due)}');
                    return InnerTile(
                      onTap: () => context.go('/projects'),
                      child: Row(children: [
                        Icon(done ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: done ? kGreen : const Color(0xFFB8BDD0), size: 26),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(asStr(t['title']),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk, decoration: done ? TextDecoration.lineThrough : null)),
                            if (dueText.isNotEmpty) Text(dueText, style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w500)),
                          ]),
                        ),
                      ]),
                    );
                  }),
                ),
            ]),
    );
  }

  Widget _meetings(BuildContext context, List<dynamic> items) {
    final s = ref.read(authProvider).session!;
    final today = tenantToday(s);
    final rows = items.map(asMap).take(3).toList();
    return _card(
      SectionHeader('Upcoming Meeting', subtitle: 'Your schedule for the day', onViewAll: () => context.go('/meetings')),
      rows.isEmpty
          ? const _Empty('No meetings scheduled')
          : Column(children: [
              for (final m in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Builder(builder: (_) {
                    final start = displayWall(asStr(m['start_time']), s);
                    final end = start?.add(Duration(minutes: asInt(m['duration'])));
                    final link = asStr(m['meeting_link']);
                    final n = asInt(m['attendee_count']);
                    final onDay = start != null && ymd(start) == today;
                    return InnerTile(
                      padding: const EdgeInsets.all(14),
                      onTap: () => context.go('/meetings'),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: const BoxDecoration(color: kBlue, shape: BoxShape.circle),
                            child: const Icon(Icons.videocam_rounded, color: Colors.white, size: 19),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Text(asStr(m['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: kInk))),
                          if (n > 0) _Avatars(n),
                        ]),
                        const SizedBox(height: 12),
                        Row(children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                const Icon(Icons.schedule_rounded, size: 16, color: kMuted),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    start == null ? '--' : '${onDay ? '' : '${start.day} ${_months[start.month - 1]} · '}${hm12(start)} - ${hm12(end!)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                          const Spacer(),
                          if (link.isNotEmpty)
                            Pressable(
                              onTap: () async {
                                final uri = Uri.tryParse(link);
                                if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                                  if (context.mounted) toast(context, 'Cannot open meeting link', error: true);
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                                decoration: BoxDecoration(color: kBlue, borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: kBlue.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))]),
                                child: const Text('Join Meet', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
                              ),
                            ),
                        ]),
                      ]),
                    );
                  }),
                ),
            ]),
    );
  }

  Widget _notices(BuildContext context, String title, String empty, List<Map<String, dynamic>> rows, IconData icon) {
    return _card(
      SectionHeader(title, onViewAll: () => context.go('/notices')),
      rows.isEmpty
          ? _Empty(empty)
          : Column(children: [
              for (final n in rows.take(3))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InnerTile(
                    onTap: () => context.go('/notices'),
                    child: Row(children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(color: const Color(0xFF6D5DF6).withValues(alpha: 0.12), shape: BoxShape.circle),
                        child: Icon(icon, size: 19, color: const Color(0xFF6D5DF6)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(asStr(n['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: kInk)),
                          Text(_fmtDate(asStr(n['date'])), style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w500)),
                        ]),
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }

  Widget _quickActions(BuildContext context) {
    const actions = [
      ('Leave Balance', Icons.account_balance_wallet_outlined, '/time-wallet'),
      ('Leave Request', Icons.event_available_outlined, '/leave-request'),
      ('My Attendance', Icons.person_add_alt_outlined, '/attendance'),
      ('Punch Request', Icons.fingerprint_rounded, '/punch-request'),
    ];
    return _card(
      const SectionHeader('Quick Action'),
      GridView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12, mainAxisExtent: 112),
        children: [
          for (final a in actions)
            InnerTile(
              padding: const EdgeInsets.all(14),
              onTap: () => context.go(a.$3),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Icon(a.$2, color: kBlue, size: 28),
                Text(a.$1, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk)),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _activities(BuildContext context, Map<String, dynamic> d) {
    final items = <({IconData icon, String title, String sub, String route})>[
      for (final t in asList(d['recent_tasks']).map(asMap).take(3))
        (icon: Icons.task_alt_rounded, title: asStr(t['title']), sub: 'Task · ${asStr(asMap(t['project'])['name'])} · ${asStr(t['status'])}', route: '/projects'),
      for (final p in asList(d['recent_projects']).map(asMap).take(2))
        (icon: Icons.view_kanban_rounded, title: asStr(p['name']), sub: 'Project · ${asInt(p['progress'])}% done', route: '/projects'),
      for (final n in asList(d['recent_notes']).map(asMap).take(2))
        (icon: Icons.menu_book_rounded, title: asStr(n['title']), sub: 'Note · ${asStr(n['type'])}', route: '/notebook'),
    ];
    return _card(
      const SectionHeader('Recent Activities'),
      items.isEmpty
          ? const _Empty('No recent activity')
          : Column(children: [
              for (final it in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InnerTile(
                    onTap: () => context.go(it.route),
                    child: Row(children: [
                      Icon(it.icon, color: kBlue, size: 24),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: kInk)),
                          Text(it.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w500)),
                        ]),
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text, style: const TextStyle(color: kMuted, fontWeight: FontWeight.w500)),
      );
}

/// Overlapping attendee bubbles with a "+N" overflow, like the design.
class _Avatars extends StatelessWidget {
  const _Avatars(this.count);
  final int count;
  @override
  Widget build(BuildContext context) {
    const colors = [Color(0xFF9A8BFF), Color(0xFF7FB8F5), Color(0xFFF2A98B)];
    final shown = count.clamp(0, 3);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 26.0 + (shown - 1) * 18,
        height: 28,
        child: Stack(children: [
          for (var i = 0; i < shown; i++)
            Positioned(
              left: i * 18.0,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
                child: const Icon(Icons.person_rounded, size: 15, color: Colors.white),
              ),
            ),
        ]),
      ),
      if (count > 3) Padding(padding: const EdgeInsets.only(left: 6), child: Text('+${count - 3}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: kInk))),
    ]);
  }
}

/// Counter that rolls up from 0 on first show.
class _CountUp extends StatelessWidget {
  const _CountUp(this.value);
  final int value;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.toDouble()),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => Text('${v.round()}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kInk, height: 1.05)),
      );
}
