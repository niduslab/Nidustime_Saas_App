import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_renderer/liquid_glass_renderer.dart';

/// Design tokens for the dashboard (iOS-style glass on a soft lavender canvas).
const kInk = Color(0xFF0F1633);
const kMuted = Color(0xFF6B7391);
const kBlue = Color(0xFF2563EB);
const kGreen = Color(0xFF2E9E5B);
const kRed = Color(0xFFE5484D);
const kAmber = Color(0xFFF08A24);
const kTile = Color(0xFFF4F4F7);
const kTileBorder = Color(0xFFE6E7EE);

/// Slides + fades its child in once, staggered by [index].
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});
  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + index * 70),
      curve: Curves.easeOutCubic,
      builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, (1 - v) * 18), child: c)),
      child: child,
    );
  }
}

/// Scales slightly while pressed, like iOS controls, with a light haptic tick.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.haptic = true});
  final Widget child;
  final VoidCallback? onTap;
  final bool haptic;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTap: enabled
          ? () {
              if (widget.haptic) HapticFeedback.selectionClick();
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Frosted white panel: blur + translucent fill + bright rim + soft shadow.
/// Sits over the lavender header so the glass visibly refracts it.
class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = 20, this.tint});
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: [BoxShadow(color: const Color(0xFF3B3F8F).withValues(alpha: 0.10), blurRadius: 24, offset: const Offset(0, 8))],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withValues(alpha: 0.94), (tint ?? Colors.white).withValues(alpha: 0.82)],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1.2),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Round glass button with the real refraction shader (reduced-motion falls
/// back to a plain frosted circle).
class GlassOrb extends StatelessWidget {
  const GlassOrb({super.key, required this.child, this.size = 44});
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final inner = SizedBox(width: size, height: size, child: Center(child: child));
    if (MediaQuery.of(context).disableAnimations) {
      return DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), shape: BoxShape.circle), child: inner);
    }
    return LiquidGlass.withOwnLayer(
      settings: LiquidGlassSettings(thickness: 12, blur: 8, glassColor: Colors.white.withValues(alpha: 0.55)),
      shape: LiquidRoundedSuperellipse(borderRadius: size / 2),
      child: inner,
    );
  }
}

/// Section title row: bold heading with optional blue "View All >".
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.onViewAll, this.subtitle});
  final String title;
  final String? subtitle;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: kInk))),
        if (onViewAll != null)
          Pressable(
            onTap: onViewAll,
            child: const Row(children: [
              Text('View All', style: TextStyle(color: kBlue, fontWeight: FontWeight.w600, fontSize: 13)),
              Icon(Icons.chevron_right_rounded, color: kBlue, size: 18),
            ]),
          ),
      ]),
      if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: kMuted))),
    ]);
  }
}

/// Grey inner tile used inside section cards (to-do rows, meetings, actions).
class InnerTile extends StatelessWidget {
  const InnerTile({super.key, required this.child, this.padding = const EdgeInsets.all(12), this.onTap});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final box = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(color: kTile, border: Border.all(color: kTileBorder), borderRadius: BorderRadius.circular(12)),
      child: child,
    );
    return onTap == null ? box : Pressable(onTap: onTap, child: box);
  }
}
