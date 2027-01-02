// What the Sunday recap and the weekly aim say (first month 5, plan
// docs/plans/2026-12-29-first-month-5-sunday-recap.md). Pure: days are IST
// `YYYY-MM-DD`.

import 'dart:math';

import 'package:icanbefitter/core/copy/week_recap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/weekly_aim_store.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart'
    show ExercisePR;
import 'package:icanbefitter/features/train/services/exercise_pr_series.dart';
import 'package:intl/intl.dart';

/// Protein days asked for, unless the last aim was missed.
const int kProteinAimDays = 4;

/// The Monday of the week that is told on [today]: its own on a Sunday, else
/// the one that ended last Sunday.
String recapMonday(DateTime today) => dayKeyOf(DateTime(
    today.year,
    today.month,
    today.day -
        (today.weekday == DateTime.sunday ? 6 : today.weekday + 6)));

String mondayAfter(String monday) => DaySwapRules.addDays(monday, 7);

/// `Monday`.
String weekdayOf(String day) =>
    DateFormat('EEEE').format(DaySwapRules.utcDate(day));

typedef RecapWorkout = ({String day, String name, int? minutes});

/// One week as it stands. [protein] is null without a protein target.
typedef WeekFacts = ({
  List<StripDay> days,
  int done,
  int planned,
  int meals,
  int? protein,

  /// The names of the workouts done, by day.
  Map<String, String> doneNames,
});

/// Nothing of the plan and nothing logged: the person was not here yet.
bool isEmptyWeek(WeekFacts week) =>
    week.planned == 0 &&
    week.meals == 0 &&
    week.days.every((d) =>
        d.status == CalendarDayStatus.none ||
        d.row?['reason'] == 'pre_onboarding');

/// Protein days among [days]: full days that are over, 90 % of the target.
int? proteinDaysOf(List<JudgedDay> days, String todayKey) {
  if (!days.any((d) => (d.target?.protein ?? 0) > 0)) return null;
  return days
      .where((d) =>
          (d.target?.protein ?? 0) > 0 &&
          hitOf(d, HitKind.protein, todayKey) == true)
      .length;
}

// ── The headline ─────────────────────────────────────────────────

/// [gold] is the last sentence of [text].
typedef RecapHeadline = ({String text, String gold});

RecapHeadline _headline(String start, String gold) =>
    (text: '$start $gold', gold: gold);

/// [first]: no workout before this week. [openToday]: today's is not done yet.
RecapHeadline recapHeadline(WeekFacts week,
    {required bool first, required bool openToday}) {
  if (week.planned == 0) {
    return _headline(WeekRecapCopy.rest, WeekRecapCopy.planHere);
  }
  if (week.done == 0) {
    return _headline(WeekRecapCopy.quiet, WeekRecapCopy.planHere);
  }
  return _headline(
      WeekRecapCopy.counts(week.done, week.planned),
      week.done == week.planned
          ? (first ? WeekRecapCopy.firstFull : WeekRecapCopy.full)
          : openToday && week.done == week.planned - 1
              ? WeekRecapCopy.oneOpen
              : WeekRecapCopy.partial);
}

RecapHeadline resultHeadline(AimResult r, {required bool running}) {
  final aim = r.aim;
  return switch (aim.kind) {
    AimKind.protein => _headline(WeekRecapCopy.saidDays(aim.goal),
        WeekRecapCopy.haveDays(r.have, soFar: running && !r.met)),
    AimKind.workout => _headline(WeekRecapCopy.saidWorkout(aimTitle(aim)),
        r.met ? WeekRecapCopy.didIt : WeekRecapCopy.stillWaiting),
    AimKind.restart => _headline(
        WeekRecapCopy.saidOne,
        r.met ? WeekRecapCopy.did(r.have) : WeekRecapCopy.stillWaiting),
  };
}

/// `WK 2`, or the free extra week's `H1`.
String? weekSeal(List<StripDay> days) {
  for (final d in days) {
    if (rowHoldOrdinal(d.row) case final hold?) return holdIdentityLabel(hold);
  }
  for (final d in days) {
    final week = d.row?['week'];
    if (week is int && week > 0) return 'WK $week';
  }
  return null;
}

// ── The best lift ────────────────────────────────────────────────

typedef BestLift = ({String label, String value, String note});

