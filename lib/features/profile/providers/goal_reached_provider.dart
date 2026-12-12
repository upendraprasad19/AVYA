import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

import '../services/goal_reached.dart';
import '../services/goal_reached_seen.dart';
import '../services/photo_timeline_stats.dart';

/// The Home "target reached" card's state (weight photo timeline, slice 3b;
/// plan `docs/plans/weight-photo-goal-reached.md`): the reached target to
/// celebrate, or null.
///
/// Rebuilds on sign-in / sign-out / account switch (the auth token), a
/// profile change, a weigh-in, a completed restore, and the day rollover
/// (`DayRolloverObserver._doRolloverWithRef`: the card goes away when the
/// day the target was reached is more than 6 days old).
///
/// The anonymous token and a missing Hive owner return null BEFORE the seen
/// mark is read. An unreadable mark returns null too.
class GoalReachedNotifier extends Notifier<GoalReached?> {
  /// The account this build answered for (written in [build] only, read in
  /// [dismiss] only).
  String? _token;
  String? _owner;

  /// The token of the previous build: a change clears [_dismissed].
  String? _lastToken;

  /// The card dismissed in this session, honoured until its write has landed
  /// (a Hive put shows in the box only after its disk write).
  (String, String)? _dismissed;

  @override
  GoalReached? build() {
    final token = ref.watch(authUserIdTokenProvider);
    if (token != _lastToken) {
      _dismissed = null;
      _lastToken = token;
    }
    _token = token;
    _owner = null;
    if (token == '<anon>') return null;
    final owner = HiveUserSession.currentOwnerFullId;
    if (owner == null) return null;
    _owner = owner;

    final profile = ref.watch(userProfileProvider);
    final history = ref.watch(weightHistoryProvider);
    ref.watch(restoreCompletedTickProvider);
    // Type-checked, never cast: a wrongly typed stored value is "no card".
    final rawGoal = profile['primary_goal'];
    final rawTarget = profile['target_weight_kg'];
    if (rawGoal is! String || rawTarget is! num) return null;
    final reached = goalReachedFor(
      goal: rawGoal,
      target: rawTarget.toDouble(),
      ins: photoTimelineWeighIns(history),
      todayKey: istDateStr(nowWall()),
    );
    if (reached == null) return null;
    if (_dismissed == (token, reached.marker)) return null;
    return switch (GoalReachedSeen.read()) {
      GoalReachedSeenUnreadable() => null,
      GoalReachedSeenMarker(:final marker) when marker == reached.marker =>
        null,
      _ => reached,
    };
  }

  /// Closes the card and remembers it. False (nothing changed, nothing
  /// written) when no card is showing or the account is no longer the one
  /// the card was built for.
  bool dismiss() {
    if (!ref.mounted) return false;
    final shown = state;
    if (shown == null) return false;
    final token = ref.read(authUserIdTokenProvider);
    final owner = HiveUserSession.currentOwnerFullId;
    if (token == '<anon>' || token != _token) return false;
    if (owner == null || owner != _owner) return false;
    _dismissed = (token, shown.marker);
    state = null;
    // The box is resolved inside `write` before its first await: same
    // synchronous stretch as the account check above.
    unawaited(GoalReachedSeen.write(shown.marker));
    return true;
  }
}

final goalReachedProvider =
    NotifierProvider<GoalReachedNotifier, GoalReached?>(GoalReachedNotifier.new);
