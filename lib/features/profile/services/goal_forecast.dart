// Captain's Log (athlete state), AS1b: the ONE goal forecast and its ONE
// sentence. Pure: values in, values out. Plan docs/plans/athlete-state-as1b.md
// §3 and §4; registry docs/architecture/athlete-state.md.
//
// Every existing rule is CALLED, never copied: `targetReached`,
// `validateTargetWeight`, `weightGapTenths`, `canProjectGoalDate`
// (target_weight_check.dart), `BmrCalculator.projectGoalDate` (the plan
// arithmetic) and the Maintain words of `WeightCalloutCopy`.
//
// No screen reads this file yet: the surfaces arrive with AS1b3, behind
// `enable_one_forecast`.

import 'package:icanbefitter/core/copy/weight_callout_copy.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';

/// What the forecast says. Lose and gain share the kinds.
enum ForecastKind {
  /// Nothing to say (no target, no weight, a goal with no forecast).
  none,

  /// A date from the chosen pace alone: the trend is not usable yet.
  planOnly,

  /// A date from the user's own rate.
  onTrack,

  /// A date from the user's own rate, which is under half the chosen pace.
  behind,

  /// A usable trend that is flat or points away from the target: no date.
  notMoving,

  /// The target is reached (`targetReached`, OI-638).
  reached,

  /// Maintain, inside the window (OI-518).
  maintainOnTarget,

  /// Maintain, outside the window.
  maintainOffTarget,
}

/// A trend rate toward the goal at or under this (kg per week) is "no clear
/// movement": a 28-day rate cannot be told from zero below it.
const double kForecastFloorKgPerWeek = 0.1;

/// A trend rate above this share of body weight per week is not forecast from
/// (illness, water or a one-off step): twice the fastest pace the app offers.
const double kTrendMaxSharePerWeek = 0.015;

/// `behind` needs the trend to take MORE than this many times the plan's days...
const int kBehindFactor = 2;

/// ...AND more than this many days longer than the plan.
const int kBehindMinDays = 14;

/// Past this many days a plan date is printed as "more than 2 years" (the 104
/// weeks the plan-arithmetic surfaces already use).
const int kPlanHorizonDays = 728;

/// Past this many days a trend date is printed as "more than a year".
const int kTrendHorizonDays = 364;

/// The sentence of [ForecastKind.reached] (today's string on the Reports
/// callout and the Home chart footer).
const String kGoalReachedSentence = "You've reached your goal weight!";

/// The weight the forecast starts from, and the weigh-in day it came from
/// (null when it is the profile's weight, which has no day).
typedef ForecastWeight = ({double kg, String? dayKey});

/// The forecast. [days], [weeks] and [dateKey] are set for the dated kinds
/// (`planOnly`, `onTrack`, `behind`); [weeks] is derived from [days], so the
/// printed count and date cannot disagree. [gapTenths] and [asOfDayKey] are
/// set for the Maintain kinds, from the same weight the kind was judged on.
typedef GoalForecast = ({
  ForecastKind kind,
  int? days,
  int? weeks,
  String? dateKey,
  bool beyondHorizon,
  int? gapTenths,
  String? asOfDayKey,
});

const GoalForecast _none = (
  kind: ForecastKind.none,
  days: null,
  weeks: null,
  dateKey: null,
  beyondHorizon: false,
  gapTenths: null,
  asOfDayKey: null,
);

GoalForecast _plain(ForecastKind kind) => (
      kind: kind,
      days: null,
      weeks: null,
      dateKey: null,
      beyondHorizon: false,
      gapTenths: null,
      asOfDayKey: null,
    );

GoalForecast _dated(
  ForecastKind kind,
  int days,
  DateTime today,
  int horizonDays,
) {
  return (
    kind: kind,
    days: days,
    // Never under 1: every caller passes 7 days or more (the plan arithmetic
    // and the trend both floor at one week).
    weeks: (days / 7).round(),
    dateKey: dayKeyOf(today.add(Duration(days: days))),
    beyondHorizon: days > horizonDays,
    gapTenths: null,
    asOfDayKey: null,
  );
}

/// "What does the user weigh now", for the forecast.
///
/// 1. The last weigh-in of [ins] dated on or before [todayKey], when it is
///    inside the trend window (at most 27 days before today).
/// 2. Else [profileKg] when finite and above 0: it carries every in-app
///    weigh-in and every profile edit.
/// 3. Else that older weigh-in; else null.
///
/// A weigh-in counts only when its weight is a finite number above 0: the same
/// bar as the profile weight. Of two entries on one day the LAST in [ins] wins,
/// as in `weighIns`, whose output [ins] normally is.
ForecastWeight? forecastWeightKg(
  List<(String, double)> ins, {
  required double? profileKg,
  required String todayKey,
}) {
  final today = parseDayKey(todayKey);
  (String, double)? last;
  DateTime? lastDay;
  if (today != null) {
    for (final w in ins) {
      final day = parseDayKey(w.$1);
      if (day == null || day.isAfter(today)) continue;
      if (!w.$2.isFinite || w.$2 <= 0) continue;
      if (lastDay == null || !day.isBefore(lastDay)) {
        last = w;
        lastDay = day;
      }
    }
  }
  if (last != null &&
      today!.difference(lastDay!).inDays <= kWeightTrendWindowDays - 1) {
    return (kg: last.$2, dayKey: last.$1);
  }
  if (profileKg != null && profileKg.isFinite && profileKg > 0) {
    return (kg: profileKg, dayKey: null);
  }
  if (last != null) return (kg: last.$2, dayKey: last.$1);
  return null;
}

