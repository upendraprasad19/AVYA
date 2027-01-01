// OI-793 (plan docs/plans/progress-review-six-sections.md): the user's facts as
// the lines of a Progress Review's six sections. Pure: every number is one the
// app shows elsewhere, from its one function.
//
// The lines, their limits and their sentences are the server's
// (supabase/functions/progress-review/sections.ts). Both sides read
// supabase/functions/_shared/testdata/progress_review_sections.json.

import 'package:icanbefitter/core/constants/body_measurement_sites.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/core/utils/tape_body_fat.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart'
    show kTrendMaxSharePerWeek;
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart'
    show DayOfWeekStats, EligibleScheduleDay, ExercisePR;
import 'package:icanbefitter/features/train/services/muscle_week_sets.dart';
import 'package:icanbefitter/core/utils/schedule_day_eligibility.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

import '../providers/photo_timeline_provider.dart' show PhotoTimelineEntry;
import 'captains_log.dart' show kCaptainsLogLifts, usableLifts;
import 'photo_then_vs_now.dart';
import 'progress_review_findings.dart';

/// The sections that hold facts of the phone; the last one, what to do next, is
/// written from them by the server.
enum ReviewSectionId { training, strength, muscles, body, food }

/// What is left of them in a review that is reduced for safety (the server's
/// `SECTIONS_WHEN_REDUCED`).
const Set<ReviewSectionId> kReducedReviewSections = {
  ReviewSectionId.training,
  ReviewSectionId.strength,
  ReviewSectionId.muscles,
};

/// One line, with the section it stands in.
typedef ReviewSectionLine = ({
  ReviewSectionId section,
  String code,
  Map<String, Object> values,
});

/// The lines as they are sent: with a flag of the phone, nothing of the body and
/// of food leaves it.
List<ReviewFinding> sectionsToSend(List<ReviewSectionLine> lines,
        {required bool reduced}) =>
    [
      for (final l in lines)
        if (!reduced || kReducedReviewSections.contains(l.section))
          (code: l.code, values: l.values),
    ];

/// The days before today the training walk goes back.
const int kReviewWalkDays = 56;
const int _reviewLifts = 8;
const int _weightMinSpanDays = 14;
const int _fullDaysNeeded = 7;

ReviewSectionLine _line(
        ReviewSectionId s, String code, Map<String, Object> values) =>
    (section: s, code: code, values: values);

int _ago(String todayKey, String day) =>
    parseDayKey(todayKey)!.difference(parseDayKey(day)!).inDays;

/// [stats] is the walk of `getDayOfWeekCompletionStats(weeks: 8)`; [slipping]
/// the weekday the coach singles out of it.
List<ReviewSectionLine> trainingLines(
    DayOfWeekStats stats, int? slipping, String todayKey) {
  const s = ReviewSectionId.training;
  final days = stats.days;
  if (days.isEmpty) return const [];
  int done(Iterable<EligibleScheduleDay> of) =>
      of.where((d) => d.kind == ScheduleDayKind.completed).length;
  final weeks = <String, List<EligibleScheduleDay>>{};
  for (final d in days) {
    // Whole weeks only: a running one is perfect until something is missed.
    final ago = _ago(todayKey, d.weekMondayIstDate);
    if (ago > kReviewWalkDays || ago < 7) continue;
    (weeks[d.weekMondayIstDate] ??= []).add(d);
  }
  ({String monday, int done, int planned})? best;
  for (final monday in weeks.keys.toList()..sort()) {
    final w = (
      monday: monday,
      done: done(weeks[monday]!),
      planned: weeks[monday]!.length
    );
    // On a tie the higher share, then the later week.
    if (best == null ||
        w.done > best.done ||
        w.done == best.done && w.planned <= best.planned) {
      best = w;
    }
  }
  final slip = slipping == null ? null : stats.byIsoWeekday[slipping];
  return [
    _line(s, 'train_done', {
      'done': done(days),
      'planned': days.length,
      'weeks': ((_ago(todayKey, days.first.istDate) + 6) ~/ 7).clamp(1, 8),
    }),
    if (weeks.length > 1 && best != null && best.done > 0)
      _line(s, 'train_best_week', {
        'monday': best.monday,
        'done': best.done,
        'planned': best.planned,
      }),
    if (slip != null)
      _line(s, 'train_missed_day', {
        'weekday': slipping!,
        'missed': slip.eligible - slip.completed,
        'planned': slip.eligible,
      }),
  ];
}

/// The lifts the Captain's Log names, and the other compound ones, with the two
/// sets the Log compares and the record.
List<ReviewSectionLine> strengthLines(
  Map<String, LiftProgress> lifts,
  List<ExercisePR> records, {
  required bool Function(String name) isCompound,
}) {
  final record = {
    for (final r in records)
      if (r.loggingType == 'weight_reps' ||
          r.loggingType == 'weighted_bodyweight')
        exerciseNameKey(r.exerciseName): r,
  };
  final out = <ReviewSectionLine>[];
  final names = <String>{};
  for (final (i, (:name, :progress)) in usableLifts(lifts).indexed) {
    if (i >= kCaptainsLogLifts && !isCompound(name)) continue;
    final early = progress.early, late = progress.late;
    if (early == null || late == null) continue;
    final from = reviewSetOf(early), to = reviewSetOf(late);
    final lift = reviewLiftName(name);
    if (from == null || to == null || lift.isEmpty) continue;
    if (!names.add(lift.toLowerCase())) continue;
    final best = record[exerciseNameKey(name)];
    out.add(_line(ReviewSectionId.strength, 'strength_lift', {
      'lift': lift,
      'from': from,
      'to': to,
      // 2020: `loadAllExercisePRs` has no day for it.
      if (best != null &&
          best.date.year > 2020 &&
          best.bestValue > 0 &&
          best.bestValue <= 500) ...{
        'record': _round(best.bestValue, 100),
        'record_day': dayKeyOf(best.date),
      },
    }));
    if (out.length == _reviewLifts) break;
  }
  return out;
}

