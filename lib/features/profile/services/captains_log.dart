// AS2b1 (OI-299): the Captain's Log, assembled from the RESULTS of the learned
// facts. Pure: values in, values out, no Hive, no widget, and no clock but the
// target resolver's (`plannedTargetOf`, for an incomplete stored pack). It computes
// no fact of its own (design decision 25; docs/architecture/athlete-state.md).
// Plans docs/plans/athlete-state-as2b-captains-log-screen.md, D1, D2, D5;
// athlete-state-as2b2-weight-direction.md, D3 (the weight entry);
// athlete-state-as2d4-bonus-entries.md (usual sleep, usual steps);
// athlete-state-as5a2-lift-progress.md, D4 (lift progress);
// athlete-state-as4a1-daily-burn.md, D4 (daily burn);
// athlete-state-as4a2-whats-coming.md, D1 (how far an entry is);
// captains-log-early-numbers.md (what is known until then).

import 'dart:math' show max, min;

import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/nutrition_targets_resolver.dart'
    show resolveBaseMacroTargets;
import 'package:icanbefitter/core/utils/weight_change.dart' show roundChange;
import 'package:icanbefitter/core/utils/weight_trend.dart'
    show
        WeightMovement,
        WeightTrend,
        kWeightTrendMinCentreGapDays,
        weightMovementOf;
import 'package:icanbefitter/core/utils/weight_units.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

import 'daily_burn.dart';
import 'health_habits.dart'
    show UsualFact, kUsualSleepMedium, kUsualStepsMedium;

/// The entries, in the order they are shown.
enum CaptainsLogKind {
  trainingDays,

  /// Left out, like the last two, for a user without the data.
  liftProgress,
  weightDirection,

  /// Left out for a user the app shows no such number (`burnShownFromKg`).
  dailyBurn,
  loggingDays,
  proteinMeal,
  favouriteFoods,

  /// These two are there only for a user who has the data.
  usualSleep,
  usualSteps,
}

enum CaptainsLogState {
  /// There is a reading to show.
  known,

  /// Enough data, and nothing has settled.
  noPattern,

  /// Under the bar.
  needsMore,

  /// The entry could not be computed.
  failed,
}

/// What an entry says. One subclass a kind.
sealed class CaptainsLogReading {
  const CaptainsLogReading();
}

class TrainingDaysReading extends CaptainsLogReading {
  const TrainingDaysReading({required this.weekdays, required this.hour});

  /// ISO weekdays, ascending.
  final List<int> weekdays;

  /// The usual hour (IST) of a stored completion; null without one.
  final int? hour;
}

/// Training days before the entry shows: both counts its rule asks for, none
/// over its need.
class TrainingSoFarReading extends CaptainsLogReading {
  TrainingSoFarReading({required int sessions, required int spanDays})
      : sessions = min(sessions, sessionsNeed),
        spanDays = min(spanDays, spanNeed);

  static const int sessionsNeed = kPatternUsableSessions;
  static const int spanNeed = kPatternUsableSpanDays;

  final int sessions;

  /// The days from the first of them to the last, both counted.
  final int spanDays;
}

class LiftProgressReading extends CaptainsLogReading {
  const LiftProgressReading({required this.lifts});

  /// The lifts shown, the most logged first; each one is usable.
  final List<({String name, LiftProgress progress})> lifts;
}

/// The direction of the user's weight: a rate, never a target or a verdict.
class WeightDirectionReading extends CaptainsLogReading {
  const WeightDirectionReading({
    required this.movement,
    required this.perWeek,
    required this.metric,
    required this.windowDays,
    this.mayLose = true,
  });

  final WeightMovement movement;

  /// False for somebody no card may ask to eat less (`lessCaloriesFromKg`): a
  /// weight that goes down is stated to them without a mark of quality.
  final bool mayLose;

  /// The rate without its sign, one decimal, in the user's unit; null when the
  /// trend has no rate.
  final double? perWeek;
  final bool metric;

  /// The days the trend looks at, first and last included; below 1 when the day
  /// the goal was set is after today.
  final int windowDays;

  /// Under this many days daily weigh-ins never give a usable trend: the two
  /// halves' middle days are half the window apart. (Weigh-ins bunched at both
  /// ends can, from 14 days or so; the entry is then known and nobody asks.)
  bool get windowTooShort => windowDays < 2 * kWeightTrendMinCentreGapDays;
}