/// The goal forecast. See the plan for the decision order; in short: Maintain
/// by distance, `reached` before any rate, a date from the user's own trend
/// when it is usable, else from the chosen pace.
GoalForecast goalForecast({
  required String goal,
  required double? targetKg,
  required ForecastWeight? latest,
  required String pacePreference,
  required WeightTrend trend,
  required String todayKey,
}) {
  final today = parseDayKey(todayKey);
  if (targetKg == null || !targetKg.isFinite || targetKg <= 0) return _none;
  if (latest == null || !latest.kg.isFinite || latest.kg <= 0) return _none;
  if (today == null) return _none;
  final latestKg = latest.kg;

  if (goal == 'general_fitness') {
    final check =
        validateTargetWeight(goal: goal, current: latestKg, target: targetKg);
    final ForecastKind kind;
    if (check == TargetWeightCheck.ok) {
      kind = ForecastKind.maintainOnTarget;
    } else if (check == TargetWeightCheck.outsideMaintainWindow) {
      kind = ForecastKind.maintainOffTarget;
    } else {
      return _none;
    }
    return (
      kind: kind,
      days: null,
      weeks: null,
      dateKey: null,
      beyondHorizon: false,
      gapTenths: weightGapTenths(latestKg, targetKg),
      asOfDayKey: latest.dayKey,
    );
  }
  if (goal != 'lose_fat' && goal != 'build_muscle') return _none;

  // Asked before the trend (OI-638). A target on the wrong side of the weight
  // is also "reached" here, so no direction check follows.
  if (targetReached(goal: goal, latest: latestKg, target: targetKg)) {
    return _plain(ForecastKind.reached);
  }

  final rate = trend.kgPerWeek;
  final fromKg = trend.nowKg;
  if (trend.confidence.usable && rate != null && fromKg != null) {
    final cut = goal == 'lose_fat';
    final toward = cut ? -rate : rate;
    if (toward <= fromKg * kTrendMaxSharePerWeek) {
      if (toward <= kForecastFloorKgPerWeek) {
        return _plain(ForecastKind.notMoving);
      }
      final distance = cut ? fromKg - targetKg : targetKg - fromKg;
      if (distance <= 0) {
        // The trend line is at the target although the last weigh-in is not
        // within its window yet.
        return _dated(ForecastKind.onTrack, 7, today, kTrendHorizonDays);
      }
      final trendWeeks = distance / toward;
      final trendDays = ((trendWeeks < 1.0 ? 1.0 : trendWeeks) * 7).round();
      final planDays = (BmrCalculator.projectGoalDate(
                currentKg: fromKg,
                targetKg: targetKg,
                pacePreference: pacePreference,
              ).weeks *
              7)
          .round();
      final behind = trendDays > planDays * kBehindFactor &&
          trendDays - planDays > kBehindMinDays;
      return _dated(
        behind ? ForecastKind.behind : ForecastKind.onTrack,
        trendDays,
        today,
        kTrendHorizonDays,
      );
    }
  }

  // The app's one gate of a plan date. With today's rules it is always open
  // here (a Cut or Build that is not "reached" is more than 0.5 kg short on
  // the right side: test "the plan-date gate is open whenever ..." pins that);
  // it is still asked, so a change to the gate reaches the forecast.
  if (canProjectGoalDate(goal: goal, current: latestKg, target: targetKg)) {
    final planDays = (BmrCalculator.projectGoalDate(
              currentKg: latestKg,
              targetKg: targetKg,
              pacePreference: pacePreference,
            ).weeks *
            7)
        .round();
    return _dated(ForecastKind.planOnly, planDays, today, kPlanHorizonDays);
  }
  return _none;
}

/// `14 Mar 2027`, or the empty string for a key that is not a day key.
String _dateLabel(String dayKey) {
  final d = parseDayKey(dayKey);
  return d == null ? '' : WeightCalloutCopy.dayMonthYear(d);
}

String _count(int weeks) => weeks == 1 ? '1 week' : '$weeks weeks';

/// The ONE forecast sentence, or null for [ForecastKind.none].
///
/// [asOfSuffix] is appended to the Maintain lines only: the caller builds it
/// with `maintainAsOfSuffix` from [GoalForecast.asOfDayKey] and leaves it empty
/// when that is null.
String? forecastSentence(
  GoalForecast f, {
  required double targetKg,
  String asOfSuffix = '',
}) {
  final target = WeightCalloutCopy.targetLabel(targetKg);
  String dated(String opening, String far, String close) => f.beyondHorizon
      ? '$opening you\'ll reach $target kg in more than $far$close'
      : '$opening you\'ll reach $target kg around '
          '${_dateLabel(f.dateKey!)} (${_count(f.weeks!)})$close';
  switch (f.kind) {
    case ForecastKind.none:
      return null;
    case ForecastKind.planOnly:
      return dated('At your chosen pace', '2 years', '');
    case ForecastKind.onTrack:
      return dated('At your current rate', 'a year', '');
    case ForecastKind.behind:
      return dated(
          'At your current rate', 'a year', ', later than your chosen pace');
    case ForecastKind.notMoving:
      return 'Your recent weigh-ins show no clear movement toward '
          '$target kg yet';
    case ForecastKind.reached:
      return kGoalReachedSentence;
    case ForecastKind.maintainOnTarget:
      return '${WeightCalloutCopy.onTargetLine(gapTenths: f.gapTenths!, target: targetKg)}'
          '$asOfSuffix';
    case ForecastKind.maintainOffTarget:
      return '${WeightCalloutCopy.offTargetLine(gapTenths: f.gapTenths!, target: targetKg)}'
          '$asOfSuffix';
  }
}
