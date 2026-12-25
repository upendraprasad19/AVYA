// AS4a-1 (plan docs/plans/athlete-state-as4a1-daily-burn.md, D3): the ONE
// provider of what the signed-in user burns. Its reader is the Captain's Log.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';

import '../services/burn_correction_flag.dart';
import '../services/calorie_safety.dart';
import '../services/daily_burn.dart';
import '../services/goal_change_stamp.dart' show dayUpTo, goalChangeDayKey;
import 'goal_forecast_provider.dart';
import 'profile_provider.dart';

/// This week's [reading], and the least the app ever plans for this user: no
/// number under it is printed. [lastWeeks] is the 28-day window of the same day,
/// for a change of the target (AS4a-4): a long window averages over what changed
/// since. Null when the reading is no number or is that window itself, and with
/// the calorie cards switched off.
typedef DailyBurnView = ({
  DailyBurn reading,
  DailyBurn? lastWeeks,
  double floorKcal,
});

/// Null when signed out, while the session is closing, and for a user the app
/// shows no such number ([burnShownFromKg]).
///
/// Food, weigh-ins and today are those of the food history, which follows meals,
/// weigh-ins, a restore and the day rollover; of the profile it follows only
/// what decides the answer: a write of anything else leaves that record equal
/// and nothing is computed again. Nothing is stored.
final dailyBurnProvider = Provider.autoDispose<DailyBurnView?>((ref) {
  final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
  if (token == '<anon>') return null;
  if (HiveUserSession.currentOwnerFullId == null) return null;
  final who = ref.watch(userProfileProvider.select((p) => (
        fromKg: burnShownFromKg(p, nowWall()),
        floorKcal: BmrCalculator.calorieFloorOf(
            p['gender'] is String ? p['gender'] as String : null),
        changedOn: goalChangeDayKey(p),
      )));
  final fromKg = who.fromKg;
  if (fromKg == null) return null;
  // The newest weight the app knows; the profile's can lag behind a synced one.
  final kg = ref.watch(goalForecastProvider.select((v) => v?.weightKg));
  if (kg == null || kg < fromKg) return null;
  final history = ref.watch(nutritionHistoryProvider);
  final days = [for (final j in history.days) j.day];
  final ins = weighIns([for (final e in history.weights) (e.date, e.weight)]);
  final since = dayUpTo(who.changedOn, history.todayKey);
  final reading = dailyBurnThisWeek(days, ins,
      todayKey: history.todayKey, sinceKey: since);
  final shortest = kBurnWindows.last;
  return (
    reading: reading,
    lastWeeks:
        BurnCorrectionFlag.enabled &&
                reading.state == DailyBurnState.known &&
                reading.windowDays > shortest
            ? dailyBurnOf(days, ins,
                asOfKey: reading.asOfKey,
                sinceKey: since,
                windows: [shortest])
            : null,
    floorKcal: who.floorKcal,
  );
});
