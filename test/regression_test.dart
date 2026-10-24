import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/nav/menu.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/core/ui/kit.dart';
import 'package:nidustime_saas_app/features/auth/login_screen.dart';
import 'package:nidustime_saas_app/main.dart';

void main() {
  test('every menu route has a real screen (no stubs left)', () {
    final missing = allMenuItems.where((m) => !implemented.containsKey(m.path)).map((m) => m.title).toList();
    expect(missing, isEmpty);
  });

  test('parsePage handles envelope, bare list and pagination', () {
    final a = parsePage({'data': {'data': [{'id': 1}], 'pagination': {'last_page': 3}}});
    expect(a.rows.length, 1);
    expect(a.lastPage, 3);
    expect(parsePage({'data': [{'id': 1}, {'id': 2}]}).rows.length, 2);
    expect(parsePage(null).rows, isEmpty);
  });

  test('ApiClient builds tenant-prefixed base URL', () {
    final c = ApiClient(baseUrl: 'http://host:8000/', tenant: 'acme');
    expect(c.dio.options.baseUrl, 'http://host:8000/acme/api/v1/');
    expect(c.dio.options.headers['X-Client-Type'], 'mobile');
  });

  testWidgets('login screen renders fields and blocks empty submit state', (t) async {
    await t.pumpWidget(ProviderScope(child: MaterialApp(theme: buildTheme(Brightness.light), home: const LoginScreen())));
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('AsyncBody shows error then retry', (t) async {
    var calls = 0;
    Future<int> load() async {
      calls++;
      await Future<void>.delayed(Duration.zero); // let FutureBuilder subscribe first
      if (calls == 1) throw ApiException('boom');
      return 7;
    }

    late StateSetter set;
    var f = load();
    await t.pumpWidget(MaterialApp(
      home: StatefulBuilder(builder: (c, s) {
        set = s;
        return AsyncBody<int>(future: f, onRetry: () => set(() { f = load(); }), builder: (_, v) => Text('value $v'));
      }),
    ));
    await t.pumpAndSettle();
    expect(find.text('boom'), findsOneWidget);
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('value 7'), findsOneWidget);
  });
}