/// The calories that keep the user's weight level, as a range; or how far the
/// learning is.
class DailyBurnReading extends CaptainsLogReading {
  const DailyBurnReading({
    required this.state,
    required this.missing,
    required this.fromKcal,
    required this.toKcal,
    required this.foodDays,
    required this.weighInDays,
    required this.windowDays,
    required this.asOfKey,
    required this.lowDaysWiden,
    this.tooLow = false,
  });

  final DailyBurnState state;
  final DailyBurnGap? missing;

  /// The range, to the nearest hundred; both null without an estimate.
  /// [fromKcal] is also null when it would be under the app's calorie floor;
  /// [toKcal] is then that floor or more.
  final int? fromKcal;
  final int? toKcal;
  final int foodDays;
  final int weighInDays;
  final int windowDays;

  /// The last day looked at.
  final String asOfKey;
  final bool lowDaysWiden;

  /// The user eats so little that no number is read from it (`veryLowIntake`).
  final bool tooLow;
}

class LoggingDaysReading extends CaptainsLogReading {
  const LoggingDaysReading({required this.goodDays, required this.windowDays});

  final int goodDays;

  /// The days counted; the last one is yesterday.
  final int windowDays;
}

class ProteinMealReading extends CaptainsLogReading {
  const ProteinMealReading({required this.sentence});

  /// The History screen's sentence about the short meal; null: none is short.
  final String? sentence;
}

class FavouriteFoodsReading extends CaptainsLogReading {
  const FavouriteFoodsReading({required this.meals, required this.windowDays});

  /// Slot and food names, in the order of [kMealSlots].
  final List<({String slot, List<String> foods})> meals;
  final int windowDays;
}

class UsualSleepReading extends CaptainsLogReading {
  const UsualSleepReading({required this.minutes, required this.nights});

  /// The middle night, to the nearest ten minutes from ten.
  final int minutes;
  final int nights;
}

class UsualStepsReading extends CaptainsLogReading {
  const UsualStepsReading({required this.steps, required this.days});

  /// The middle day, to the nearest hundred from 1,000.
  final int steps;

  /// The days with steps among those checked.
  final int days;
}

/// The burn the calorie target stands on today: the formula's, or the user's own
/// accepted correction ([learned]). Early only, never a reading of the logs.
class PlannedBurnReading extends CaptainsLogReading {
  const PlannedBurnReading(
      {required this.kcal, required this.learned, this.target});

  /// To the nearest hundred.
  final int kcal;
  final bool learned;

  /// The calorie target the user is shown; null when none can be read.
  final PlannedTarget? target;
}

/// The calorie target beside the planned burn. [direction]: -1 the target is
/// lower to lose, 1 higher to gain, 0 no reason is claimed.
typedef PlannedTarget = ({int kcal, int direction});

/// The target Nutrition shows for [profile] (the same resolver), and which way
/// the stored goal takes it from the burn. A reason is claimed only when the
/// target lies that side of both the stored burn and the rounded one on screen:
/// a calorie floor can leave a cut's target above the burn.
PlannedTarget? plannedTargetOf(Map<String, dynamic> profile) {
  final double? stored;
  try {
    stored = resolveBaseMacroTargets(profile)?['daily_calories'];
  } catch (_) {
    return null;
  }
  if (stored == null || !(stored > 0 && stored < 1e5)) return null;
  final kcal = stored.round();
  final tdee = profile['tdee'];
  var direction = switch (profile['primary_goal']) {
    'lose_fat' => -1,
    'build_muscle' || 'strength' => 1,
    _ => 0,
  };
  if (direction != 0) {
    final shown = tdee is num && tdee.isFinite ? (tdee / 100).round() * 100 : null;
    if (shown == null ||
        !((kcal - (tdee as num)) * direction > 0 &&
            (kcal - shown) * direction > 0)) {
      direction = 0;
    }
  }
  return (kcal: kcal, direction: direction);
}

/// How far an entry is from its first reading: [have] of the [need] days its own
/// rule asks for, always fewer. [slot]: the meal those days are of (usual foods).
typedef CaptainsLogProgress = ({int have, int need, String? slot});

/// Null when the count is full and something else is missing: the entry's own
/// sentence says what.
CaptainsLogProgress? _progress(int have, int need, [String? slot]) =>
    have < need ? (have: have, need: need, slot: slot) : null;

/// Of two counts that are both needed the one further behind, by its share (as
/// far: the first); the text names both.
CaptainsLogProgress? _furtherBehind((int, int) a, (int, int) b) =>
    a.$1 * b.$2 <= b.$1 * a.$2 ? _progress(a.$1, a.$2) : _progress(b.$1, b.$2);

