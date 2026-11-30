import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/json.dart';
import '../../core/auth/auth_state.dart';
import '../../core/nav/back.dart';
import '../../core/nav/menu.dart';
import '../../core/theme/glass.dart';
import '../../core/ui/fx.dart';
import '../profile/profile.dart';
import 'open_nexa.dart';
import '../workspace/quick_note.dart';

class _Tab {
  const _Tab(this.title, this.path, this.icon, this.activeIcon);
  final String title;
  final String path;
  final IconData icon;
  final IconData activeIcon;
}

const _tabs = [
  _Tab('Home', '/', Icons.home_outlined, Icons.home_rounded),
  _Tab('Attendance', '/attendance', Icons.fingerprint_rounded, Icons.fingerprint_rounded),
  _Tab('Projects', '/projects', Icons.view_kanban_outlined, Icons.view_kanban_rounded),
  _Tab('Meetings', '/meetings', Icons.video_call_outlined, Icons.video_call_rounded),
  _Tab('Menu', '/menu', Icons.apps_outlined, Icons.apps_rounded),
];

/// Persistent frame: glass background + floating glass tab bar. Every module
/// opens inside it so navigation state stays consistent.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.child});
  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final child = widget.child;
    final loc = GoRouterState.of(context).uri.path;
    var index = _tabs.indexWhere((t) => t.path == loc);
    // Deep pages keep "Menu" highlighted unless they are a tab themselves.
    if (index < 0) index = _tabs.length - 1;

    // Pages are opened with go(), so the stack is flat: back from any page other
    // than the dashboard goes to the dashboard; back on the dashboard exits.
    recordLocation(loc);
    return PopScope(
      canPop: false, // always handled by navigateBack (router canPop was unreliable and let the OS close the app)
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // canPop:false stops the drawer's own back handling, so close it here first.
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState!.closeDrawer();
          return;
        }
        navigateBack(context);
      },
      child: GlassBackground(
      child: Scaffold(
        key: _scaffoldKey,
        extendBody: true,
        drawer: RepaintBoundary(child: _MenuDrawer(currentPath: loc)), // own layer: sliding it never repaints the pages
        // The shell's inner Navigator reports "cannot pop" up to the app, which
        // overrides the PopScope above and lets Android close the app on system
        // back / swipe. Swallow that and report "framework handles back" instead.
        body: RepaintBoundary(child: Stack(children: [
          Positioned.fill(
            child: NotificationListener<NavigationNotification>(
          onNotification: (n) {
            if (!n.canHandlePop) const NavigationNotification(canHandlePop: true).dispatch(context);
            return !n.canHandlePop;
          },
          child: SafeArea(top: loc != '/', bottom: false, child: child), // dashboard paints under the status bar
            ),
          ),
          // Quick note only on the main tab pages (Home, Attendance, Projects, Meetings).
          if (_tabs.any((t) => t.path == loc && t.path != '/menu')) const Positioned.fill(child: QuickNoteButton()),
        ])),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.zero,
            child: GlassBar(
              radius: 22,
              child: Builder(
                builder: (ctx) => _NavBar(
                  index: index,
                  // The last tab opens the full menu drawer instead of a page.
                  onTap: (i) => _tabs[i].path == '/menu' ? Scaffold.of(ctx).openDrawer() : context.go(_tabs[i].path),
                ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

/// Pill-shaped tab row: the active tab sits on a soft highlighted capsule that
/// glides to the tapped tab, its icon fills in and its label turns bold.
class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    final dur = still ? Duration.zero : const Duration(milliseconds: 380);
    return SizedBox(
      height: 68,
      child: LayoutBuilder(builder: (context, c) {
        return Stack(children: [
          Row(children: [
            for (var i = 0; i < _tabs.length; i++)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: _tabs[i].title,
                  excludeSemantics: true,
                  child: Pressable(
                    onTap: () => onTap(i),
                    child: SizedBox.expand(
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        // Material-3 style: soft pill wraps only the icon.
                        AnimatedContainer(
                          duration: dur,
                          curve: Curves.easeOutCubic,
                          width: 60,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: i == index ? brand.withValues(alpha: 0.14) : Colors.transparent,
                          ),
                          child: Icon(
                            i == index ? _tabs[i].activeIcon : _tabs[i].icon,
                            size: 25,
                            color: i == index ? brand : const Color(0xFF6B7280),
                          ),
                        ),
                        const SizedBox(height: 4),
                        AnimatedDefaultTextStyle(
                          duration: dur,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12,
                            letterSpacing: 0.1,
                            color: i == index ? const Color(0xFF0F1633) : const Color(0xFF6B7280),
                            fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                          ),
                          child: FittedBox(fit: BoxFit.scaleDown, child: Text(_tabs[i].title, maxLines: 1)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      }),
    );
  }
}

/// Per-group accent so the sidebar reads at a glance instead of a column of identical purple icons.
const _groupColors = <Color>[
  Color(0xFF6D5DF6), // Overview
  Color(0xFF2563EB), // Workspace
  Color(0xFFF08A24), // Attendance & Time
  Color(0xFFE5484D), // My Activity
  Color(0xFF0EA5A5), // My Assets
  Color(0xFF2E9E5B), // Collaboration
  Color(0xFF8B5CF6), // Documents & Files
  Color(0xFF0EA5E9), // Help & Feedback
];

Color _colorFor(int i) => _groupColors[i % _groupColors.length];

/// Side drawer with every employee menu, grouped like the web sidebar. Opened
/// from the "Menu" tab: profile header on top, then the grouped menus.
class _MenuDrawer extends ConsumerWidget {
  const _MenuDrawer({required this.currentPath});
  final String currentPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider).session;
    final profile = ref.watch(profileProvider).valueOrNull ?? const <String, dynamic>{};
    final name = asStr(profile['name']).isEmpty ? (session?.userName ?? '') : asStr(profile['name']);
    final emp = asMap(profile['employeeInfo']);
    final role = [asStr(asMap(emp['designation'])['title']), asStr(asMap(emp['department'])['name'])].where((e) => e.isNotEmpty).join(' · ');

    return Drawer(
      backgroundColor: Colors.white,
      width: 310,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.horizontal(right: Radius.circular(28))),
      child: Column(children: [
        // Profile header: tap opens the full profile page.
        Pressable(
          onTap: () {
            Navigator.of(context).pop();
            context.go('/profile');
          },
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(20, MediaQuery.of(context).padding.top + 20, 16, 20),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.only(topRight: Radius.circular(28)),
              gradient: LinearGradient(colors: [Color(0xFF8B7CFF), Color(0xFFB9B0FF)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
            child: Row(children: [
              const UserAvatar(size: 58),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700, height: 1.2)),
                  if (role.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(role, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500, height: 1.35))),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.25), borderRadius: BorderRadius.circular(20)),
                    child: const Text('View profile', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ]),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white),
            ]),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(10, 10, 10, 8), children: [
            _row(context, icon: Icons.account_circle_rounded, title: 'My Profile', path: '/profile', color: const Color(0xFF6D5DF6), bold: true),
            const Padding(padding: EdgeInsets.symmetric(vertical: 6, horizontal: 8), child: Divider(height: 1, color: Color(0xFFEDEFF7))),
            for (var gi = 0; gi < menuTree.length; gi++)
              menuTree[gi].items.length == 1
                  ? _row(context, icon: menuTree[gi].items.first.icon, title: menuTree[gi].items.first.title, path: menuTree[gi].items.first.path, color: _colorFor(gi), bold: true)
                  : Theme(
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        key: PageStorageKey(menuTree[gi].title),
                        initiallyExpanded: menuTree[gi].items.any((i) => i.path == currentPath),
                        tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        collapsedShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        leading: _chip(menuTree[gi].icon, _colorFor(gi)),
                        title: Text(menuTree[gi].title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, height: 1.4, color: Color(0xFF0F1633))),
                        iconColor: _colorFor(gi),
                        collapsedIconColor: const Color(0xFF8A91AD),
                        childrenPadding: const EdgeInsets.only(left: 14, bottom: 4),
                        children: [for (final it in menuTree[gi].items) _row(context, icon: it.icon, title: it.title, path: it.path, color: _colorFor(gi), small: true)],
                      ),
                    ),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFFEDEFF7)),
        Padding(
          padding: EdgeInsets.fromLTRB(10, 8, 10, MediaQuery.of(context).padding.bottom + 10),
          child: ListTile(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            leading: _chip(Icons.logout_rounded, const Color(0xFFE5484D)),
            title: const Text('Sign out', style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: Color(0xFFE5484D))),
            onTap: () => ref.read(authProvider.notifier).signOut(),
          ),
        ),
      ]),
    );
  }

  /// Soft tinted rounded square holding the icon.
  Widget _chip(IconData icon, Color c, {double size = 36}) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(size * 0.32)),
        child: Icon(icon, size: size * 0.55, color: c),
      );

  Widget _row(BuildContext context, {required IconData icon, required String title, required String path, required Color color, bool bold = false, bool small = false}) {
    final selected = path == currentPath;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? color.withValues(alpha: 0.12) : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            Navigator.of(context).pop(); // close drawer
            context.go(path);
          },
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: small ? 7 : 8),
            child: Row(children: [
              _chip(icon, color, size: small ? 30 : 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: small ? 13.5 : 15,
                    height: small ? 1.35 : 1.4,
                    fontWeight: small ? (selected ? FontWeight.w500 : FontWeight.w400) : (selected || bold ? FontWeight.w600 : FontWeight.w500),
                    color: selected ? color : const Color(0xFF0F1633),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Full hierarchical menu: every employee feature stays reachable.
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(authProvider).session;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
      children: [
        Text(s?.userName ?? '', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        for (final g in menuTree) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8, top: 8),
            child: Text(g.title.toUpperCase(), style: Theme.of(context).textTheme.labelMedium),
          ),
          GlassCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              for (final it in g.items)
                ListTile(
                  leading: Icon(it.icon, color: brand),
                  title: Text(it.title),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.go(it.path),
                ),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: s == null ? null : () => openNexa(context, ref.read(authProvider.notifier).client, s.tenant),
          icon: const Icon(Icons.chat_bubble_rounded),
          label: const Text('Open Nexa'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => ref.read(authProvider.notifier).signOut(),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}

/// Honest stub for modules not yet built: no mock data.
class ModuleStub extends StatelessWidget {
  const ModuleStub({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      AppBar(
        leading: BackButton(onPressed: () => navigateBack(context)),
        title: Text(title),
      ),
      Expanded(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: GlassCard(child: Text('$title is not implemented yet.', textAlign: TextAlign.center)),
          ),
        ),
      ),
    ]);
  }
}
