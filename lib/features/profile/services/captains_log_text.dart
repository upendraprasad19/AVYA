// AS2b1 (OI-299): one entry of the Captain's Log as text. Pure.

import 'dart:math' show min;

import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart' show WeightMovement;
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart'
    show kLoggingWindowDays;
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

import 'captains_log.dart';
import 'daily_burn.dart';

/// [tells] is set only for an entry that cannot be shown yet: what it will say
/// one day (AS4a-2). [soFar]: what is known so far, only beside [tells].
/// [chip] is null for such an entry (the part of the screen it stands in says
/// it), for one that could not be read, and for a weight that moved too fast to
/// be a pace, or a burn that is no number: the app does not vouch for those.
typedef CaptainsLogText = ({
  String title,
  String? tells,
  String? soFar,
  List<String> lines,
  String? detail,
  String? chip,
});

/// The title of an entry, as on its card.
String captainsLogTitleOf(CaptainsLogKind kind) => switch (kind) {
      CaptainsLogKind.trainingDays => CaptainsLogCopy.trainingTitle,
      CaptainsLogKind.liftProgress => CaptainsLogCopy.liftsTitle,
      CaptainsLogKind.weightDirection => CaptainsLogCopy.weightTitle,
      CaptainsLogKind.dailyBurn => CaptainsLogCopy.burnTitle,
      CaptainsLogKind.loggingDays => CaptainsLogCopy.loggingTitle,
      CaptainsLogKind.proteinMeal => CaptainsLogCopy.proteinTitle,
      CaptainsLogKind.favouriteFoods => CaptainsLogCopy.foodsTitle,
      CaptainsLogKind.usualSleep => CaptainsLogCopy.sleepTitle,
      CaptainsLogKind.usualSteps => CaptainsLogCopy.stepsTitle,
    };

CaptainsLogText captainsLogTextOf(CaptainsLogEntry entry) {
  final title = captainsLogTitleOf(entry.kind);
  final (List<String> lines, String? detail) = switch (entry.state) {
    CaptainsLogState.failed => ([CaptainsLogCopy.failed], null),
    CaptainsLogState.needsMore => _needsMore(entry),
    CaptainsLogState.noPattern => _noPattern(entry),
    CaptainsLogState.known => _known(entry),
  };
  return (
    title: title,
    tells:
        entry.state == CaptainsLogState.needsMore ? _tells(entry.kind) : null,
    soFar: _soFar(entry.soFar),
    lines: lines,
    detail: detail,
    chip: _chip(entry),
  );
}

String? _soFar(CaptainsLogReading? soFar) => switch (soFar) {
      PlannedBurnReading(:final kcal, :final learned, :final target) =>
        CaptainsLogCopy.burnPlanned(kcal,
            learned: learned,
            target: target?.kcal,
            direction: target?.direction ?? 0),
      UsualSleepReading(:final minutes, :final nights) =>
        CaptainsLogCopy.sleepSoFar(minutes, nights),
      UsualStepsReading(:final steps, :final days) =>
        CaptainsLogCopy.stepsSoFar(steps, days),
      _ => null,
    };

String _tells(CaptainsLogKind kind) => switch (kind) {
      CaptainsLogKind.trainingDays => CaptainsLogCopy.trainingTells,
      CaptainsLogKind.liftProgress => CaptainsLogCopy.liftsTells,
      CaptainsLogKind.weightDirection => CaptainsLogCopy.weightTells,
      CaptainsLogKind.dailyBurn => CaptainsLogCopy.burnTells,
      CaptainsLogKind.loggingDays => CaptainsLogCopy.loggingTells,
      CaptainsLogKind.proteinMeal => CaptainsLogCopy.proteinTells,
      CaptainsLogKind.favouriteFoods => CaptainsLogCopy.foodsTells,
      CaptainsLogKind.usualSleep => CaptainsLogCopy.sleepTells,
      CaptainsLogKind.usualSteps => CaptainsLogCopy.stepsTells,
    };