class CaptainsLogEntry {
  const CaptainsLogEntry({
    required this.kind,
    required this.state,
    this.confidence = FactConfidence.notEnoughData,
    this.reading,
    this.idle = false,
    this.progress,
    this.soFar,
  });

  const CaptainsLogEntry.failed(this.kind)
      : state = CaptainsLogState.failed,
        confidence = FactConfidence.notEnoughData,
        reading = null,
        idle = false,
        progress = null,
        soFar = null;

  final CaptainsLogKind kind;
  final CaptainsLogState state;
  final FactConfidence confidence;

  /// Set for [CaptainsLogState.known], and for any other state whose text
  /// depends on it (no good logging day; a fast or an unknown weight; the burn).
  final CaptainsLogReading? reading;

  /// Training days only: enough sessions, but none lately.
  final bool idle;

  /// Only for [CaptainsLogState.needsMore], and null there for an entry that
  /// waits for time or compares one stretch with another.
  final CaptainsLogProgress? progress;

  /// Only for [CaptainsLogState.needsMore]: what is known so far, for its card
  /// alone. Not in [reading], which the coach and the Progress Review repeat as
  /// a fact.
  final CaptainsLogReading? soFar;
}

class CaptainsLog {
  const CaptainsLog(this.entries);

  final List<CaptainsLogEntry> entries;

  bool get hasKnown =>
      entries.any((e) => e.state == CaptainsLogState.known);
  bool get hasFailed =>
      entries.any((e) => e.state == CaptainsLogState.failed);
}

/// At most this many foods a meal.
const int kCaptainsLogFoodsPerMeal = 3;

/// At most this many lifts.
const int kCaptainsLogLifts = 3;

/// Every kind once, in order. [build] makes one entry, or null for one the user
/// has no data for: it is left out. It may throw: the entry is then `failed`,
/// [onError] hears it and the others are still built.
CaptainsLog captainsLogOf(
  CaptainsLogEntry? Function(CaptainsLogKind kind) build, {
  required void Function(CaptainsLogKind kind, Object error, StackTrace stack)
      onError,
}) {
  final entries = <CaptainsLogEntry>[];
  for (final kind in CaptainsLogKind.values) {
    try {
      final entry = build(kind);
      if (entry != null) entries.add(entry);
    } catch (e, st) {
      onError(kind, e, st);
      entries.add(CaptainsLogEntry.failed(kind));
    }
  }
  return CaptainsLog(List.unmodifiable(entries));
}

CaptainsLogEntry trainingDaysEntry(TrainingPattern pattern, int? usualHour) {
  const kind = CaptainsLogKind.trainingDays;
  if (!pattern.confidence.usable) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.needsMore,
      confidence: pattern.confidence,
      // At the bar and still not usable: only the recency cap does that.
      idle: pattern.sessions >= kPatternUsableSessions &&
          pattern.spanDays >= kPatternUsableSpanDays,
      progress: _furtherBehind((pattern.sessions, kPatternUsableSessions),
          (pattern.spanDays, kPatternUsableSpanDays)),
      reading: TrainingSoFarReading(
          sessions: pattern.sessions, spanDays: pattern.spanDays),
    );
  }
  if (pattern.usualWeekdays.isEmpty) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.noPattern,
      confidence: pattern.confidence,
    );
  }
  return CaptainsLogEntry(
    kind: kind,
    state: CaptainsLogState.known,
    confidence: pattern.confidence,
    reading:
        TrainingDaysReading(weekdays: pattern.usualWeekdays, hour: usualHour),
  );
}

/// The usable ones of [lifts], those with the most days first. The log shows the
/// first [kCaptainsLogLifts]; the Progress Review's strength section more.
List<({String name, LiftProgress progress})> usableLifts(
        Map<String, LiftProgress> lifts) =>
    [
      for (final MapEntry(key: name, value: progress) in lifts.entries)
        if (progress.confidence.usable) (name: name, progress: progress),
    ]..sort((a, b) {
        final byDays = b.progress.loggedDays.compareTo(a.progress.loggedDays);
        if (byDays != 0) return byDays;
        final byLast = b.progress.lastDay!.compareTo(a.progress.lastDay!);
        return byLast != 0 ? byLast : a.name.compareTo(b.name);
      });

