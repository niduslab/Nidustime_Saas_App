import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nidustime_saas_app/core/nav/back.dart';

class _Shell extends StatelessWidget {
  const _Shell({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    recordLocation(GoRouterState.of(context).uri.path);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) navigateBack(context);
      },
      child: Scaffold(body: child),
    );
  }
}

void main() {
  testWidgets('back goes to previous page; exits only from dashboard', (tester) async {
    navHistory.clear();
    var pops = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') pops++;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final router = GoRouter(routes: [
      ShellRoute(
        builder: (c, s, child) => _Shell(child: child),
        routes: [
          GoRoute(path: '/', builder: (c, s) => const Text('Home')),
          GoRoute(path: '/a', builder: (c, s) => const Text('A')),
          GoRoute(path: '/b', builder: (c, s) => const Text('B')),
        ],
      ),
    ]);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    String loc() => router.routeInformationProvider.value.uri.path;

    router.go('/a');
    await tester.pumpAndSettle();
    router.go('/b');
    await tester.pumpAndSettle();
    expect(loc(), '/b');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(loc(), '/a');
    expect(pops, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(loc(), '/');
    expect(pops, 0);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(pops, 1);
  });
}
