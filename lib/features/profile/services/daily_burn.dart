// AS4a-1 (plan docs/plans/athlete-state-as4a1-daily-burn.md, D2): about how
// many logged calories a day hold the user's weight, from their own food logs
// and weigh-ins. PURE: values in, values out, no Hive, no clock.
//
// The rule in one line: what they log on a usual day, less what the change of
// weight says they ate too much (or too little).
//
// What it cannot see: food nobody logged. Someone who logs a share of the food
// gets the number in LOGGED calories, which is what their target is held
// against too.

import 'dart:math' as math;

import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';

import 'low_food_days.dart';

/// The windows asked, in days up to the day of the reading: the longest that
/// passes answers.
const List<int> kBurnWindows = [56, 42, 28];

/// Food days a window needs: in all, in each half, and at a weekend (as many on
/// other days).
const int kBurnMinFoodDays = 14;
const int kBurnMinFoodDaysPerHalf = 6;
const int kBurnMinWeekendDays = 2;

/// Weigh-in days a window needs: the trend's own bar, twice.
const int kBurnMinWeighIns = 2 * kWeightTrendUsableDaysPerHalf;

/// What the user's own numbers cannot show (water in the first weeks of a new
/// target, a monthly cycle, days not logged), as a share of the estimate when
/// the two halves are [_tunedGapDays] apart. Tuned on simulated users.
const double kBurnBlindShare = 0.12;
const double _tunedGapDays = 14;

/// A food day under this share of the user's middle food day is a low day or one
/// they did not finish logging; nothing tells which.
const double kBurnLowDayShare = 0.5;

/// One in this many food days may be a low day nobody answered for
/// ([FoodDayStand.unanswered]); with more of them the window gives no number.
/// Leaving out the days of somebody who fasts once a week makes the number too
/// high: right for 42 % of such users, against 84 % with those days in.
const int kBurnUnansweredOneIn = 10;

/// The error, as a share of the estimate, up to which a reading is a good one,
/// and the least the shown range is wide either way.
const double kBurnHighErrorShare = 0.10;

/// Over this share of the estimate the error leaves a range that says nothing.
const double kBurnMaxErrorShare = 1 / 3;

/// No adult holds their weight on less, or on more: outside these the food or
/// the weigh-ins are wrong.
const double kBurnMinKcal = 800;
const double kBurnMaxKcal = 6000;

enum DailyBurnState {
  /// Under a bar; [DailyBurn.missing] says which.
  needsMore,

  /// Every window that passed the bars holds a weight that moves too fast.
  tooFast,

  /// Even the upper end is under [kBurnMinKcal], or the estimate is over
  /// [kBurnMaxKcal].
  doesNotFit,
  known,
}

/// What a window is short of; the first one that applies.
/// `lowDays`: too many low days are not answered for ([kBurnUnansweredOneIn]).
enum DailyBurnGap {
  foodDays,
  weighIns,
  lastWeighIn,
  lowDays,
  weekend,
  spread,
  uneven,
}

/// [kcal] and [errorKcal] (one standard error) only when [state] is `known`.
/// [foodDays], [weighInDays] and [windowDays] (the days really looked at) are
/// those of the window that answered; with `needsMore` those of the longest
/// window, which is the user's progress, with its [missing]. [asOfKey] is the
/// last day looked at. [kcalAsLogged] is the estimate with every food day taken
/// as it was logged: under [kcal] by what the low days, which may be unfinished
/// ones, add to the middle and to the error. [lowDaysWiden]: without that part
/// the error is at most a tenth of [kcal], with it it is more.
/// For whoever wants to change a target with it (AS4a-4), of the window that
/// answered: [kgPerWeek], the change of weight the estimate was made with, and
/// [weekendsThin], when weekend days were logged less than half as often as the
/// others.
typedef DailyBurn = ({
  DailyBurnState state,
  FactConfidence confidence,
  double? kcal,
  double? errorKcal,
  double? kcalAsLogged,
  double? kgPerWeek,
  int foodDays,
  int weighInDays,
  int windowDays,
  String asOfKey,
  bool lowDaysWiden,
  bool weekendsThin,
  DailyBurnGap? missing,
});

/// [whole]: the user said this low day was all they ate.
typedef _Food = ({int day, double kcal, bool weekend, bool whole});

/// No day before this one is in any window of this week: the longest one can end
/// on Monday, up to six days before [todayKey].
String oldestBurnDay(String todayKey) =>
    dayKeyOf(parseDayKey(mondayOfDayKey(todayKey))!
        .subtract(Duration(days: kBurnWindows.first)));

