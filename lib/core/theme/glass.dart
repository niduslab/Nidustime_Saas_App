import '../../core/ui/loader.dart';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

const brand = Color(0xFF5B6CFF);

/// App-wide type scale (sizes in logical px).
///   primary 15 / sub 13.5 / badge 11 / name 16 bold / caption 12 / footer 11.
/// Colours are left to the theme so light and dark both keep working.
const _textTheme = TextTheme(
  headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.25),
  titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.3),
  titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.35),
  titleSmall: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.4),
  bodyLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, height: 1.4),
  bodyMedium: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w400, height: 1.35),
  bodySmall: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.35),
  labelLarge: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.4),
  labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, height: 1.35),
  labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, height: 1.3),
);

ThemeData buildTheme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: brand, brightness: b);
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Outfit',
    colorScheme: scheme,
    textTheme: _textTheme,
    scaffoldBackgroundColor: Colors.transparent,
    appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0),
    inputDecorationTheme: _inputTheme(scheme),
    // Every other AlertDialog (forms, pickers) gets a translucent glass look too.
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white.withValues(alpha: 0.88),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28), side: BorderSide(color: Colors.white.withValues(alpha: 0.95), width: 1.3)),
    ),
  );
}

/// Modern outlined fields: the label floats up onto the border line (with a
/// notch) instead of sitting inside the box, and the border animates to the
/// brand colour on focus. Applies to every TextField / dropdown in the app.
InputDecorationTheme _inputTheme(ColorScheme scheme) {
  OutlineInputBorder border(Color c, [double w = 1.2]) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
  const idle = Color(0xFFD9DDEA);
  return InputDecorationTheme(
    filled: true,
    fillColor: const Color(0xFFF8F9FD),
    floatingLabelBehavior: FloatingLabelBehavior.auto,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    labelStyle: const TextStyle(color: Color(0xFF7A829E), fontWeight: FontWeight.w500),
    floatingLabelStyle: const TextStyle(color: brand, fontWeight: FontWeight.w700),
    hintStyle: const TextStyle(color: Color(0xFFA6ADC4)),
    helperStyle: const TextStyle(color: Color(0xFF7A829E)),
    border: border(idle),
    enabledBorder: border(idle),
    focusedBorder: border(brand, 1.8),
    errorBorder: border(scheme.error),
    focusedErrorBorder: border(scheme.error, 1.8),
    disabledBorder: border(const Color(0xFFE8EAF2)),
  );
}

/// Ambient gradient the glass surfaces refract. Without a colourful backdrop
/// glass reads as flat, so every screen sits on this.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF0E1230), Color(0xFF1B1446), Color(0xFF0B2A3F)]
              : const [Color(0xFFFFFFFF), Color(0xFFF7F8FC), Color(0xFFFFFFFF)],
        ),
      ),
      child: child,
    );
  }
}

/// Low-power fallback: blur + translucent fill, no shader. Used for all list
/// cards. The real refraction shader is reserved for floating chrome
/// ([GlassBar]) because the package warns it is expensive.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.radius = 24});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);
    // On a white page a white glass card disappears, so light mode gets a soft
    // shadow and a faint grey edge instead of the translucent white edge.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: dark ? null : [BoxShadow(color: const Color(0xFF1B2559).withValues(alpha: 0.08), blurRadius: 20, offset: const Offset(0, 6))],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Material(
            color: Colors.white.withValues(alpha: dark ? 0.08 : 0.85),
            shape: RoundedRectangleBorder(
              borderRadius: r,
              side: BorderSide(color: dark ? Colors.white.withValues(alpha: 0.16) : const Color(0xFFE3E7F2)),
            ),
            child: InkWell(onTap: onTap, borderRadius: r, child: Padding(padding: padding, child: child)),
          ),
        ),
      ),
    );
  }
}

/// Floating navigation chrome using the real liquid-glass shader.
class GlassBar extends StatelessWidget {
  const GlassBar({super.key, required this.child, this.radius = 32});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // The refraction shader is expensive and needs Impeller. Users who ask for
    // reduced motion get the cheap blur surface instead (same layout).
    if (MediaQuery.of(context).disableAnimations) {
      return GlassCard(padding: EdgeInsets.zero, radius: radius, child: child);
    }
    return LiquidGlass.withOwnLayer(
      settings: LiquidGlassSettings(
        thickness: 14,
        blur: 12,
        glassColor: Colors.white.withValues(alpha: dark ? 0.06 : 0.22),
      ),
      shape: LiquidRoundedSuperellipse(borderRadius: radius),
      child: child,
    );
  }
}

/// Standard async states for every data screen.
class AsyncBody<T> extends StatelessWidget {
  const AsyncBody({super.key, required this.future, required this.builder, required this.onRetry, this.isEmpty});
  final Future<T> future;
  final Widget Function(BuildContext, T) builder;
  final VoidCallback onRetry;
  final bool Function(T)? isEmpty;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: AppLoader());
        }
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: GlassCard(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.cloud_off_rounded, size: 40),
                  const SizedBox(height: 8),
                  Text('${snap.error}', textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: onRetry, child: const Text('Retry')),
                ]),
              ),
            ),
          );
        }
        final data = snap.data as T;
        if (isEmpty?.call(data) ?? false) {
          return const Center(child: Text('Nothing here yet'));
        }
        return builder(context, data);
      },
    );
  }
}
