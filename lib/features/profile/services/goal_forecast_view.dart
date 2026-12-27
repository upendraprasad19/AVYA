// AS1b3 (OI-711): what a screen needs of the ONE goal forecast, built from the
// stored profile and the weigh-ins. Pure: values in, values out, no widget
// import, no clock read (the caller passes `now`).
// Plan docs/plans/athlete-state-as1b3.md, Design 2; registry
// docs/architecture/athlete-state.md.
//
// This is the ONLY file under lib/ that calls the forecast rules
// (`weightTrend`, `forecastWeightKg`, `goalForecast`, `forecastSentence`):
// test/contracts/athlete_state_registry_test.dart holds that.

import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';

import 'goal_change_stamp.dart';
import 'goal_forecast.dart';
import 'maintain_as_of.dart';

// Two TYPES and nothing else: a file that imports this one can name a kind,
// and cannot call a rule.
export 'goal_forecast.dart' show ForecastKind, GoalForecast;

/// The forecast, its one sentence (null when there is nothing to say) and the
/// weight the forecast was JUDGED on: the last weigh-in at most 27 days old,
/// else the profile weight (`forecastWeightKg`). A `planOnly` date counts from
/// that weight; an `onTrack` / `behind` date counts from the trend line, which
/// is not carried here.
///
/// [trend] is the weight trend the forecast was made from, unchanged. The
/// Captain's Log (AS2b2) and the slower pace's card (AS8b) read it and nothing
/// else of the view; no forecast place reads it.
typedef GoalForecastView = ({
  GoalForecast forecast,
  String? sentence,
  double? weightKg,
  WeightTrend trend,
});

/// The view of [profile] and [ins] as of [now].
///
/// [ins] is one weigh-in per day (the output of `weighIns`). [now] is a wall
/// instant: the IST day is taken here, once. Total: every stored value is
/// type-checked, never cast, and every rule called is total.
GoalForecastView goalForecastViewOf({
  required Map<dynamic, dynamic> profile,
  required List<(String, double)> ins,
  required DateTime now,
}) {
  final rawGoal = profile['primary_goal'];
  final rawTarget = profile['target_weight_kg'];
  final rawCurrent = profile['current_weight_kg'];
  final rawPace = profile['pace_preference'];
  final goal = rawGoal is String ? rawGoal : '';
  final targetKg = rawTarget is num ? rawTarget.toDouble() : null;
  final profileKg = rawCurrent is num ? rawCurrent.toDouble() : null;
  final pace = rawPace is String ? rawPace : 'balanced';

  final todayKey = istDateStr(now);
  final trend = weightTrend(
    ins,
    todayKey: todayKey,
    sinceKey: goalRestartDayKey(profile, todayKey: todayKey),
  );
  final latest = forecastWeightKg(ins, profileKg: profileKg, todayKey: todayKey);
  final forecast = goalForecast(
    goal: goal,
    targetKg: targetKg,
    latest: latest,
    pacePreference: pace,
    trend: trend,
    todayKey: todayKey,
  );
  final asOfDayKey = forecast.asOfDayKey;
  final sentence = targetKg == null
      ? null
      : forecastSentence(
          forecast,
          targetKg: targetKg,
          asOfSuffix: asOfDayKey == null
              ? ''
              : maintainAsOfSuffix(lastDateKey: asOfDayKey, now: now),
        );
  return (
    forecast: forecast,
    sentence: sentence,
    weightKg: latest?.kg,
    trend: trend,
  );
}

/// The kinds for which the pace sheet has something to explain: a Cut or
/// Build not yet reached. For these the view's weight, the target and the
/// sentence are never null.
bool forecastOpensPaceSheet(ForecastKind kind) => switch (kind) {
      ForecastKind.planOnly ||
      ForecastKind.onTrack ||
      ForecastKind.behind ||
      ForecastKind.notMoving =>
        true,
      ForecastKind.none ||
      ForecastKind.reached ||
      ForecastKind.maintainOnTarget ||
      ForecastKind.maintainOffTarget =>
        false,
    };

/// The pace sheet's "Based on 0.5% body-weight change per week ..." line is
/// true only for a date counted from the chosen pace alone.
bool forecastShowsPaceBasis(ForecastKind kind) => kind == ForecastKind.planOnly;

/// The Home chart footer's "reached" row. true: show it; false: hide it; null:
/// the forecast has no opinion (Maintain on target, no forecast), so the
/// chart's own rule decides, as before this landing.
///
/// `maintainOffTarget` is false: that user is more than the Maintain window
/// from the target on the weight the forecast reads, so the chart's own rule
/// could call them "reached" only from a different weight (a weigh-in older
/// than the forecast accepts, or one dated after today).
bool? forecastReachedOverride(ForecastKind kind) => switch (kind) {
      ForecastKind.reached => true,
      ForecastKind.planOnly ||
      ForecastKind.onTrack ||
      ForecastKind.behind ||
      ForecastKind.notMoving ||
      ForecastKind.maintainOffTarget =>
        false,
      ForecastKind.maintainOnTarget || ForecastKind.none => null,
    };