String? _chip(CaptainsLogEntry entry) => switch (entry.state) {
      CaptainsLogState.failed || CaptainsLogState.needsMore => null,
      CaptainsLogState.noPattern
          when entry.kind == CaptainsLogKind.weightDirection ||
              entry.kind == CaptainsLogKind.dailyBurn =>
        null,
      // "Going down" with a mark beside it reads as praise.
      _ when entry.reading is WeightDirectionReading &&
          (entry.reading! as WeightDirectionReading).movement ==
              WeightMovement.down &&
          !(entry.reading! as WeightDirectionReading).mayLose =>
        null,
      _ when entry.kind == CaptainsLogKind.dailyBurn =>
        entry.confidence == FactConfidence.high
            ? CaptainsLogCopy.chipGood
            : CaptainsLogCopy.chipRough,
      _ => entry.confidence == FactConfidence.high
          ? CaptainsLogCopy.chipStrong
          : CaptainsLogCopy.chipGood,
    };

String _weightNeedsMore(WeightDirectionReading reading) =>
    reading.windowTooShort
        ? CaptainsLogCopy.weightNeedsTime
        : CaptainsLogCopy.weightNeedsMore(reading.windowDays);

(List<String>, String?) _needsMore(CaptainsLogEntry entry) {
  if (entry.kind == CaptainsLogKind.dailyBurn) {
    return _burnNeedsMore(entry.reading! as DailyBurnReading);
  }
  final sentence = _needsMoreLine(entry);
  final count = _progressLine(entry);
  if (count == null) return ([sentence], null);
  // These two ask for more than the days they count: the sentence stays.
  final asksForMore = entry.kind == CaptainsLogKind.usualSleep ||
      entry.kind == CaptainsLogKind.usualSteps;
  return ([count], asksForMore ? sentence : null);
}

/// The entry's count, or where it starts; null without a count.
String? _progressLine(CaptainsLogEntry entry) {
  final p = entry.progress;
  if (p == null) return null;
  final have = p.have, need = p.need;
  return switch (entry.kind) {
    CaptainsLogKind.trainingDays => have == 0
        ? CaptainsLogCopy.trainingStart
        : _trainingSoFar(entry.reading! as TrainingSoFarReading),
    CaptainsLogKind.proteinMeal => have == 0
        ? CaptainsLogCopy.proteinStart
        : CaptainsLogCopy.proteinProgress(have, need),
    CaptainsLogKind.favouriteFoods => have == 0
        ? CaptainsLogCopy.foodsStart
        : CaptainsLogCopy.foodsProgress(have, need, p.slot!),
    // These two are left out without a day to count.
    CaptainsLogKind.usualSleep => CaptainsLogCopy.sleepProgress(have, need),
    CaptainsLogKind.usualSteps => CaptainsLogCopy.stepsProgress(have, need),
    // No count, or (the burn) two of them: `_burnNeedsMore` words those.
    CaptainsLogKind.liftProgress ||
    CaptainsLogKind.weightDirection ||
    CaptainsLogKind.dailyBurn ||
    CaptainsLogKind.loggingDays =>
      null,
  };
}

String _trainingSoFar(TrainingSoFarReading r) =>
    CaptainsLogCopy.trainingProgress(
      r.sessions,
      TrainingSoFarReading.sessionsNeed,
      r.spanDays,
      TrainingSoFarReading.spanNeed,
    );

/// The first bar that is not met. The two counts together, whichever is short;
/// under a window the last goal change cut they start over, so that is said.
(List<String>, String?) _burnNeedsMore(DailyBurnReading r) =>
    switch (r.missing!) {
      DailyBurnGap.foodDays || DailyBurnGap.weighIns => (
          [
            CaptainsLogCopy.burnProgress(
              min(r.foodDays, kBurnMinFoodDays),
              kBurnMinFoodDays,
              min(r.weighInDays, kBurnMinWeighIns),
              kBurnMinWeighIns,
            ),
          ],
          r.windowDays < kBurnWindows.first
              ? '${CaptainsLogCopy.burnFoodDay} ${CaptainsLogCopy.burnFromGoal}'
              : CaptainsLogCopy.burnFoodDay,
        ),
      DailyBurnGap.lastWeighIn => ([CaptainsLogCopy.burnNeedsWeighIn], null),
      DailyBurnGap.lowDays => ([CaptainsLogCopy.burnNeedsAnswers], null),
      DailyBurnGap.weekend => ([CaptainsLogCopy.burnNeedsWeekend], null),
      DailyBurnGap.spread => ([CaptainsLogCopy.burnNeedsSpread], null),
      DailyBurnGap.uneven => (
          [CaptainsLogCopy.burnUneven],
          CaptainsLogCopy.burnUnevenDetail,
        ),
    };

