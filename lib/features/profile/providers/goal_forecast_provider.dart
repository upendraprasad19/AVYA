// AS1b3 (OI-711): the ONE provider of the goal forecast. Every forecast site
// reads it, and only with `enable_one_forecast` ON (`OneForecastFlag`). The
// Captain's Log (AS2b2, behind `enable_captains_log`) reads the weight trend it
// carries and nothing else.
// Plan docs/plans/athlete-state-as1b3.md, Design 2.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';

import '../services/goal_forecast_view.dart';

// A site imports THIS file alone: the provider, the record type, the kind
// enum and the three kind predicates. The builder `goalForecastViewOf` is not
// handed out, so no site can build a second view from inputs of its own.
export '../services/goal_forecast_view.dart'
    show
        GoalForecastView,
        ForecastKind,
        GoalForecast,
        forecastOpensPaceSheet,
        forecastShowsPaceBasis,
        forecastReachedOverride;

/// The forecast view of the signed-in user, or null (signed out, or the Hive
/// session not open).
///
/// The guard chain of `goalReachedProvider`: the token first (`'<anon>'`
/// returns null), then the Hive owner (a token set while the session is
/// closing: no box is read), then the profile, the weigh-ins and the restore
/// tick. Rebuilt at the day rollover (`DayRolloverObserver`), because "today"
/// is read here and neither source provider is invalidated at midnight.
final goalForecastProvider = Provider<GoalForecastView?>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  if (token == '<anon>') return null;
  if (HiveUserSession.currentOwnerFullId == null) return null;
  final profile = ref.watch(userProfileProvider);
  final history = ref.watch(weightHistoryProvider);
  ref.watch(restoreCompletedTickProvider);
  return goalForecastViewOf(
    profile: profile,
    ins: weighIns([for (final e in history) (e.date, e.weight)]),
    now: nowWall(),
  );
});
