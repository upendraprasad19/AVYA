// AS4a-4 (OI-706), plan docs/plans/athlete-state-as4a4-burn-cards.md, D1: when
// the user's own logs give a reason to move their calorie target, and by how
// much. PURE: values in, the change or null out; it never writes.
//
// The rule in one line: the weight does not go as planned, the logs say clearly
// that it holds on another number than the target assumes, and the pace stays.
//
// AS4a-5 (docs/plans/athlete-state-as4a5-ask-to-log.md): and when to ask for
// food in the log, because the logs cannot say.

import 'dart:math' as math;

import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';
import 'package:icanbefitter/core/utils/target_inputs.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart'
    show LoggingWeek, kGoodLoggingDaysAskPerWeek, meetsLoggingAsk;

import 'burn_correction.dart';
import 'calorie_safety.dart';
import 'daily_burn.dart';
import 'proposal_catalogue.dart';

/// Under this share of the formula's burn a difference is not worth a change.
const double kBurnStepMinShare = 0.05;

/// How many standard errors the logs must lie from the burn the target stands
/// on. A raise above the formula needs more: the water a new diet loses reads as
/// a high burn.
const double kBurnClear = 1.7;
const double kBurnClearRaise = 2.5;

/// How far people's burn usually lies from the formula, as a share of it (one
/// standard deviation): the surer the reading, the more of it is taken.
const double _usualSpread = 0.10;

/// The most one card moves the correction, in percent of the formula's burn.
const int kBurnStepMaxPct = 10;

/// How far all cards together go from the formula, until the card was seen on a
/// real phone; then [kBurnCorrectionMaxPct], which readers and the database
/// accept today.
const int kBurnProposalMaxPct = 10;

/// The least a card changes the target by, in kcal; and what Full must change
/// for a Gentle beside it.
const int kCalorieStepMinKcal = 50;
const int kGentleFromKcal = 100;

/// Why the card comes. `logs`: the food log and the weight. `notForThem`: the
/// target stands under the formula for someone no card may ask to eat less.
enum BurnProposalWhy { logs, notForThem }

/// [code] `n5` when it moves back toward the formula, else `n2`. [assumedKcal]
/// is the burn the target stands on now, [burnKcal] the one the step was worked
/// out on (of the two readings of the low days the nearer to the target) and
/// [lower] whether the card lowers the target. [gentlePct] is half the step,
/// where there is one to offer.
typedef BurnProposal = ({
  ProposalCode code,
  BurnProposalWhy why,
  bool lower,
  int assumedKcal,
  double? burnKcal,
  int pct,
  BurnCorrectionChange full,
  int? gentlePct,
  BurnCorrectionChange? gentle,
});

/// The change the logs of [profile]'s owner ask for today, or null.
///
/// [reading] is this week's and [lastWeeks] the 28-day window of the same day
/// (`DailyBurnView`), [kg] the newest weight the app knows, [floorKcal] the
/// least the app plans for them. Whether a card may come so soon after another
/// calorie card is not asked here (`calorieCardRests`). [farthestPct]: how far
/// all cards together go; no caller in the app gives it.
BurnProposal? burnProposalOf(
  Map<String, dynamic> profile, {
  required DailyBurn? reading,
  required DailyBurn? lastWeeks,
  required double? kg,
  required double floorKcal,
  required DateTime now,
  required bool bodyFatCalcDisabled,
  int farthestPct = kBurnProposalMaxPct,
}) {
  final inputs = inputsOfStoredTargets(profile,
      now: now, bodyFatCalcDisabled: bodyFatCalcDisabled);
  if (inputs == null) return null;
  final formula = formulaTdeeFor(inputs);
  final stored = profile['daily_calories'];
  if (formula == null || stored is! num || !stored.isFinite) return null;
  final inForce = burnShareInForce(inputs);
  final lessFrom = lessCaloriesFromKg(profile, now);
  final mayLower = kg != null && lessFrom != null && kg >= lessFrom;

  final int to;
  final BurnProposalWhy why;
  double? logs;
  if (inForce < 0 && !mayLower) {
    to = 0;
    why = BurnProposalWhy.notForThem;
  } else if (reading != null && reading.state == DailyBurnState.known) {
    final step = _stepOf(reading, lastWeeks, targetsFor(inputs),
        formula: formula,
        inForce: inForce,
        floorKcal: floorKcal,
        farthestPct: farthestPct);
    if (step == null) return null;
    (to, logs) = step;
    why = BurnProposalWhy.logs;
  } else {
    return null;
  }

  final up = to / 100 > inForce;
  if (!up && !mayLower) return null;
  BurnCorrectionChange? changeTo(int pct) => burnCorrectionPatch(profile, pct,
      now: now, bodyFatCalcDisabled: bodyFatCalcDisabled);
  final full = changeTo(to);
  if (full == null) return null;
  final moved = (full.caloriesAfter - stored.round()) * (up ? 1 : -1);
  if (moved < kCalorieStepMinKcal) return null;

  final back = inForce != 0 && up != inForce > 0;
  int? gentlePct;
  BurnCorrectionChange? gentle;
  if (!back && moved >= kGentleFromKcal) {
    gentlePct = (((inForce * 100).round() + to) / 2).round();
    gentle = changeTo(gentlePct);
    if (gentle == null || gentle.caloriesAfter == full.caloriesAfter) {
      gentlePct = gentle = null;
    }
  }
  return (
    code: back ? ProposalCode.n5 : ProposalCode.n2,
    why: why,
    lower: !up,
    assumedKcal: targetsFor(inputs).tdee,
    burnKcal: logs,
    pct: to,
    full: full,
    gentlePct: gentlePct,
    gentle: gentle,
  );
}

