// Captain's Log (athlete state), AS1b: the ONE smoothed weight trend, in kg per
// week. Pure: values in, values out. Plan docs/plans/athlete-state-as1b.md §2;
// registry docs/architecture/athlete-state.md.
//
// The rule in one line: the user's last two weeks against the two before.
// Each half of the window is reduced to the MEDIAN of its weights and the
// MEDIAN of its weigh-in days, so one mistyped weigh-in does not move the rate
// and bunched weigh-ins do not stretch or shrink the time between the halves.
//
// Known limit (pinned in test/core/weight_trend_test.dart): a one-off step
// between the halves reads as a rate until the window passes it.
//
// AS4a-1: a reader may ask for a longer window ([dailyBurnOf]); the default is
// the one every other reader has.

import 'dart:math' as math;

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';

/// The window every reader has unless it asks for another, in IST days, today
/// included.
const int kWeightTrendWindowDays = 28;

/// Under this many days in the window (a recent goal change) there is no trend.
const int kWeightTrendMinWindowDays = 14;

/// Weigh-in days a half needs for any rate at all.
const int kWeightTrendMinDaysPerHalf = 2;

/// Weigh-in days each half needs for a usable rate (design §3; OQ-AS2).
const int kWeightTrendUsableDaysPerHalf = 4;

/// Weigh-in days each half of a full window needs for `high`.
const int kWeightTrendHighDaysPerHalf = 7;

/// The two halves' middle weigh-in days must be at least this far apart for a
/// usable rate: a shorter span turns scale noise into a large rate.
const double kWeightTrendMinCentreGapDays = 10;

/// A usable "current rate" needs a weigh-in at most this many days old.
const int kWeightTrendMaxLastWeighInAgeDays = 7;

/// A rate at or under this (kg per week, either way) is no clear movement: a
/// 28-day rate cannot be told from zero below it. Read by [weightMovementOf]
/// and by the goal forecast (toward the goal).
const double kForecastFloorKgPerWeek = 0.1;

/// A rate above this share of body weight per week is not a pace to read or to
/// forecast from (illness, water or a one-off step): twice the fastest pace the
/// app offers. Read by the same two.
const double kTrendMaxSharePerWeek = 0.015;

/// The trend over the window [fromKey] to [toKey].
///
/// [kgPerWeek] is negative when the user is losing, rounded to 3 decimals.
/// [nowKg] is the trend line's value on [toKey], never outside the weights
/// logged in the later half. Both are null for `notEnoughData`.
/// [kgPerWeekError] is the standard error of the rate, from the scatter of
/// these weigh-ins round it; null without a rate. [centreGapDays] is the
/// distance between the two halves' middle weigh-in days. [fromKey] and [toKey] are null only when today's key cannot be read.
typedef WeightTrend = ({
  FactConfidence confidence,
  double? kgPerWeek,
  double? kgPerWeekError,
  double? nowKg,
  int earlyDays,
  int lateDays,
  double? centreGapDays,
  String? fromKey,
  String? toKey,
});

/// What a trend's rate is called, whatever the goal.
enum WeightMovement {
  /// The trend is not usable.
  unknown,

  /// Faster than [kTrendMaxSharePerWeek] of the trend line's weight a week.
  fastDown,
  fastUp,

  /// At or under [kForecastFloorKgPerWeek] a week, either way.
  steady,
  down,
  up,
}

/// The movement of [t], judged on its rate, never on a printed number.
WeightMovement weightMovementOf(WeightTrend t) {
  final rate = t.kgPerWeek;
  final nowKg = t.nowKg;
  if (!t.confidence.usable || rate == null || nowKg == null) {
    return WeightMovement.unknown;
  }
  if (rate.abs() > nowKg * kTrendMaxSharePerWeek) {
    return rate < 0 ? WeightMovement.fastDown : WeightMovement.fastUp;
  }
  if (rate.abs() <= kForecastFloorKgPerWeek) return WeightMovement.steady;
  return rate < 0 ? WeightMovement.down : WeightMovement.up;
}

/// The middle one of [values], of two middle ones their mean. Not for an empty
/// list.
double medianOf(List<double> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}

double _round3(double x) {
  final r = (x * 1000).round() / 1000;
  return r == 0 ? 0.0 : r;
}

/// The squared error of a half's mean weight: how far its weigh-ins lie from the
/// line through its middle point ([centre], [mid]) with the window's own [rate],
/// so the loss itself does not count as scatter. A half has two or more.
double _meanError2(List<double> days, List<double> kgs, double centre,
    double mid, double rate) {
  var sum = 0.0;
  for (var i = 0; i < kgs.length; i++) {
    final off = kgs[i] - (mid + rate * (days[i] - centre) / 7);
    sum += off * off;
  }
  return sum / (kgs.length - 1) / kgs.length;
}