/// The reading of this week: as of its Monday while that is `known`, else as of
/// [todayKey]. So a first reading comes the day it can, and from the next Monday
/// on it changes once a week. Throws when [todayKey] is no day.
DailyBurn dailyBurnThisWeek(
  List<NutritionDay> days,
  List<(String, double)> ins, {
  required String todayKey,
  String? sinceKey,
  List<int> windows = kBurnWindows,
  double? restingKcal,
  Map<String, LowDayAnswer> answers = const {},
}) {
  final monday = mondayOfDayKey(todayKey);
  if (monday != todayKey) {
    final reading = dailyBurnOf(days, ins,
        asOfKey: monday,
        sinceKey: sinceKey,
        windows: windows,
        restingKcal: restingKcal,
        answers: answers);
    if (reading.state == DailyBurnState.known) return reading;
  }
  return dailyBurnOf(days, ins,
      asOfKey: todayKey,
      sinceKey: sinceKey,
      windows: windows,
      restingKcal: restingKcal,
      answers: answers);
}

/// The burn of the user whose history is [days] and whose weigh-ins are [ins]
/// (one a day, as `weighIns` gives them), as of [asOfKey]; the food of that day
/// is still being logged and does not count. [sinceKey]: the day the goal last
/// changed; nothing before it counts. A day under half of [restingKcal] counts
/// only with the user's word for it in [answers]; null: every day counts.
DailyBurn dailyBurnOf(
  List<NutritionDay> days,
  List<(String, double)> ins, {
  required String asOfKey,
  String? sinceKey,
  List<int> windows = kBurnWindows,
  double? restingKcal,
  Map<String, LowDayAnswer> answers = const {},
}) {
  DailyBurn? progress;
  DailyBurn? tooFast;
  for (final windowDays in windows) {
    final trend = weightTrend(ins,
        todayKey: asOfKey, sinceKey: sinceKey, windowDays: windowDays);
    final from = parseDayKey(trend.fromKey ?? '');
    final asOf = parseDayKey(asOfKey);
    if (from == null || asOf == null) throw StateError('daily burn: no window');
    final length = math.max(0, asOf.difference(from).inDays + 1);
    final (:food, :unanswered) =
        _foodDays(days, from, length, restingKcal, answers);
    DailyBurn answer(DailyBurnState state,
            {double? kcal,
            double? error,
            double? asLogged,
            bool lowDaysWiden = false,
            DailyBurnGap? missing}) =>
        (
          state: state,
          confidence: kcal == null
              ? FactConfidence.notEnoughData
              : error! <= kBurnHighErrorShare * kcal
                  ? FactConfidence.high
                  : FactConfidence.medium,
          kcal: kcal,
          errorKcal: error,
          kcalAsLogged: asLogged,
          kgPerWeek: kcal == null ? null : trend.kgPerWeek,
          foodDays: food.length,
          weighInDays: trend.earlyDays + trend.lateDays,
          windowDays: length,
          asOfKey: asOfKey,
          lowDaysWiden: lowDaysWiden,
          weekendsThin: kcal != null && _weekendsThin(food, from, length),
          missing: missing,
        );

    final missing = _missing(trend, food, unanswered, length, ins, asOf);
    if (missing != null) {
      progress ??= answer(DailyBurnState.needsMore, missing: missing);
      continue;
    }
    final movement = weightMovementOf(trend);
    if (movement == WeightMovement.fastDown ||
        movement == WeightMovement.fastUp) {
      tooFast ??= answer(DailyBurnState.tooFast);
      continue;
    }
    final (:kcal, :error, :lowDays) = _estimate(trend, food);
    if (kcal + dailyBurnHalfRange(kcal, error) < kBurnMinKcal ||
        kcal > kBurnMaxKcal) {
      return answer(DailyBurnState.doesNotFit);
    }
    if (error > kBurnMaxErrorShare * kcal) {
      // A shorter window only knows less.
      progress ??= answer(DailyBurnState.needsMore, missing: DailyBurnGap.uneven);
      continue;
    }
    return answer(DailyBurnState.known,
        kcal: kcal,
        error: error,
        asLogged: kcal - lowDays,
        lowDaysWiden: error > kBurnHighErrorShare * kcal &&
            error - lowDays <= kBurnHighErrorShare * kcal);
  }
  return tooFast ?? progress!;
}

/// How far the shown range reaches either way: the error, never under a tenth.
/// No reading claims better, because a change of the last weeks is still
/// averaged into it.
double dailyBurnHalfRange(double kcal, double error) =>
    math.max(error, kBurnHighErrorShare * kcal);

