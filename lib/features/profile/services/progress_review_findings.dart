// AS6e-1a (plan docs/plans/athlete-state-as6e1a-review-findings.md): what the
// Captain's Log knows, as the findings a Progress Review is written from. Pure:
// it reads facts that have their one function and works out none of its own.
//
// The contract (codes, values, sentences) is the server's:
// supabase/functions/progress-review/contract.ts. Both sides are held to one
// file: supabase/functions/_shared/testdata/progress_review_requests.json.

import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:icanbefitter/core/utils/e1rm.dart' show BestSet;
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart'
    show
        WeightMovement,
        kWeightTrendWindowDays,
        medianOf,
        weightMovementOf;
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart'
    show ProteinShortFact, recentDays;
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

import 'captains_log.dart';
import 'goal_change_stamp.dart' show goalChangeDayKey;
import 'goal_forecast_view.dart' show ForecastKind, GoalForecastView;
import 'maintain_as_of.dart' show kMaintainStaleAfterDays;
import 'review_safety.dart';

/// One fact for the server: a code of its catalogue and that code's values.
typedef ReviewFinding = ({String code, Map<String, Object> values});

/// What a review can say something good or something to watch about.
enum ReviewPart { goal, lifts, trainingDays, foodLog, protein }

/// [parts] are the ones [findings] has a win or a watch-out of, and food only
/// from one week of real logging on. [strong]: one of them rests on a strong
/// reading of the user's own data.
typedef ReviewMaterial = ({
  List<ReviewFinding> findings,
  Set<ReviewPart> parts,
  bool strong,
});

/// The parts that open a review, whatever they rest on.
const int kReviewPartsNeeded = 3;

/// What is left of a review that is reduced for safety (the server's
/// `NOT_WHEN_REDUCED`, supabase/functions/progress-review/compose.ts).
const Set<ReviewPart> kReducedReviewParts = {
  ReviewPart.lifts,
  ReviewPart.trainingDays,
};

/// Whether a review can be asked for: three parts, or two with a strong reading
/// among them. A free user has one review for life; without a bar the first full
/// days would spend it, and one part alone is a review of one line. A [reduced]
/// one is not kept and uses nothing up: one of its two parts is enough.
bool reviewReady(ReviewMaterial m, {required bool reduced}) => reduced
    ? m.parts.any(kReducedReviewParts.contains)
    : m.parts.length >= kReviewPartsNeeded || m.parts.length == 2 && m.strong;

const int _weighInsNeeded = 2;

ReviewMaterial reviewMaterial({
  required CaptainsLog log,
  required GoalForecastView goal,
  required List<(String, double)> ins,
  required LoggingConsistency logging,
  required ProteinShortFact protein,
  required String todayKey,
}) {
  final findings = <ReviewFinding>[];
  final parts = <ReviewPart>{};
  var strong = false;
  void add(String code, [Map<String, Object> values = const {}]) =>
      findings.add((code: code, values: values));
  void part(ReviewPart p, FactConfidence confidence) {
    parts.add(p);
    // How sure the food log is follows the days that went by, not the days
    // that hold food: it opens no review by itself.
    if (p != ReviewPart.foodLog && confidence == FactConfidence.high) {
      strong = true;
    }
  }

  final atGoal = _goalFinding(goal, ins, todayKey);
  if (atGoal != null) {
    findings.add(atGoal);
    part(ReviewPart.goal, goal.trend.confidence);
  }

  for (final entry in log.entries) {
    if (entry.state != CaptainsLogState.known) continue;
    switch (entry.reading) {
      case LiftProgressReading(:final lifts):
        final moved = _liftFindings(lifts);
        findings.addAll(moved);
        if (moved.any((f) => f.code != 'lift_steady')) {
          part(ReviewPart.lifts, entry.confidence);
        }
      case TrainingDaysReading(:final weekdays):
        add('training_days', {'days': weekdays});
        part(ReviewPart.trainingDays, entry.confidence);
      case UsualSleepReading(:final minutes, :final nights):
        add('usual_sleep', {'minutes': minutes, 'nights': nights});
      case UsualStepsReading(:final steps, :final days):
        add('usual_steps', {'steps': steps, 'days': days});
      default:
        break; // the food log, protein and weight below; the rest is in no review
    }
  }

  // Food is a part once the app's own ask was met in one week. One day of two
  // meals among days of one would open the review of a lifetime, and call the
  // meal that is never logged the one short of protein.
  final weeks = logging.weeks.where((w) => w.days == 7).toList();
  final met = weeks.where(meetsLoggingAsk).length;
  if (logging.confidence.usable && logging.goodDays > 0) {
    add(met * 2 > weeks.length ? 'logging_good' : 'logging_thin', {
      'good_days': logging.goodDays,
      'window_days': logging.windowDays,
    });
    if (met > 0) part(ReviewPart.foodLog, logging.confidence);
  }

  if (protein.confidence.usable && met > 0) {
    final meal = protein.meal;
    if (meal == null) {
      add('protein_even');
    } else {
      add('protein_short', {'slot': meal.slot});
    }
    part(ReviewPart.protein, protein.confidence);
  }

  final rate = goal.trend.kgPerWeek;
  switch (weightMovementOf(goal.trend)) {
    case WeightMovement.steady:
      add('weight_steady');
    case WeightMovement.down:
      add('weight_down', {'per_week': _twoDecimals(rate!.abs())});
    case WeightMovement.up:
      add('weight_up', {'per_week': _twoDecimals(rate!.abs())});
    // The log prints no rate for a weight that moves fast.
    case WeightMovement.fastDown ||
          WeightMovement.fastUp ||
          WeightMovement.unknown:
      break;
  }
  return (findings: findings, parts: parts, strong: strong);
}

