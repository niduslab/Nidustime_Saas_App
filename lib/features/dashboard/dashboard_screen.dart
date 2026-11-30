import '../../core/ui/reveal.dart';
import '../../core/ui/loader.dart';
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
import 'month_calendar.dart';
import 'time_requests_card.dart';
import 'work_hours_card.dart';
import '../profile/profile.dart';
import '../workspace/notebook_screen.dart';
import '../workspace/projects_screen.dart' show openProjectDetail;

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
    ref.invalidate(profileProvider); // picks up a changed timezone too
    setState(() => _future = _load());
    await _future.catchError((_) => <String, dynamic>{});
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(authProvider).session?.userName ?? '';
    final top = MediaQuery.of(context).padding.top;
    return RefreshOnReveal(onReveal: _reload, child: _body(context, name, top));
  }

  Widget _body(BuildContext context, String name, double top) {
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
                  if (snap.connectionState != ConnectionState.done && !snap.hasData) {
                    return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: AppLoader()));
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
    return Row(children: [
      Pressable(onTap: () => context.go('/profile'), child: const UserAvatar(size: 54)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Hello ${name.trim()}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w700, height: 1.15)),
          const Text('Welcome back again', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
        ]),
      ),
      const GlassOrb(child: NotificationBell()),
    ]);
  }

  Widget _sections(BuildContext context, Map<String, dynamic> d) {
    final sections = <Widget>[
      _quickActions(context),
      TimeRequestsCard(data: d),
      _recentProjects(context, asList(d['recent_projects'])),
      _meetings(context, asList(d['meeting_schedules'])),
      _notices(context, 'Notices & Events', 'No notices or events right now', (asList(d['notices']).map(asMap).toList()..sort((a, b) => asStr(b['date']).compareTo(asStr(a['date'])))).take(3).toList(), Icons.campaign_rounded),
      _notebook(context, asList(d['recent_notes'])),
      MonthCalendarCard(data: d),
    ];
    return Column(children: [
      for (var i = 0; i < sections.length; i++)
        Padding(padding: const EdgeInsets.only(bottom: 16), child: FadeSlideIn(index: i, child: sections[i])),
    ]);
  }

  Widget _card(Widget header, Widget body) => GlassPanel(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [header, const SizedBox(height: 14), body]),
      );

  Widget _recentProjects(BuildContext context, List<dynamic> projects) {
    final today = tenantToday(ref.read(authProvider).session!);
    final rows = projects.map(asMap).take(3).toList();
    Color prioColor(String p) => switch (p) {
          'urgent' => kRed,
          'high' => kAmber,
          'medium' => kBlue,
          'low' => kGreen,
          _ => kMuted,
        };
    return _card(
      SectionHeader('Recent Projects', onViewAll: () => context.go('/projects')),
      rows.isEmpty
          ? const _Empty('No projects yet')
          : Column(children: [
              for (final p in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Builder(builder: (_) {
                    final due = asStr(p['due_date']);
                    final dueText = due.isEmpty ? 'No deadline' : (due.startsWith(today) ? 'Due Today' : 'Due ${_fmtDate(due)}');
                    final prio = asStr(p['priority']).toLowerCase();
                    final progress = (asDouble(p['progress']) / 100).clamp(0.0, 1.0);
                    return InnerTile(
                      onTap: () => openProjectDetail(context, p),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(asStr(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: kInk))),
                          if (prio.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(prio[0].toUpperCase() + prio.substring(1), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: prioColor(prio))),
                          ],
                        ]),
                        const SizedBox(height: 2),
                        Text(dueText, style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(value: progress, minHeight: 6, color: kGreen, backgroundColor: const Color(0xFFE3E6EF)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text('${(progress * 100).round()}%', style: const TextStyle(fontSize: 12, color: kMuted, fontWeight: FontWeight.w600)),
                        ]),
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
                            decoration: BoxDecoration(color: link.isNotEmpty ? kBlue : kBlue.withValues(alpha: 0.12), shape: BoxShape.circle),
                            child: Icon(link.isNotEmpty ? Icons.videocam_rounded : Icons.apartment_rounded, color: link.isNotEmpty ? Colors.white : kBlue, size: 19),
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
                          if (link.isEmpty)
                            const Text('offline', style: TextStyle(color: kInk, fontWeight: FontWeight.w600, fontSize: 13.5))
                          else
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
                        child: Icon(asStr(n['type']) == 'event' ? Icons.celebration_rounded : icon, size: 19, color: const Color(0xFF6D5DF6)),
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
    // Most-used destinations from the menu; 3 per row, 2 rows (Attendance and Projects are bottom tabs).
    const actions = [
      ('My Visits', Icons.place_rounded, '/visits'),
      ('My Calendar', Icons.calendar_month_rounded, '/calendar'),
      ('Notebook', Icons.menu_book_rounded, '/notebook'),
      ('Notices & Events', Icons.campaign_rounded, '/notices'),
      ('Time Wallet', Icons.account_balance_wallet_rounded, '/time-wallet'),
      ('Payroll', Icons.payments_rounded, '/payroll'),
    ];
    return _card(
      const SectionHeader('Quick Action'),
      GridView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8, mainAxisExtent: 82),
        children: [
          for (final a in actions)
            InnerTile(
              padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
              onTap: () => context.go(a.$3),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(a.$2, color: kBlue, size: 24),
                const SizedBox(height: 6),
                Text(a.$1, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: kInk, height: 1.15)),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _notebook(BuildContext context, List<dynamic> notes) {
    final rows = notes.map(asMap).take(3).toList();
    return _card(
      Row(children: [
        const Expanded(child: Text('My Notebook', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: kInk))),
        PopupMenuButton<String>(
          tooltip: 'Add',
          offset: const Offset(0, 44),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          color: Colors.white,
          onSelected: (t) async {
            if (await openNoteEditor(context, type: t) && mounted) _reload();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'note', child: Row(children: [Icon(Icons.sticky_note_2_outlined, color: kBlue), SizedBox(width: 10), Text('New note')])),
            PopupMenuItem(value: 'checklist', child: Row(children: [Icon(Icons.checklist_rounded, color: kBlue), SizedBox(width: 10), Text('New checklist')])),
          ],
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: kBlue.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: const Icon(Icons.add_rounded, color: kBlue),
          ),
        ),
        const SizedBox(width: 6),
        Pressable(onTap: () => context.go('/notebook'), child: const Icon(Icons.chevron_right_rounded, color: kBlue)),
      ]),
      rows.isEmpty
          ? const _Empty('No notes yet. Tap + to add one')
          : Column(children: [
              for (final n in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: InnerTile(
                    onTap: () => context.go('/notebook'),
                    child: Row(children: [
                      Icon(asStr(n['type']) == 'checklist' ? Icons.checklist_rounded : Icons.sticky_note_2_outlined, color: kBlue, size: 24),
                      const SizedBox(width: 12),
                      Expanded(child: Text(asStr(n['title']).isEmpty ? '(untitled)' : asStr(n['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: kInk))),
                      Text(asStr(n['type']) == 'checklist' ? 'Checklist' : 'Note', style: const TextStyle(fontSize: 12.5, color: kMuted, fontWeight: FontWeight.w500)),
                    ]),
                  ),
                ),
            ]),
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