/// [asked]: a suggestion about this muscle is open.
List<ReviewSectionLine> muscleLines(
    MuscleWeekSets? sets, bool Function(String group) asked) {
  const s = ReviewSectionId.muscles;
  if (sets == null || sets.groups.isEmpty) return const [];
  Map<String, Object> of(MuscleWeek g) => {
        'group': g.group,
        'done': g.done.clamp(0, 100),
        'planned': g.planned.clamp(0, 100),
      };
  final behind = muscleFurthestBehind(sets.groups, asked);
  return [
    _line(s, 'muscle_sets', {
      'groups': [for (final g in sets.groups) of(g)],
    }),
    if (behind != null) _line(s, 'muscle_behind', of(behind)),
    if (sets.unknownSets > 0)
      _line(s, 'muscle_unknown', {'sets': sets.unknownSets.clamp(1, 2000)}),
  ];
}

/// [first] and [latest] are the tape's values by site, [photos] oldest first.
List<ReviewSectionLine> bodyLines({
  required List<(String, double)> ins,
  required Map<dynamic, dynamic> profile,
  required Map<String, ({double cm, String date})> first,
  required Map<String, ({double cm, String date})> latest,
  required List<PhotoTimelineEntry> photos,
  required String todayKey,
}) {
  const s = ReviewSectionId.body;
  final from = dayKeyOf(
      parseDayKey(todayKey)!.subtract(const Duration(days: kReviewWalkDays)));
  // Only weigh-ins of these days: an older one would stand here as "before".
  final recent = [
    for (final w in ins)
      if (w.$1.compareTo(from) >= 0 && w.$1.compareTo(todayKey) <= 0) w,
  ];
  final change = weightChangeOver(recent, from, todayKey, keyLength: 10);
  final fat = profile['body_fat_percent'];
  final source = bodyFatSourceOf(profile);
  final pair = thenVsNowPair(photos);
  return [
    if (change != null && _tellsWeight(recent))
      _line(s, 'body_weight', {
        'from_kg': _round(recent.first.$2, 100),
        'from_day': recent.first.$1,
        'to_kg': _round(recent.last.$2, 100),
        'to_day': recent.last.$1,
      }),
    if (fat is num &&
        fat >= 3 &&
        fat <= 60 &&
        source != null &&
        source.date.compareTo(from) >= 0 &&
        source.date.compareTo(todayKey) <= 0)
      _line(s, 'body_fat', {
        'percent': _round(fat.toDouble(), 10),
        'day': source.date,
        'source': source.kind.name,
      }),
    for (final site in kBodyMeasurementSites)
      if ((first[site], latest[site]) case (final a?, final b?)
          when a.date.compareTo(b.date) < 0)
        _line(s, 'body_tape', {
          'site': site,
          'from_cm': a.cm,
          'from_day': a.date,
          'to_cm': b.cm,
          'to_day': b.date,
        }),
    if (pair != null)
      _line(s, 'body_photos', {
        'then_id': pair.then.id,
        'then_day': dayKeyOf(pair.then.day),
        'now_id': pair.now.id,
        'now_day': dayKeyOf(pair.now.day),
      }),
  ];
}

/// Far enough apart, and no loss so fast that the app says no rate for it.
bool _tellsWeight(List<(String, double)> ins) {
  final (firstDay, before) = ins.first;
  final (lastDay, now) = ins.last;
  final days = _ago(lastDay, firstDay);
  return days >= _weightMinSpanDays &&
      (before - now) * 7 / days <= now * kTrendMaxSharePerWeek;
}

/// [recent] is `recentDays`; [logsWell] the summary's own word for the food log.
/// Nothing under the least anybody should eat: no average makes that a result.
List<ReviewSectionLine> foodLines(
  List<JudgedDay> recent, {
  required bool logsWell,
  required String? gender,
  required String todayKey,
}) {
  const s = ReviewSectionId.food;
  final kcal = averageWithTarget(recent, NutritionMetric.calories, todayKey);
  if (!logsWell || kcal.n < _fullDaysNeeded || kcal.avg == null) {
    return const [];
  }
  if (kcal.avg! <
      BmrCalculator.calorieFloorOf(gender) * kLowIntakeShareOfFloor) {
    return const [];
  }
  final protein = averageWithTarget(recent, NutritionMetric.protein, todayKey);
  final week = weekdayWeekend(recent);
  int? whole(double? x) => x == null || x.round() < 1 ? null : x.round();
  return [
    _line(s, 'food_kcal', {
      'kcal': whole(kcal.avg)!,
      'full_days': kcal.n,
      'target_kcal': ?whole(kcal.target),
    }),
    if (whole(protein.avg) case final grams?)
      _line(s, 'food_protein', {
        'grams': grams,
        'target_grams': ?whole(protein.target),
      }),
    if (week.aDays >= kPatternMinDays && week.bDays >= kPatternMinDays)
      _line(s, 'food_weekend', {
        'weekday_kcal': whole(week.a)!,
        'weekend_kcal': whole(week.b)!,
      }),
  ];
}

double _round(double x, int by) => (x * by).round() / by;