/// The heaviest set of the days [from] to [to], with its reps; without one, the
/// most reps in one set. [rows]: every logged exercise.
BestLift? bestLiftOf(
    List<Map<String, dynamic>> rows, String from, String to) {
  ExercisePrRow? best;
  for (final r in exercisePrRowsOf(rows)) {
    final day = r.day;
    if (day == null || day.compareTo(from) < 0 || day.compareTo(to) > 0) {
      continue;
    }
    if (r.value.unit != 'kg' && r.value.unit != 'reps') continue;
    if (best == null ||
        (r.value.unit == 'kg' && best.value.unit != 'kg') ||
        (r.value.unit == best.value.unit && r.value.value > best.value.value)) {
      best = r;
    }
  }
  if (best == null) return null;
  final isLift = best.value.unit == 'kg';
  final name = (best.log['exercise_name'] as String).trim();
  final reps = isLift ? _repsAt(best.log, best.value.value) : 0;
  return (
    label: isLift ? WeekRecapCopy.bestLift : WeekRecapCopy.bestSet,
    value: ExercisePR(
      exerciseName: name,
      loggingType: best.value.loggingType,
      bestValue: best.value.value,
      date: DateTime(2000),
      unit: best.value.unit,
    ).formattedValue,
    note: reps > 0 ? '$name, ${countLabel(reps, 'rep')}' : name,
  );
}

int _repsAt(Map<String, dynamic> log, double kg) {
  var reps = 0;
  for (final s in WorkoutReadService.perSetList(log)) {
    final r = s['reps'];
    if ((s['weight_kg'] as num?)?.toDouble() == kg && r is num && r > reps) {
      reps = r.toInt();
    }
  }
  return reps;
}

// ── The aim ──────────────────────────────────────────────────────

typedef AimResult = ({WeeklyAim aim, int have, bool met});

/// How the [aim] of the week [week] stands.
AimResult aimResultOf(WeeklyAim aim, WeekFacts week) {
  final have = switch (aim.kind) {
    AimKind.protein => week.protein ?? 0,
    AimKind.restart => week.done,
    // The workout that was meant, also when it was done on another day.
    AimKind.workout => week.doneNames.entries
            .any((d) => d.key == aim.day ||
                WeeklyAimStore.shortName(d.value) == aim.workout)
        ? 1
        : 0,
  };
  return (aim: aim, have: have, met: have >= aim.goal);
}

/// The one thing for the coming week, null when there is nothing to ask. [next]
/// is its first workout. After a miss the protein aim gets smaller.
WeeklyAim? aimToOffer(WeekFacts week, {AimResult? last, RecapWorkout? next}) {
  WeeklyAim workout(AimKind kind) =>
      WeeklyAim(kind: kind, goal: 1, day: next!.day, workout: next.name);
  if (week.done == 0 && next != null) return workout(AimKind.restart);
  final protein = week.protein;
  if (protein != null && protein < kProteinAimDays) {
    final missed =
        last != null && !last.met && last.aim.kind == AimKind.protein;
    return WeeklyAim(
        kind: AimKind.protein,
        goal: missed
            ? max(1, min(last.aim.goal - 1, protein + 1))
            : kProteinAimDays);
  }
  return next == null ? null : workout(AimKind.workout);
}

/// `Protein on 4 days`, `Monday's Push`, `One workout`.
String aimTitle(WeeklyAim aim) => switch (aim.kind) {
      AimKind.protein => WeekRecapCopy.proteinAim(aim.goal),
      AimKind.restart => WeekRecapCopy.restartShort,
      AimKind.workout => aim.day == null || aim.workout == null
          ? aim.workout ?? WeekRecapCopy.restartShort
          : WeekRecapCopy.workoutAim(weekdayOf(aim.day!), aim.workout!),
    };

/// The line under the aim on Home. [today]: today's food with its target.
/// [next]: the next workout of this week and when it is, null for today.
String? homeAimLine(
  AimResult r, {
  JudgedDay? today,
  ({String name, String? when})? next,
}) {
  if (r.met) return WeekRecapCopy.homeMet;
  if (r.aim.kind == AimKind.protein) {
    final target = today?.target?.protein ?? 0;
    if (target <= 0) return null;
    final more = (target * kOnTargetProteinShare - today!.day.protein).ceil();
    return more <= 0
        ? WeekRecapCopy.todayThere
        : WeekRecapCopy.gramsMore(more, r.have + 1);
  }
  if (next == null) return WeekRecapCopy.nonePlanned;
  final when = next.when;
  return when == null
      ? WeekRecapCopy.isToday(next.name)
      : WeekRecapCopy.isWhen(next.name, when);
}