/// The weight trend of [ins] as of [todayKey].
///
/// [ins] is the output of `weighIns` / `deviceWeighIns` (one entry per IST day
/// key). The function is also safe on a list that did not pass through them: a
/// repeated day key keeps its LAST entry and counts once, and a weight that is
/// not a finite number above 0 is ignored. [sinceKey] is the day the goal last
/// changed: the window never starts before it. [windowDays] is the length asked
/// for; the bars are per half and do not change with it.
WeightTrend weightTrend(
  List<(String, double)> ins, {
  required String todayKey,
  String? sinceKey,
  int windowDays = kWeightTrendWindowDays,
}) {
  WeightTrend none(String? from, String? to, int early, int late) => (
        confidence: FactConfidence.notEnoughData,
        kgPerWeek: null,
        kgPerWeekError: null,
        nowKg: null,
        earlyDays: early,
        lateDays: late,
        centreGapDays: null,
        fromKey: from,
        toKey: to,
      );

  final today = parseDayKey(todayKey);
  if (today == null) return none(null, null, 0, 0);
  var start = today.subtract(Duration(days: windowDays - 1));
  final since = sinceKey == null ? null : parseDayKey(sinceKey);
  if (since != null && since.isAfter(start)) start = since;
  final fromKey = dayKeyOf(start);
  // Both are UTC calendar dates, so the difference is a whole number of days.
  final length = today.difference(start).inDays + 1;
  if (length <= 0) return none(fromKey, todayKey, 0, 0);

  // One weight per day of the window, keyed by day index.
  final byDay = <int, double>{};
  for (final (key, kg) in ins) {
    if (!kg.isFinite || kg <= 0) continue;
    final day = parseDayKey(key);
    if (day == null) continue;
    final d = day.difference(start).inDays;
    if (d < 0 || d > length - 1) continue;
    byDay[d] = kg;
  }
  final half = length ~/ 2;
  final earlyDay = <double>[];
  final earlyKg = <double>[];
  final lateDay = <double>[];
  final lateKg = <double>[];
  byDay.forEach((d, kg) {
    if (d < half) {
      earlyDay.add(d.toDouble());
      earlyKg.add(kg);
    } else {
      lateDay.add(d.toDouble());
      lateKg.add(kg);
    }
  });
  if (length < kWeightTrendMinWindowDays ||
      earlyKg.length < kWeightTrendMinDaysPerHalf ||
      lateKg.length < kWeightTrendMinDaysPerHalf) {
    return none(fromKey, todayKey, earlyKg.length, lateKg.length);
  }

  final earlyCentre = medianOf(earlyDay);
  final lateCentre = medianOf(lateDay);
  // Above 0 by construction: every early day is before every late day.
  final gap = lateCentre - earlyCentre;
  final lateMid = medianOf(lateKg);
  final earlyMid = medianOf(earlyKg);
  final rate = _round3((lateMid - earlyMid) / (gap / 7));
  // A median scatters by about a quarter more than a mean.
  final error = _round3(1.25 *
      math.sqrt(_meanError2(earlyDay, earlyKg, earlyCentre, earlyMid, rate) +
          _meanError2(lateDay, lateKg, lateCentre, lateMid, rate)) /
      (gap / 7));

  var lowest = lateKg.first;
  var highest = lateKg.first;
  var lastDay = lateDay.first;
  for (var i = 1; i < lateKg.length; i++) {
    if (lateKg[i] < lowest) lowest = lateKg[i];
    if (lateKg[i] > highest) highest = lateKg[i];
    if (lateDay[i] > lastDay) lastDay = lateDay[i];
  }
  final projected = lateMid + rate * (length - 1 - lateCentre) / 7;
  final nowKg = projected < lowest
      ? lowest
      : projected > highest
          ? highest
          : projected;

  final thinner =
      earlyKg.length < lateKg.length ? earlyKg.length : lateKg.length;
  final lastAgeDays = length - 1 - lastDay;
  final FactConfidence confidence;
  if (thinner < kWeightTrendUsableDaysPerHalf ||
      gap < kWeightTrendMinCentreGapDays ||
      lastAgeDays > kWeightTrendMaxLastWeighInAgeDays) {
    confidence = FactConfidence.low;
  } else if (thinner >= kWeightTrendHighDaysPerHalf &&
      length == windowDays) {
    confidence = FactConfidence.high;
  } else {
    confidence = FactConfidence.medium;
  }
  return (
    confidence: confidence,
    kgPerWeek: rate,
    kgPerWeekError: error,
    nowKg: nowKg,
    earlyDays: earlyKg.length,
    lateDays: lateKg.length,
    centreGapDays: gap,
    fromKey: fromKey,
    toKey: todayKey,
  );
}
