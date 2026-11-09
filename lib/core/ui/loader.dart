import 'package:flutter/material.dart';

import '../theme/glass.dart' show brand;

/// Branded loading animation: three dots that rise and fade in a wave.
/// Replaces the stock spinner for every full-page / list loading state.
class AppLoader extends StatefulWidget {
  const AppLoader({super.key, this.size = 11});
  final double size;

  @override
  State<AppLoader> createState() => _AppLoaderState();
}

class _AppLoaderState extends State<AppLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.of(context).disableAnimations) {
      return Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < 3; i++) _dot(0.7)]);
    }
    return Semantics(
      label: 'Loading',
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 3; i++)
            Transform.translate(
              offset: Offset(0, -widget.size * 0.9 * _wave(i)),
              child: _dot(0.35 + 0.65 * _wave(i)),
            ),
        ]),
      ),
    );
  }

  /// 0..1 bump, each dot delayed by a third of the cycle.
  double _wave(int i) {
    final t = (_c.value - i * 0.18) % 1.0;
    return t < 0.5 ? Curves.easeInOut.transform(t * 2) : Curves.easeInOut.transform((1 - t) * 2);
  }

  Widget _dot(double opacity) => Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.size * 0.35),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: brand.withValues(alpha: opacity)),
        ),
      );
}