/// The food days of the [length] days from [from] on, the last one not counted,
/// and how many low ones are left out until the user answers for them.
({List<_Food> food, int unanswered}) _foodDays(
    List<NutritionDay> days,
    DateTime from,
    int length,
    double? restingKcal,
    Map<String, LowDayAnswer> answers) {
  final byDay = <int, NutritionDay>{};
  for (final d in days) {
    final date = parseDayKey(d.date);
    if (date == null) continue;
    final day = date.difference(from).inDays;
    if (day >= 0 && day < length - 1) byDay[day] = d;
  }
  final food = <_Food>[];
  var unanswered = 0;
  for (final MapEntry(key: day, value: d) in byDay.entries) {
    if (!isGoodLoggingDay(d) || !d.calories.isFinite || d.calories <= 0) {
      continue;
    }
    final stand = foodDayStandOf(d, restingKcal: restingKcal, answers: answers);
    switch (stand) {
      case FoodDayStand.unanswered:
        unanswered++;
      case FoodDayStand.unfinished:
        break;
      case FoodDayStand.normal || FoodDayStand.confirmed:
        food.add((
          day: day,
          kcal: d.calories,
          weekend: isWeekendDayKey(d.date),
          whole: stand == FoodDayStand.confirmed,
        ));
    }
  }
  return (food: food, unanswered: unanswered);
}

/// Whether weekend days were logged less than half as often as the other days of
/// the [length] days from [from] on, the last one not counted.
bool _weekendsThin(List<_Food> food, DateTime from, int length) {
  final weekends = [
    for (var i = 0; i < length - 1; i++)
      if (from.add(Duration(days: i)).weekday >= DateTime.saturday) i,
  ].length;
  final others = length - 1 - weekends;
  final logged = food.where((f) => f.weekend).length;
  return 2 * logged * others < (food.length - logged) * weekends;
}

DailyBurnGap? _missing(WeightTrend trend, List<_Food> food, int unanswered,
    int length, List<(String, double)> ins, DateTime asOf) {
  final logged = food.length + unanswered;
  final tooManyOpen = unanswered * kBurnUnansweredOneIn > logged;
  // Enough days were logged and only the answers lack: no word of logging more.
  final answersLack = tooManyOpen && logged >= kBurnMinFoodDays;
  if (food.length < kBurnMinFoodDays && !answersLack) {
    return DailyBurnGap.foodDays;
  }
  if (trend.earlyDays + trend.lateDays < kBurnMinWeighIns) {
    return DailyBurnGap.weighIns;
  }
  // At the count above there is a weigh-in in the window; how old is the last?
  final fresh = ins.any((e) {
    final day = parseDayKey(e.$1);
    if (day == null || !e.$2.isFinite || e.$2 <= 0) return false;
    final age = asOf.difference(day).inDays;
    return age >= 0 && age <= kWeightTrendMaxLastWeighInAgeDays;
  });
  if (!fresh) return DailyBurnGap.lastWeighIn;
  if (answersLack) return DailyBurnGap.lowDays;
  final weekend = food.where((f) => f.weekend).length;
  if (weekend < kBurnMinWeekendDays) return DailyBurnGap.weekend;
  final early = food.where((f) => f.day < length ~/ 2).length;
  if (!trend.confidence.usable ||
      food.length - weekend < kBurnMinWeekendDays ||
      early < kBurnMinFoodDaysPerHalf ||
      food.length - early < kBurnMinFoodDaysPerHalf) {
    return DailyBurnGap.spread;
  }
  return null;
}

/// The estimate and its standard error in kcal a day; [lowDays] is the part of
/// that error the low days cause.
({double kcal, double error, double lowDays}) _estimate(
    WeightTrend trend, List<_Food> food) {
  final weekend = [for (final f in food) if (f.weekend) f.kcal];
  final other = [for (final f in food) if (!f.weekend) f.kcal];
  const perKgWeek = BmrCalculator.kcalPerKgBodyWeight / 7;
  final usual = _usualDay(other, weekend);
  final kcal = usual - trend.kgPerWeek! * perKgWeek;

  final weight = trend.kgPerWeekError! * perKgWeek;
  final spread = (_squares(other) + _squares(weekend)) / (food.length - 2);
  final foodPart = spread * (25 / 49 / other.length + 4 / 49 / weekend.length);
  final blind = kcal *
      kBurnBlindShare *
      math.pow(_tunedGapDays / trend.centreGapDays!, 1.5);
  final error = math.sqrt(weight * weight + foodPart + blind * blind);

  // The low days were low, or they were not finished: the range spans both. One
  // the user answered for was low.
  final cut = kBurnLowDayShare * _middle([...other, ...weekend]);
  List<double> finished({required bool atWeekend}) {
    final all = [for (final f in food) if (f.weekend == atWeekend) f];
    final rest = [for (final f in all) if (f.whole || f.kcal >= cut) f.kcal];
    return rest.isEmpty ? [for (final f in all) f.kcal] : rest;
  }

  final lowDays =
      (_usualDay(finished(atWeekend: false), finished(atWeekend: true)) - usual) /
          2;
  return (kcal: kcal + lowDays, error: error + lowDays, lowDays: lowDays);
}

/// Two weekend days in seven, however many of each were logged.
double _usualDay(List<double> other, List<double> weekend) =>
    (5 * _mean(other) + 2 * _mean(weekend)) / 7;

double _middle(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double _mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;

double _squares(List<double> v) {
  final m = _mean(v);
  return v.fold(0, (sum, x) => sum + (x - m) * (x - m));
}