String _needsMoreLine(CaptainsLogEntry entry) => switch (entry.kind) {
      CaptainsLogKind.weightDirection =>
        _weightNeedsMore(entry.reading! as WeightDirectionReading),
      CaptainsLogKind.trainingDays => entry.idle
          ? CaptainsLogCopy.trainingIdle
          : CaptainsLogCopy.trainingNeedsMore,
      CaptainsLogKind.liftProgress => CaptainsLogCopy.liftsNeedsMore,
      // `_burnNeedsMore` words it.
      CaptainsLogKind.dailyBurn => CaptainsLogCopy.burnFoodDay,
      CaptainsLogKind.loggingDays => CaptainsLogCopy.loggingNeedsMore,
      CaptainsLogKind.proteinMeal => CaptainsLogCopy.proteinNeedsMore,
      CaptainsLogKind.favouriteFoods => CaptainsLogCopy.foodsNeedsMore,
      CaptainsLogKind.usualSleep => CaptainsLogCopy.sleepNeedsMore,
      CaptainsLogKind.usualSteps => CaptainsLogCopy.stepsNeedsMore,
    };

(List<String>, String?) _noPattern(CaptainsLogEntry entry) =>
    switch (entry.kind) {
      CaptainsLogKind.trainingDays => (
          [CaptainsLogCopy.trainingNoPattern],
          null,
        ),
      CaptainsLogKind.weightDirection =>
        (entry.reading! as WeightDirectionReading).movement ==
                WeightMovement.fastDown
            ? (
                [CaptainsLogCopy.weightFastDown],
                CaptainsLogCopy.weightFastDownDetail,
              )
            : (
                [CaptainsLogCopy.weightFastUp],
                CaptainsLogCopy.weightFastUpDetail,
              ),
      CaptainsLogKind.dailyBurn
          when (entry.reading! as DailyBurnReading).tooLow =>
        ([CaptainsLogCopy.burnTooLow], null),
      CaptainsLogKind.dailyBurn =>
        (entry.reading! as DailyBurnReading).state == DailyBurnState.tooFast
            ? (
                [CaptainsLogCopy.burnTooFast],
                CaptainsLogCopy.burnTooFastDetail,
              )
            : (
                [CaptainsLogCopy.burnDoesNotFit],
                CaptainsLogCopy.burnDoesNotFitDetail,
              ),
      CaptainsLogKind.loggingDays => (
          [
            CaptainsLogCopy.loggingNone(
                (entry.reading! as LoggingDaysReading).windowDays),
          ],
          null,
        ),
      // `proteinMealEntry` never answers noPattern.
      CaptainsLogKind.proteinMeal => (
          [CaptainsLogCopy.proteinNoneShort],
          null,
        ),
      CaptainsLogKind.favouriteFoods => (
          [CaptainsLogCopy.foodsNoPattern],
          null,
        ),
      // `liftProgressEntry`, `usualSleepEntry` and `usualStepsEntry` never
      // answer noPattern.
      CaptainsLogKind.liftProgress => ([CaptainsLogCopy.liftsNeedsMore], null),
      CaptainsLogKind.usualSleep => ([CaptainsLogCopy.sleepNeedsMore], null),
      CaptainsLogKind.usualSteps => ([CaptainsLogCopy.stepsNeedsMore], null),
    };