/// [lifts] is `liftsProgress`: null without any. The usable lifts with the most
/// days, never those that moved best; as sure as the least sure one shown.
CaptainsLogEntry? liftProgressEntry(Map<String, LiftProgress> lifts) {
  const kind = CaptainsLogKind.liftProgress;
  if (lifts.isEmpty) return null;
  final usable = usableLifts(lifts);
  if (usable.isEmpty) {
    return const CaptainsLogEntry(
        kind: kind, state: CaptainsLogState.needsMore);
  }
  final shown = usable.take(kCaptainsLogLifts).toList();
  return CaptainsLogEntry(
    kind: kind,
    state: CaptainsLogState.known,
    confidence: shown.every((l) => l.progress.confidence == FactConfidence.high)
        ? FactConfidence.high
        : FactConfidence.medium,
    reading: LiftProgressReading(lifts: List.unmodifiable(shown)),
  );
}

/// The window of [trend] is under 28 days only when the profile holds the day the
/// goal was set. Throws when the trend has no window (today's key unreadable).
CaptainsLogEntry weightDirectionEntry(WeightTrend trend,
    {required bool metric, bool mayLose = true}) {
  final from = parseDayKey(trend.fromKey ?? '');
  final to = parseDayKey(trend.toKey ?? '');
  if (from == null || to == null) throw StateError('weight trend: no window');
  final movement = weightMovementOf(trend);
  final rate = trend.kgPerWeek;
  return CaptainsLogEntry(
    kind: CaptainsLogKind.weightDirection,
    state: switch (movement) {
      WeightMovement.unknown => CaptainsLogState.needsMore,
      WeightMovement.fastDown ||
      WeightMovement.fastUp =>
        CaptainsLogState.noPattern,
      WeightMovement.steady ||
      WeightMovement.down ||
      WeightMovement.up =>
        CaptainsLogState.known,
    },
    confidence: trend.confidence,
    reading: WeightDirectionReading(
      movement: movement,
      perWeek: rate == null
          ? null
          : roundChange(rate.abs() * (metric ? 1 : kLbsPerKg)),
      metric: metric,
      windowDays: to.difference(from).inDays + 1,
      mayLose: mayLose,
    ),
  );
}

/// [burn] null: a user the app shows no such number. [floorKcal], the least the
/// app ever plans for them: no number under it is handed out. [planned]: what the
/// target stands on until the logs give a number. [tooLow]: no number and no
/// question for somebody who eats this little (`veryLowIntake`).
CaptainsLogEntry? dailyBurnEntry(DailyBurn? burn,
    {required double floorKcal,
    ({int kcal, bool learned})? planned,
    PlannedTarget? target,
    bool tooLow = false}) {
  if (burn == null) return null;
  final kcal = tooLow ? null : burn.kcal, error = burn.errorKcal;
  int hundreds(double x) => (x / 100).round() * 100;
  int? from, to;
  if (kcal != null && error != null) {
    final half = dailyBurnHalfRange(kcal, error);
    from = hundreds(kcal - half);
    if (from < floorKcal) from = null;
    to = max(hundreds(kcal + half), floorKcal.round());
  }
  return CaptainsLogEntry(
    kind: CaptainsLogKind.dailyBurn,
    state: tooLow ? CaptainsLogState.noPattern : switch (burn.state) {
      DailyBurnState.known => CaptainsLogState.known,
      DailyBurnState.needsMore => CaptainsLogState.needsMore,
      DailyBurnState.tooFast ||
      DailyBurnState.doesNotFit =>
        CaptainsLogState.noPattern,
    },
    confidence: burn.confidence,
    progress: !tooLow && burn.state == DailyBurnState.needsMore
        ? _furtherBehind((burn.foodDays, kBurnMinFoodDays),
            (burn.weighInDays, kBurnMinWeighIns))
        : null,
    soFar: !tooLow &&
            burn.state == DailyBurnState.needsMore &&
            planned != null &&
            planned.kcal >= floorKcal &&
            planned.kcal <= kBurnMaxKcal
        ? PlannedBurnReading(
            kcal: planned.kcal, learned: planned.learned, target: target)
        : null,
    reading: DailyBurnReading(
      state: burn.state,
      missing: burn.missing,
      fromKcal: from,
      toKcal: to,
      foodDays: burn.foodDays,
      weighInDays: burn.weighInDays,
      windowDays: burn.windowDays,
      asOfKey: burn.asOfKey,
      lowDaysWiden: burn.lowDaysWiden,
      tooLow: tooLow,
    ),
  );
}

