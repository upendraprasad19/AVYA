// Opens an earned promotion when Home is in front of the user (diagnose
// 2026-05-22 9aa2c1; first month 1f).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/features/profile/screens/promotion_celebration_screen.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/shared/widgets/route_on_top.dart';

/// Home stays mounted behind the other tabs, so this asks only while Home is in
/// front with nothing over it: each time it comes there, and on app resume. So a
/// promotion earned in a workout opens as soon as the finish screen leads here.
class PendingPromotionGate extends StatefulWidget {
  const PendingPromotionGate({super.key, required this.child, this.onClosed});

  final Widget child;

  /// The celebration was closed: what Home held back can be said now.
  final VoidCallback? onClosed;

  static bool _showing = false;

  /// A celebration is open or waits to be: a one-time line said now would be
  /// covered and lost.
  static bool get celebrationDue {
    if (_showing) return true;
    try {
      return pendingPromotionAction(
              UserRepository.instance.getPendingPromotionRankCode()) ==
          PendingPromotionAction.clearAndCelebrate;
    } catch (_) {
      return false; // no session open
    }
  }

  @override
  State<PendingPromotionGate> createState() => _PendingPromotionGateState();
}

class _PendingPromotionGateState extends State<PendingPromotionGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    PendingPromotionGate._showing = false;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeShowPendingPromotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The stamp may have landed while the app was paused.
    if (state == AppLifecycleState.resumed) _maybeShowPendingPromotion();
  }

  void _maybeShowPendingPromotion() {
    // Behind another tab, or under a sheet or a window: keep the stamp.
    if (!mounted || !routeOnTop(context)) return;
    final String? rankCode;
    try {
      rankCode = UserRepository.instance.getPendingPromotionRankCode();
    } catch (_) {
      return; // no session open
    }
    final action = pendingPromotionAction(rankCode);
    if (rankCode == null || action == PendingPromotionAction.none) return;
    // Clear the slot BEFORE pushing the modal — guards against re-fire
    // if the user backgrounds the app mid-celebration.
    unawaited(UserRepository.instance.clearPendingPromotionRankCode());
    // Diagnose 8b1f3d: a floor stamp left by an older build is cleared
    // above and never shown (no route, no "shown" event).
    if (action == PendingPromotionAction.clearOnly) return;
    unawaited(ErrorTelemetry.logEvent('rank_promotion_celebration_shown',
        message: 'rank_code=$rankCode'));
    PendingPromotionGate._showing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Navigator.of(context, rootNavigator: true)
          .push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        // Its own messenger: the app's snack bars stay on the screens below.
        builder: (_) => ScaffoldMessenger(
            child: PromotionCelebrationScreen(newRankCode: rankCode!)),
      ));
      PendingPromotionGate._showing = false;
      if (mounted) widget.onClosed?.call();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
