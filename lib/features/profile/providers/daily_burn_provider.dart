// AS4a-1 (plan docs/plans/athlete-state-as4a1-daily-burn.md, D3): the ONE
// provider of what the signed-in user burns. Its reader is the Captain's Log.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/age_years.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart'
    show recentDays;

import '../services/calorie_safety.dart';
import '../services/daily_burn.dart';
import '../services/goal_change_stamp.dart' show dayUpTo, goalChangeDayKey;
import '../services/low_food_days.dart';
import '../services/progress_review_findings.dart' show veryLowIntake;
import 'goal_forecast_provider.dart';
import 'low_food_days_provider.dart';
import 'profile_provider.dart';

/// This week's [reading], and the least the app ever plans for this user: no
/// number under it is printed. [lastWeeks] is the 28-day window of the same day,
/// for a change of the target (AS4a-4): a long window averages over what changed
/// since. Null when the reading is no number or is that window itself.
/// [tooLow]: the user eats very little now (the Progress Review's rule, over its
/// 28 days): no number is shown and nobody is asked to confirm such days.
/// [restingKcal]: what the body needs at rest; null when that cannot be said.
typedef DailyBurnView = ({
  DailyBurn reading,
  DailyBurn? lastWeeks,
  double floorKcal,
  bool tooLow,
  double? restingKcal,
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
        gender: p['gender'] is String ? p['gender'] as String : null,
        cm: heightCmOf(p)?.toDouble(),
        age: ageYearsOn(p['date_of_birth'], nowWall()),
        fat: p['body_fat_percent'] is num
            ? (p['body_fat_percent'] as num).toDouble()
            : null,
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
  final resting = _restingKcal(
      kg: kg, cm: who.cm, age: who.age, gender: who.gender, fat: who.fat);
  final answers = ref.watch(lowFoodDaysProvider);
  final tooLow = veryLowIntake(recentDays(history.days, history.todayKey),
      gender: who.gender);
  final reading = dailyBurnThisWeek(days, ins,
      todayKey: history.todayKey,
      sinceKey: since,
      restingKcal: resting,
      answers: answers);
  final shortest = kBurnWindows.last;
  return (
    reading: reading,
    lastWeeks: reading.state == DailyBurnState.known &&
            reading.windowDays > shortest
        ? dailyBurnOf(days, ins,
            asOfKey: reading.asOfKey,
            sinceKey: since,
            windows: [shortest],
            restingKcal: resting,
            answers: answers)
        : null,
    floorKcal: who.floorKcal,
    tooLow: tooLow,
    restingKcal: resting,
  );
});

/// The low days to ask about, the newest first: of the window that gave the
/// number, or of the longest one while there is none. Not a part of
/// [DailyBurnView]: a new list is never equal, and each meal would build again
/// whatever reads the burn.
final lowDaysToAskProvider = Provider.autoDispose<List<LowFoodDay>>((ref) {
  final view = ref.watch(dailyBurnProvider);
  if (view == null || view.tooLow) return const [];
  final history = ref.watch(nutritionHistoryProvider);
  return lowDaysToAsk([for (final j in history.days) j.day],
      fromKey: dayKeyOf(parseDayKey(view.reading.asOfKey)!
          .subtract(Duration(days: view.reading.windowDays - 1))),
      todayKey: history.todayKey,
      restingKcal: view.restingKcal,
      answers: ref.watch(lowFoodDaysProvider));
});

/// What the body needs at rest, or null when that cannot be said. The stored
/// `bmr` is not asked: it is of the day the targets were made.
double? _restingKcal(
    {required double kg,
    required double? cm,
    required int? age,
    required String? gender,
    required double? fat}) {
  if (cm == null || age == null || gender == null) return null;
  final bmr = BmrCalculator.calculateBmr(
    weightKg: kg,
    heightCm: cm,
    age: age,
    gender: gender,
    bodyFatPercent: BmrCalculator.bodyFatForCalc(fat,
        disabled:
            HiveService.instance.configBox.get('disable_bodyfat_calc') == true),
  );
  return bmr > 0 ? bmr : null;
}