CaptainsLogEntry loggingDaysEntry(LoggingConsistency logging) {
  const kind = CaptainsLogKind.loggingDays;
  if (!logging.confidence.usable) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.needsMore,
      confidence: logging.confidence,
    );
  }
  return CaptainsLogEntry(
    kind: kind,
    state: logging.goodDays == 0
        ? CaptainsLogState.noPattern
        : CaptainsLogState.known,
    confidence: logging.confidence,
    reading: LoggingDaysReading(
      goodDays: logging.goodDays,
      windowDays: logging.windowDays,
    ),
  );
}

/// [sentence] and [fullDays] are `slotProteinLine` and `proteinFullDays` of the
/// same days.
CaptainsLogEntry proteinMealEntry(ProteinShortFact fact, String? sentence,
    {required int? fullDays}) {
  const kind = CaptainsLogKind.proteinMeal;
  if (!fact.confidence.usable) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.needsMore,
      confidence: fact.confidence,
      progress: fullDays == null ? null : _progress(fullDays, kSlotMinDays),
    );
  }
  return CaptainsLogEntry(
    kind: kind,
    state: CaptainsLogState.known,
    confidence: fact.confidence,
    reading: ProteinMealReading(sentence: sentence),
  );
}

/// [bySlot] is `topFoods(slot:)` for each meal, over the [windowDays] days of
/// the logging fact.
CaptainsLogEntry favouriteFoodsEntry(
  Map<String, TopFoods> bySlot, {
  required int windowDays,
}) {
  const kind = CaptainsLogKind.favouriteFoods;
  final meals = <({String slot, List<String> foods})>[];
  FactConfidence? lowest;
  FactConfidence? best;
  var nearest = (count: 0, slot: kMealSlots.first);
  for (final slot in kMealSlots) {
    final foods = bySlot[slot];
    if (foods == null) continue;
    final confidence = favouriteFoodsConfidence(foods);
    if (best == null || confidence.index > best.index) best = confidence;
    if (foods.itemisedDays > nearest.count) {
      nearest = (count: foods.itemisedDays, slot: slot);
    }
    if (!confidence.usable || foods.favourites.isEmpty) continue;
    if (lowest == null || confidence.index < lowest.index) lowest = confidence;
    meals.add((
      slot: slot,
      foods: [
        for (final f in foods.favourites.take(kCaptainsLogFoodsPerMeal)) f.name,
      ],
    ));
  }
  if (lowest != null) {
    return CaptainsLogEntry(
      kind: kind,
      state: CaptainsLogState.known,
      confidence: lowest,
      reading: FavouriteFoodsReading(meals: meals, windowDays: windowDays),
    );
  }
  final sample = best ?? FactConfidence.notEnoughData;
  return CaptainsLogEntry(
    kind: kind,
    state:
        sample.usable ? CaptainsLogState.noPattern : CaptainsLogState.needsMore,
    confidence: sample,
    progress: _progress(nearest.count, kFavouriteMediumDays, nearest.slot),
  );
}

/// Null without any night to count.
CaptainsLogEntry? usualSleepEntry(UsualFact? fact) => _usualEntry(
      CaptainsLogKind.usualSleep,
      fact,
      kUsualSleepMedium,
      (f) {
        final minutes = max(1, (f.middle * 60).round());
        return UsualSleepReading(
          minutes: minutes < 10 ? minutes : (minutes / 10).round() * 10,
          nights: f.count,
        );
      },
      most: 24,
    );

/// Null without any day to count.
CaptainsLogEntry? usualStepsEntry(UsualFact? fact) => _usualEntry(
      CaptainsLogKind.usualSteps,
      fact,
      kUsualStepsMedium,
      (f) => UsualStepsReading(
        steps: f.middle < 1000
            ? f.middle.round()
            : (f.middle / 100).round() * 100,
        days: f.count,
      ),
      most: 100000,
    );

/// [most]: the largest middle that can be true.
CaptainsLogEntry? _usualEntry(CaptainsLogKind kind, UsualFact? fact, int need,
    CaptainsLogReading Function(UsualFact fact) read,
    {required double most}) {
  if (fact == null) return null;
  final usable = fact.confidence.usable;
  return CaptainsLogEntry(
    kind: kind,
    state: usable ? CaptainsLogState.known : CaptainsLogState.needsMore,
    confidence: fact.confidence,
    reading: usable ? read(fact) : null,
    progress: usable ? null : _progress(fact.count, need),
    // A damaged stored value is no middle to round, and no reason to fail.
    soFar: usable || !(fact.middle > 0 && fact.middle <= most)
        ? null
        : read(fact),
  );
}