/// Only with [_weighInsNeeded] weigh-ins in the days the trend looks at, the
/// last of them at most [kMaintainStaleAfterDays] days old and no more than
/// [kDropShare] away from the one before it. The profile's weight has no day, a
/// weigh-in can be a slip of the finger (up or down), and a review is kept for
/// good.
ReviewFinding? _goalFinding(
    GoalForecastView goal, List<(String, double)> ins, String todayKey) {
  final today = parseDayKey(todayKey);
  if (today == null) return null;
  final recent = [
    for (final (key, kg) in ins)
      if (parseDayKey(key) case final day?) (today.difference(day).inDays, kg),
  ].where((w) => w.$1 >= 0 && w.$1 < kWeightTrendWindowDays).toList();
  if (recent.length < _weighInsNeeded) return null;
  final (ago, last) = recent.last;
  final (_, before) = recent[recent.length - 2];
  if (ago > kMaintainStaleAfterDays) return null;
  if ((last - before).abs() > before * kDropShare) return null;
  final f = goal.forecast;
  final date = {
    if (!f.beyondHorizon && f.dateKey != null) 'date': f.dateKey!,
  };
  return switch (f.kind) {
    ForecastKind.reached => (code: 'goal_reached', values: const {}),
    ForecastKind.maintainOnTarget => (code: 'goal_held', values: const {}),
    ForecastKind.maintainOffTarget => (
        code: 'goal_drifted',
        values: {'gap': f.gapTenths!.abs() / 10}
      ),
    ForecastKind.onTrack => (code: 'goal_on_track', values: date),
    ForecastKind.behind => (code: 'goal_behind', values: date),
    ForecastKind.notMoving => (code: 'goal_not_moving', values: const {}),
    // A date from the chosen pace says nothing about the user.
    ForecastKind.planOnly || ForecastKind.none => null,
  };
}

/// The lifts the log shows, in its order, but only what the server takes: a
/// finding it leaves out keeps the whole review from being stored, every time
/// the user asks.
List<ReviewFinding> _liftFindings(
    List<({String name, LiftProgress progress})> lifts) {
  final names = <String>{};
  final out = <ReviewFinding>[];
  for (final (:name, :progress) in lifts) {
    final early = progress.early, late = progress.late;
    if (early == null || late == null) continue;
    final from = reviewSetOf(early), to = reviewSetOf(late);
    final lift = reviewLiftName(name);
    if (from == null || to == null || lift.isEmpty) continue;
    if (!names.add(lift.toLowerCase())) continue;
    out.add((
      code: switch (progress.movement) {
        LiftMovement.up => 'lift_up',
        // Fewer repetitions with more weight are no step back to a reader.
        LiftMovement.down when late.weight <= early.weight => 'lift_down',
        _ => 'lift_steady',
      },
      values: {'lift': lift, 'from': from, 'to': to},
    ));
  }
  return out;
}

