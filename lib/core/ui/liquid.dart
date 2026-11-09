import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

/// Liquid-glass surface.
///
/// [shader] = true uses the real refraction shader (one floating element, e.g.
/// the live banner). Lists use the cheap variant (blur + specular sheen + glass
/// rim), because the package warns the shader is expensive per item. Reduced
/// motion also falls back to the cheap variant.
class LiquidSurface extends StatelessWidget {
  const LiquidSurface({
    super.key,
    required this.child,
    this.radius = 22,
    this.tint = const Color(0xFF5B6CFF),
    this.padding = const EdgeInsets.all(14),
    this.shader = false,
    this.strength = 0.16,
  });

  final Widget child;
  final double radius;
  final Color tint;
  final EdgeInsets padding;
  final bool shader;

  /// Tint wash 0..1 (unread / emphasised items use a higher value).
  final double strength;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    final glow = [
      BoxShadow(color: tint.withValues(alpha: 0.18), blurRadius: 26, spreadRadius: -4, offset: const Offset(0, 10)),
      BoxShadow(color: const Color(0xFF1B2559).withValues(alpha: 0.10), blurRadius: 18, offset: const Offset(0, 4)),
    ];

    if (shader && !MediaQuery.of(context).disableAnimations) {
      return DecoratedBox(
        decoration: BoxDecoration(borderRadius: r, boxShadow: glow),
        child: LiquidGlass.withOwnLayer(
          settings: LiquidGlassSettings(
            thickness: 18,
            blur: 20,
            glassColor: Color.alphaBlend(tint.withValues(alpha: strength), Colors.white.withValues(alpha: 0.14)),
          ),
          shape: LiquidRoundedSuperellipse(borderRadius: radius),
          child: Padding(padding: padding, child: child),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: glow),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: CustomPaint(
            foregroundPainter: _RimPainter(radius: radius, tint: tint),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: r,
                color: Color.alphaBlend(tint.withValues(alpha: strength), Colors.white.withValues(alpha: 0.66)),
              ),
              child: Padding(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Glass rim: bright specular edge fading from the top-left, faint dark edge
/// bottom-right, plus a soft highlight arc along the top.
class _RimPainter extends CustomPainter {
  _RimPainter({required this.radius, required this.tint});
  final double radius;
  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(0.6), Radius.circular(radius));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.radius != radius || old.tint != tint;
}

/// Flat page tint behind a glass screen (no gradients).
class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(color: const Color(0xFFF3F4FA), child: child);
}