/// The correction, in whole percent of [formula], that [reading] asks for when
/// the target is [now], [inForce] from the formula, and the burn it was worked
/// out on; null when it asks for none.
(int, double)? _stepOf(DailyBurn reading, DailyBurn? lastWeeks, NutritionTargets now,
    {required double formula,
    required double inForce,
    required double floorKcal,
    required int farthestPct}) {
  final burn = now.tdee.toDouble();
  // Days logged at under half may be unfinished: of the two readings of them
  // the one nearer to the target counts.
  final low = reading.kcalAsLogged!, high = reading.kcal!;
  if (low <= burn && burn <= high) return null;
  final logs = high < burn ? high : low;

  final error = reading.errorKcal! / formula;
  final apart = logs / formula - 1 - inForce;
  final up = apart > 0;
  final clear = up && logs > formula ? kBurnClearRaise : kBurnClear;
  // Written so that a number that is none (NaN) gives no card.
  if (!(apart.abs() >= math.max(kBurnStepMinShare, clear * error))) return null;

  // Whoever's weight goes as planned is asked nothing.
  final rate = reading.kgPerWeek!;
  if (!rate.isFinite) return null;
  final planned =
      (now.dailyCalories - burn) * 7 / BmrCalculator.kcalPerKgBodyWeight;
  if (up
      ? rate >= planned - kForecastFloorKgPerWeek
      : rate <= planned + kForecastFloorKgPerWeek) {
    return null;
  }

  if (!up) {
    // Too few logged weekends hide what was eaten on them, and whoever logs
    // under the least the app plans is not asked for less.
    final usualDay =
        low + rate * BmrCalculator.kcalPerKgBodyWeight / DateTime.daysPerWeek;
    if (reading.weekendsThin || usualDay < floorKcal) return null;
  }
  // The last four weeks must say the same where they say anything: a long
  // window averages over a change, and water moves faster than fat. A way back
  // up needs no second word.
  if (lastWeeks != null && !(up && inForce < 0)) {
    if (lastWeeks.state == DailyBurnState.tooFast) return null;
    final recent = lastWeeks.kcal;
    final least = kBurnStepMinShare * formula;
    if (recent != null && (up ? recent < burn + least : recent > burn - least)) {
      return null;
    }
  }

  const spread = _usualSpread * _usualSpread, most = kBurnStepMaxPct / 100;
  final step =
      (apart * spread / (spread + error * error)).clamp(-most, most);
  // Whoever stands further out already is held there, never pulled back by the
  // bound alone.
  final far = math.max(farthestPct, (inForce.abs() * 100).round());
  final to = ((inForce + step) * 100).round().clamp(-far, far);
  // Back toward the formula, never past it.
  if (inForce < 0 && up) return (math.min(0, to), logs);
  if (inForce > 0 && !up) return (math.max(0, to), logs);
  return (to, logs);
}

/// Whether the last two blocks of 7 days of a `LoggingConsistency` both hold
/// what N6 asks for. False with less than two of them.
bool logsAsAsked(List<LoggingWeek> weeks) =>
    weeks.length >= 2 &&
    weeks
        .sublist(weeks.length - 2)
        .every((w) => meetsLoggingAsk(w) && w.weekendGoodDay);

/// N6: whether to ask for food on a few days a week. [notMoving]: the app says
/// that the weight does not move toward the goal (`ForecastKind.notMoving`).
/// [reading] is this week's, null for whom no burn is shown; it must lack food:
/// not weigh-ins, and not of someone who logs, but some days far more than
/// others. Its `spread` may name the weigh-ins of the longest window; where the
/// weight is known not to move, those of the last four weeks are enough, and
/// what they lack is food. [asAsked]: [logsAsAsked] of today.
bool logAskDue({
  required bool notMoving,
  required DailyBurn? reading,
  required bool asAsked,
}) =>
    notMoving &&
    !asAsked &&
    switch (reading?.missing) {
      DailyBurnGap.foodDays ||
      DailyBurnGap.weekend ||
      DailyBurnGap.spread =>
        true,
      DailyBurnGap.weighIns ||
      DailyBurnGap.lastWeighIn ||
      // Enough was logged; what lacks is an answer, and its card asks.
      DailyBurnGap.lowDays ||
      DailyBurnGap.uneven ||
      null =>
        false,
    };

/// About how many weeks of what N6 asks for give a first reading.
int get kLogAskWeeks =>
    (kBurnMinFoodDays / kGoodLoggingDaysAskPerWeek).ceil();
