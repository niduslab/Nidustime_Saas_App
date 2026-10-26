import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nidustime_saas_app/core/api/api_client.dart';
import 'package:nidustime_saas_app/core/auth/auth_state.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/auth/forgot_password_screen.dart';
import 'package:nidustime_saas_app/features/auth/login_screen.dart';

class _ResetApi extends ApiClient {
  _ResetApi(this.calls) : super(baseUrl: 'http://x', tenant: 'acme');
  final List<String> calls;

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    calls.add('$path ${body is Map ? Map.of(body) : body}');
    switch (path) {
      case 'password/forgot':
        return {'message': 'OTP sent successfully'};
      case 'password/verify-otp':
        if ((body as Map)['otp'] != '123456') throw ApiException('Invalid OTP', statusCode: 400);
        return {'reset_token': 'tok-abc'};
      case 'password/reset':
        return {'message': 'Your password has been reset.'};
    }
    return {};
  }
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Outfit')..addFont(rootBundle.load('assets/fonts/Outfit.ttf'));
    await loader.load();
  });

  Future<ProviderContainer> boot(WidgetTester t, Map<String, String> store) async {
    FlutterSecureStorage.setMockInitialValues(store);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(authProvider);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    return c;
  }

  testWidgets('remembered company + account: only the password is asked, "Not you?" resets', (t) async {
    final c = await boot(t, {'tenant': 'acme', 'identifier': 'kazi@example.com'});
    expect(c.read(authProvider).identifier, 'kazi@example.com');

    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const LoginScreen()),
    ));
    await t.pump(const Duration(seconds: 1));

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('kazi@example.com'), findsOneWidget);
    expect(find.text('acme'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Company (tenant)'), findsNothing);
    expect(find.widgetWithText(TextField, 'Email or employee code'), findsNothing);
    expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);

    await t.tap(find.text('Not you?'));
    await t.pump(const Duration(seconds: 1));
    expect(find.widgetWithText(TextField, 'Company (tenant)'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Email or employee code'), findsOneWidget);
    expect(c.read(authProvider).identifier, '');
    expect(c.read(authProvider).tenant, '');
    expect(t.takeException(), isNull);
  });

  testWidgets('first launch shows every field', (t) async {
    final c = await boot(t, {});
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const LoginScreen()),
    ));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Welcome back'), findsNothing);
    expect(find.widgetWithText(TextField, 'Company (tenant)'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Email or employee code'), findsOneWidget);
  });

  testWidgets('forgot password: request code, verify, set new password', (t) async {
    final calls = <String>[];
    final c = ProviderContainer(overrides: [anonApiProvider.overrideWith((ref, a) => _ResetApi(calls))]);
    addTearDown(c.dispose);
    FlutterSecureStorage.setMockInitialValues({'tenant': 'acme', 'identifier': 'kazi@example.com'});
    c.read(authProvider);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));

    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const ForgotPasswordScreen()),
      GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('LOGIN PAGE'))),
    ]);
    await t.pumpWidget(UncontrolledProviderScope(container: c, child: MaterialApp.router(theme: buildTheme(Brightness.light), routerConfig: router)));
    await t.pump(const Duration(seconds: 1));

    // Step 1: pre-filled from the remembered account.
    expect(find.text('Forgot password?'), findsOneWidget);
    await t.tap(find.text('Send code'));
    await t.pumpAndSettle();
    expect(calls.first, contains('password/forgot'));
    expect(calls.first, contains('email: kazi@example.com'));

    // Step 2: wrong code is rejected, right code moves on.
    expect(find.text('Check your email'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '111111');
    await t.pumpAndSettle();
    expect(find.text('Invalid OTP'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, '123456');
    await t.pumpAndSettle();

    // Step 3: validation, then success.
    expect(find.text('Create new password'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'New password'), 'short');
    await t.enterText(find.widgetWithText(TextField, 'Confirm new password'), 'short');
    await t.tap(find.text('Update password'));
    await t.pumpAndSettle();
    expect(find.text('Password must be at least 8 characters'), findsOneWidget);

    await t.enterText(find.widgetWithText(TextField, 'New password'), 'Str0ng!Passw0rd');
    await t.enterText(find.widgetWithText(TextField, 'Confirm new password'), 'different');
    await t.tap(find.text('Update password'));
    await t.pumpAndSettle();
    expect(find.text('Passwords do not match'), findsOneWidget);

    await t.enterText(find.widgetWithText(TextField, 'Confirm new password'), 'Str0ng!Passw0rd');
    await t.tap(find.text('Update password'));
    await t.pumpAndSettle();
    expect(calls.last, contains('password/reset'));
    expect(calls.last, contains('reset_token: tok-abc'));
    expect(calls.last, contains('password_confirmation: Str0ng!Passw0rd'));
    expect(find.text('Password updated'), findsOneWidget);

    await t.tap(find.text('Back to sign in'));
    await t.pumpAndSettle();
    expect(find.text('LOGIN PAGE'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