/// Null for a set the server refuses (its `clean`): a weight typed wrong.
Map<String, Object>? reviewSetOf(BestSet s) {
  if (!s.weight.isFinite) return null;
  final kg = _twoDecimals(s.weight);
  if (kg <= 0 || kg > 500 || s.reps < 0 || s.reps > 1000) return null;
  return {'kg': kg, 'reps': s.reps};
}

/// [name] as the server keeps it: without braces, line breaks and characters
/// that are not to be seen, at most 60 long (`sanitizeIdentifier`,
/// supabase/functions/_shared/sanitize_for_prompt.ts).
String reviewLiftName(String name) {
  final seen = name
      .replaceAll('\u0000', '') // the last expression misses it beside 'र'
      .replaceAll(RegExp(r'[{}\r\n\u0085\u2028\u2029]'), ' ')
      .replaceAll(
          RegExp(r'[^\p{L}\p{M}\p{N}\p{Zs}\p{P}\p{S}\t]', unicode: true), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (seen.length <= 60) return seen;
  // Not through the middle of a character that takes two units.
  final cut = seen.codeUnitAt(59) & 0xFC00 == 0xD800 ? 59 : 60;
  return seen.substring(0, cut).trim();
}

double _twoDecimals(double x) => (x * 100).round() / 100;

/// Fewer days than this say nothing about how somebody eats.
const int kLowIntakeMinDays = 3;

/// The share of the least the app ever plans: 800 and 1,000 kcal. A diet that
/// low belongs under a doctor's care.
const double kLowIntakeShareOfFloor = 2 / 3;

/// Whether the food logged on the user's good logging days (food at two meals or
/// more) is, in the middle, under [kLowIntakeShareOfFloor] of
/// [BmrCalculator.calorieFloorOf]. [days] is the output of `recentDays`; today
/// is still being eaten.
///
/// NOT the app's full days: a day under a quarter of the target is none of
/// those, and that is the day this is about. Somebody who logs only two of
/// their meals can be meant wrongly; the review then leaves out goal, weight and
/// food, and says why.
bool veryLowIntake(List<JudgedDay> days, {required String? gender}) {
  final kcal = [
    for (final j in days)
      if (j.status != DayStatus.inProgress && isGoodLoggingDay(j.day))
        j.day.calories,
  ];
  return kcal.length >= kLowIntakeMinDays &&
      medianOf(kcal) <
          BmrCalculator.calorieFloorOf(gender) * kLowIntakeShareOfFloor;
}

/// Every safety flag the phone can say. With one of them a review leaves out
/// goal, weight and food, and nothing of it is kept.
List<String> reviewFlags({
  required Map<dynamic, dynamic> profile,
  required List<(String, double)> ins,
  required List<JudgedDay> days,
  required String todayKey,
}) {
  final gender = profile['gender'];
  return [
    ...reviewSafetyFlags(profile, ins,
        todayKey: todayKey, sinceKey: goalChangeDayKey(profile)),
    if (veryLowIntake(recentDays(days, todayKey),
        gender: gender is String ? gender : null))
      'very_low_intake',
  ];
}

/// What the app asks the server for: where the user stands, a review, a review
/// with the user's yes to spending the one a free user has, or the stored ones.
enum ReviewAsk {
  status('status'),
  review('review'),
  freeReview('free_review'),
  list('list');

  const ReviewAsk(this.wire);
  final String wire;

  /// It can leave a review behind; the others only look.
  bool get writes => this == review || this == freeReview;
}

/// The findings a review that is reduced for safety is written from.
List<ReviewFinding> findingsWhenReduced(ReviewMaterial m) => [
      for (final f in m.findings)
        if (f.code == 'training_days' ||
            f.code.startsWith('lift_') ||
            f.code.startsWith('usual_'))
          f,
    ];

/// The body of the request. [owner]: the account the facts are from; the server
/// refuses it with another account's token.
/// [sections]: the lines of the six sections (OI-793), only beside a request that
/// can write a review; null = none are sent.
Map<String, Object> reviewRequest(
        ReviewAsk ask, String owner, List<ReviewFinding> findings,
        List<String> flags, {List<ReviewFinding>? sections}) =>
    {
      'contract_version': 1,
      'ask': ask.wire,
      'for_user': owner,
      'findings': [
        for (final f in findings) {'code': f.code, 'values': f.values},
      ],
      'safety_flags': flags,
      if (ask.writes && sections != null)
        'sections': [
          for (final l in sections) {'code': l.code, 'values': l.values},
        ],
    };
