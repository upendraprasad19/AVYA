import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:icanbefitter/core/services/rating_ask.dart';
import 'package:icanbefitter/shared/widgets/route_on_top.dart';

import 'pending_promotion_gate.dart';

/// Asks for a store rating once Home is in front after a finished workout.
/// A promotion has the moment to itself: then this workout asks for nothing.
class RatingAskGate extends StatefulWidget {
  const RatingAskGate({super.key, required this.child});

  final Widget child;

  /// Home is seen first, then the store's box comes.
  static const pause = Duration(seconds: 2);

  @override
  State<RatingAskGate> createState() => _RatingAskGateState();
}

class _RatingAskGateState extends State<RatingAskGate> {
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Read for its dependencies: they bring this back when Home comes in front.
    routeOnTop(context);
    _wait();
  }

  void _wait() {
    _timer?.cancel();
    if (!RatingAsk.instance.waiting) return;
    // Here too: one closed within the pause would be gone when [_ask] looks.
    if (PendingPromotionGate.celebrationDue) return RatingAsk.instance.skip();
    _timer = Timer(RatingAskGate.pause, _ask);
  }

  void _ask() {
    if (!mounted) return;
    // Another tab in front: its return brings this back.
    if (!TickerMode.valuesOf(context).enabled) return;
    // A window of the app's navigator, or the app in the background, tells
    // nobody here when it is over: look again.
    final life = WidgetsBinding.instance.lifecycleState;
    if (!routeOnTop(context) ||
        (life != null && life != AppLifecycleState.resumed)) {
      return _wait();
    }
    if (PendingPromotionGate.celebrationDue) return RatingAsk.instance.skip();
    unawaited(RatingAsk.instance.askIfDue());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
