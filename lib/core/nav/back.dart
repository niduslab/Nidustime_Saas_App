import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

/// Visited-page history for the shell. Pages open with go(), so the router
/// stack is flat; this list lets back return to the previous page.
final List<String> navHistory = <String>[];

/// Call on every shell build with the current location.
void recordLocation(String loc) {
  if (navHistory.isNotEmpty && navHistory.last == loc) return;
  // Re-visiting the page right before the current one counts as going back.
  if (navHistory.length >= 2 && navHistory[navHistory.length - 2] == loc) {
    navHistory.removeLast();
    return;
  }
  navHistory.remove(loc);
  navHistory.add(loc);
  if (navHistory.length > 40) navHistory.removeAt(0);
}

/// Back = pop a real pushed route if any, else previous page, else dashboard,
/// else leave the app (only from the dashboard).
void navigateBack(BuildContext context) {
  final loc = GoRouterState.of(context).uri.path;
  debugPrint("[NAVBACK] loc=$loc history=$navHistory");
  if (navHistory.isNotEmpty && navHistory.last == loc) navHistory.removeLast();
  if (navHistory.isNotEmpty) {
    context.go(navHistory.last);
  } else if (loc != '/') {
    context.go('/');
  } else {
    debugPrint("[NAVBACK] EXIT via SystemNavigator.pop");
    SystemNavigator.pop();
  }
}
