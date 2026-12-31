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

  static bool _opening = false;
  static int _open = 0;

  /// [take] (reads a one-time line and forgets it) when it can be seen; null,
  /// and nothing taken, while a celebration is open or waits to be: it would
  /// cover the line.
  static String? takeWhenClear(String? Function() take) =>
      celebrationDue ? null : take();

  /// A celebration is open or waits to be.
  static bool get celebrationDue {
    if (_opening || _open > 0) return true;
    try {
      return _actionFor(
              UserRepository.instance.getPendingPromotionRankCode()) ==
          PendingPromotionAction.clearAndCelebrate;
    } catch (_) {
      return false; // no session open
    }
  }

  /// A stamp of a rank that was celebrated already, or of one below it, is only
  /// cleared.
  static PendingPromotionAction _actionFor(String? code) {
    final action = pendingPromotionAction(code);
    return action == PendingPromotionAction.clearAndCelebrate &&
            _rung(UserRepository.instance.getCelebratedRankCode()) >=
                _rung(code)
        ? PendingPromotionAction.clearOnly
        : action;
  }

  static int _rung(String? code) =>
      kRankLadder.indexWhere((e) => e.code == code);

  /// Opens the celebration of [rankCode] over everything, once per rank: by
  /// Home's stamp, or by a tap on the promotion's notification.
  static void celebrate(NavigatorState root, String rankCode,
      {VoidCallback? onGone}) {
    if (rankByCode(rankCode) == null ||
        _actionFor(rankCode) != PendingPromotionAction.clearAndCelebrate) {
      return;
    }
    unawaited(UserRepository.instance.setCelebratedRankCode(rankCode).catchError(
        (Object e, StackTrace s) => ErrorTelemetry.recordNonFatal(e, s,
            reason: 'celebrated_rank_save')));
    unawaited(ErrorTelemetry.logEvent('rank_promotion_celebration_shown',
        message: 'rank_code=$rankCode'));
    _opening = true;
    unawaited(root.push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _Celebration(rankCode: rankCode, onGone: onGone),
    )));
    // From the next frame the screen itself says whether it is there.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _opening = false)
      ..ensureVisualUpdate();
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
    UserRepository.pendingPromotionTick.addListener(_onStamp);
  }

  /// After the frame: the stamp can come from anywhere.
  void _onStamp() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _maybeShowPendingPromotion())
      ..ensureVisualUpdate();
  }

  @override
  void dispose() {
    UserRepository.pendingPromotionTick.removeListener(_onStamp);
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

  /// The pending rank, null without a stamp or a session.
  static String? _pending() {
    try {
      return UserRepository.instance.getPendingPromotionRankCode();
    } catch (_) {
      return null; // no session open
    }
  }

  void _maybeShowPendingPromotion() {
    // Behind another tab, or under a sheet or a window: keep the stamp.
    if (!mounted || !routeOnTop(context)) return;
    if (_pending() == null) {
      return;
    }
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _open())
      // Home may be idle: without a frame this would wait for the next touch.
      ..ensureVisualUpdate();
  }

  void _open() {
    // Gone or covered since the check: the stamp stays for the next Home.
    if (!mounted || !routeOnTop(context)) return;
    final rankCode = _pending();
    if (rankCode == null) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    // Clear the slot BEFORE pushing the modal — guards against re-fire
    // if the user backgrounds the app mid-celebration.
    unawaited(UserRepository.instance.clearPendingPromotionRankCode());
    // Diagnose 8b1f3d: a floor stamp left by an older build is cleared
    // above and never shown (no route, no "shown" event).
    PendingPromotionGate.celebrate(navigator, rankCode, onGone: _onGone);
  }

  void _onGone() {
    if (mounted) widget.onClosed?.call();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The celebration, counted while it exists, so however its route goes (closed,
/// timed out, taken away by a sign-out) nothing is held back for longer. Its own
/// messenger: the app's snack bars stay on the screens below.
class _Celebration extends StatefulWidget {
  const _Celebration({required this.rankCode, required this.onGone});

  final String rankCode;
  final VoidCallback? onGone;

  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<_Celebration> {
  @override
  void initState() {
    super.initState();
    PendingPromotionGate._open++;
  }

  @override
  void dispose() {
    PendingPromotionGate._open--;
    final gone = widget.onGone;
    if (gone != null) {
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => gone())
        ..ensureVisualUpdate();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaffoldMessenger(
      child: PromotionCelebrationScreen(newRankCode: widget.rankCode));
}
