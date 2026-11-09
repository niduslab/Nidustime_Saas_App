import 'package:flutter/widgets.dart';

/// Tabs are kept alive in an IndexedStack, so they never reload by themselves.
/// Calls [onReveal] when the tab becomes visible again after being hidden for
/// longer than [staleAfter]; recent data is left alone (no needless refetch).
class RefreshOnReveal extends StatefulWidget {
  const RefreshOnReveal({super.key, required this.onReveal, required this.child, this.staleAfter = const Duration(seconds: 45)});
  final VoidCallback onReveal;
  final Widget child;
  final Duration staleAfter;

  @override
  State<RefreshOnReveal> createState() => _RefreshOnRevealState();
}

class _RefreshOnRevealState extends State<RefreshOnReveal> {
  bool? _visible;
  DateTime _hiddenAt = DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = TickerMode.valuesOf(context).enabled; // false while its tab is offstage
    final was = _visible;
    _visible = now;
    if (was == null || was == now) return;
    if (!now) {
      _hiddenAt = DateTime.now();
    } else if (DateTime.now().difference(_hiddenAt) > widget.staleAfter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onReveal();
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