String _liftLine(String name, LiftProgress progress) {
  final early = progress.early!, late = progress.late!;
  final from = CaptainsLogCopy.liftSet(early.weight, early.reps);
  final to = CaptainsLogCopy.liftSet(late.weight, late.reps);
  return switch (progress.movement!) {
    LiftMovement.up => CaptainsLogCopy.liftUp(name, from, to),
    LiftMovement.down => CaptainsLogCopy.liftDown(name, from, to),
    LiftMovement.steady => CaptainsLogCopy.liftSteady(name, from, to),
  };
}

(List<String>, String?) _burnKnown(CaptainsLogEntry entry) {
  final r = entry.reading! as DailyBurnReading;
  final from = r.fromKcal, to = r.toKcal!;
  return (
    [
      from == null
          ? CaptainsLogCopy.burnAtMost(to)
          : CaptainsLogCopy.burnRange(from, to),
    ],
    [
      CaptainsLogCopy.burnDetail(
        foodDays: r.foodDays,
        weighInDays: r.weighInDays,
        windowDays: r.windowDays,
        asOfKey: r.asOfKey,
        atMost: from == null,
      ),
      if (from == null)
        CaptainsLogCopy.burnUnlogged
      else if (r.lowDaysWiden)
        CaptainsLogCopy.burnLowDays
      else if (entry.confidence != FactConfidence.high)
        r.windowDays < kBurnWindows.first
            ? CaptainsLogCopy.burnEarly
            : CaptainsLogCopy.burnWide,
    ].join(' '),
  );
}

(List<String>, String?) _known(CaptainsLogEntry entry) => switch (entry.reading!) {
      DailyBurnReading() => _burnKnown(entry),
      // Only ever a reading of `needsMore`.
      TrainingSoFarReading() => ([CaptainsLogCopy.trainingNeedsMore], null),
      PlannedBurnReading() => ([CaptainsLogCopy.burnFoodDay], null),
      TrainingDaysReading(:final weekdays, :final hour) => (
          [CaptainsLogCopy.trainingDays(weekdays)],
          hour == null ? null : CaptainsLogCopy.trainingHour(hour),
        ),
      LiftProgressReading(:final lifts) => (
          [for (final l in lifts) _liftLine(l.name, l.progress)],
          lifts.any((l) => l.progress.movement == LiftMovement.down)
              ? '${CaptainsLogCopy.liftsDetail} '
                  '${CaptainsLogCopy.liftsDownDetail}'
              : CaptainsLogCopy.liftsDetail,
        ),
      WeightDirectionReading(
        :final movement,
        :final perWeek,
        :final metric,
        :final windowDays,
      ) =>
        (
          [
            switch (movement) {
              WeightMovement.down =>
                CaptainsLogCopy.weightDown(perWeek!, metric: metric),
              WeightMovement.up =>
                CaptainsLogCopy.weightUp(perWeek!, metric: metric),
              _ => CaptainsLogCopy.weightSteady,
            },
          ],
          CaptainsLogCopy.weightDetail(windowDays),
        ),
      LoggingDaysReading(:final goodDays, :final windowDays) => (
          [CaptainsLogCopy.loggingDays(goodDays, windowDays)],
          CaptainsLogCopy.loggingDetail,
        ),
      ProteinMealReading(:final sentence) => (
          [sentence ?? CaptainsLogCopy.proteinNoneShort],
          CaptainsLogCopy.proteinDetail(kLoggingWindowDays),
        ),
      FavouriteFoodsReading(:final meals, :final windowDays) => (
          [for (final m in meals) CaptainsLogCopy.foodsMeal(m.slot, m.foods)],
          CaptainsLogCopy.foodsDetail(windowDays),
        ),
      UsualSleepReading(:final minutes, :final nights) => (
          [CaptainsLogCopy.sleepUsual(minutes)],
          CaptainsLogCopy.sleepDetail(nights),
        ),
      UsualStepsReading(:final steps, :final days) => (
          [CaptainsLogCopy.stepsUsual(steps)],
          CaptainsLogCopy.stepsDetail(days),
        ),
    };
