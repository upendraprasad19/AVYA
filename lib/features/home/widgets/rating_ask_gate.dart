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
    _timer?.cancel();
    if (RatingAsk.instance.waiting) {
      _timer = Timer(RatingAskGate.pause, _ask);
    }
  }

  void _ask() {
    if (!mounted) return;
    if (PendingPromotionGate.celebrationDue) return RatingAsk.instance.skip();
    // Covered since: the next time Home is in front.
    if (!routeOnTop(context)) return;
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
