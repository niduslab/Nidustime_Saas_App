import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/theme/glass.dart';
import 'package:nidustime_saas_app/features/auth/login_screen.dart';

void main() {
  setUpAll(() async {
    final loader = FontLoader('Outfit')..addFont(rootBundle.load('assets/fonts/Outfit.ttf'));
    await loader.load();
  });

  testWidgets('password field hides by default and the eye toggle reveals / hides it', (t) async {
    await t.pumpWidget(ProviderScope(child: MaterialApp(theme: buildTheme(Brightness.light), home: const LoginScreen())));
    await t.pump(const Duration(seconds: 1));

    EditableText pw() => t.widget<EditableText>(find.descendant(of: find.widgetWithText(TextField, 'Password'), matching: find.byType(EditableText)));

    await t.enterText(find.widgetWithText(TextField, 'Password'), 'secret123');
    expect(pw().obscureText, isTrue);

    await t.tap(find.byTooltip('Show password'));
    await t.pump(const Duration(milliseconds: 300));
    expect(pw().obscureText, isFalse);
    expect(find.byTooltip('Hide password'), findsOneWidget);

    await t.tap(find.byTooltip('Hide password'));
    await t.pump(const Duration(milliseconds: 300));
    expect(pw().obscureText, isTrue);

    // Logo badge + trust badge are present.
    expect(find.text('NidusTime'), findsOneWidget);
    expect(find.textContaining('Secure sign-in'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
