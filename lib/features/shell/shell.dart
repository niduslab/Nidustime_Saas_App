import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/auth_state.dart';
import '../../core/nav/menu.dart';
import '../../core/theme/glass.dart';

const _tabs = [
  MenuItem('Home', '/', Icons.dashboard_rounded),
  MenuItem('Attendance', '/attendance', Icons.fingerprint_rounded),
  MenuItem('Projects', '/projects', Icons.view_kanban_rounded),
  MenuItem('Menu', '/menu', Icons.apps_rounded),
];

/// Persistent frame: glass background + floating glass tab bar. Every module
/// opens inside it so navigation state stays consistent.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final loc = GoRouterState.of(context).uri.path;
    var index = _tabs.indexWhere((t) => t.path == loc);
    // Deep pages keep "Menu" highlighted unless they are a tab themselves.
    if (index < 0) index = _tabs.length - 1;

    return GlassBackground(
      child: Scaffold(
        extendBody: true,
        drawer: _MenuDrawer(currentPath: loc),
        body: SafeArea(top: loc != '/', bottom: false, child: child), // dashboard paints under the status bar
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: GlassBar(
              child: Builder(builder: (ctx) => SizedBox(
                height: 64,
                child: Row(children: [
                  for (var i = 0; i < _tabs.length; i++)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: i == index,
                        label: _tabs[i].title,
                        excludeSemantics: true,
                        child: InkResponse(
                          // The last tab opens the full menu drawer instead of a page.
                          onTap: () => _tabs[i].path == '/menu' ? Scaffold.of(ctx).openDrawer() : context.go(_tabs[i].path),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(_tabs[i].icon, color: i == index ? brand : null),
                            Text(_tabs[i].title, style: TextStyle(fontSize: 11, color: i == index ? brand : null, fontWeight: i == index ? FontWeight.w600 : null)),
                          ]),
                        ),
                      ),
                    ),
                ]),
              )),
            ),
          ),
        ),
      ),
    );
  }
}

/// Side drawer with every employee menu, grouped like the web sidebar. Opened
/// from the top-left button on every screen and from the "Menu" tab.
class _MenuDrawer extends ConsumerWidget {
  const _MenuDrawer({required this.currentPath});
  final String currentPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(authProvider).session?.userName ?? '';
    return Drawer(
      backgroundColor: Colors.white,
      child: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Row(children: [
              CircleAvatar(
                backgroundColor: brand.withValues(alpha: 0.12),
                child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: brand, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
              for (final g in menuTree)
                g.items.length == 1
                    ? _item(context, g.items.first)
                    : Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          key: PageStorageKey(g.title),
                          initiallyExpanded: g.items.any((i) => i.path == currentPath),
                          leading: Icon(g.icon, color: brand),
                          title: Text(g.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          childrenPadding: const EdgeInsets.only(left: 12),
                          children: [for (final it in g.items) _item(context, it)],
                        ),
                      ),
            ]),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout_rounded),
            title: const Text('Sign out'),
            onTap: () => ref.read(authProvider.notifier).signOut(),
          ),
        ]),
      ),
    );
  }

  Widget _item(BuildContext context, MenuItem it) {
    final selected = it.path == currentPath;
    return ListTile(
      dense: true,
      selected: selected,
      selectedTileColor: brand.withValues(alpha: 0.08),
      selectedColor: brand,
      leading: Icon(it.icon, size: 22),
      title: Text(it.title, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
      onTap: () {
        Navigator.of(context).pop(); // close drawer
        context.go(it.path);
      },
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
        leading: BackButton(onPressed: () => context.go('/menu')),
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
