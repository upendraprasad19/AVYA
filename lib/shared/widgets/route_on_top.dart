import 'package:flutter/widgets.dart';

/// [context]'s tab is in front and no page, sheet or window lies over it, in
/// its own navigator or in the app's.
bool routeOnTop(BuildContext context) {
  if (!TickerMode.valuesOf(context).enabled) return false;
  BuildContext? at = context;
  while (at != null) {
    final route = ModalRoute.of(at);
    if (route?.isCurrent == false) return false;
    at = route?.navigator?.context;
  }
  return true;
}
