// AS6d-1 (plan docs/plans/athlete-state-as6d-review-safety.md, D1): whether
// goal, weight and food talk is safe for this user in a Progress Review. Pure
// and total: a value of a wrong type is a missing one. The server has a port of
// it (supabase/functions/_shared/review_safety.ts), held to the same answers by
// supabase/functions/_shared/testdata/review_safety_fixture.json.

import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/utils/age_years.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/weight_trend.dart';

import 'calorie_safety.dart' show heightCmOf, kAdultYears, thinUnderKgAt;
import 'goal_change_stamp.dart' show storedGoalOf;
import 'goal_forecast.dart' show forecastWeightKg;

/// The second half of `rapid_loss`: the newest weigh-in, at most
/// [_dropMaxAgeDays] old, is more than [_dropShare] under the median of the ones
/// [_dropMinDays] to [_dropMaxDays] days before it. For people who weigh
/// themselves too seldom for a trend. The median, not the heaviest: one heavy or
/// mistyped day would flag somebody who holds their weight.
const double _dropShare = 0.03;
const int _dropMinDays = 5;
const int _dropMaxDays = 14;
const int _dropMaxAgeDays = 7;

/// The safety flags of the review's contract that the profile and the weigh-ins
/// show; none = nothing speaks against goal and weight talk.
///
/// [ins] is the output of `weighIns` / `deviceWeighIns`, [todayKey] an IST day
/// key, [sinceKey] the day the goal last changed (null = not known; one after
/// today is a wrong clock's and counts as none, or it would switch the trend
/// off). Not here: `very_low_intake`, which needs complete food days.
List<String> reviewSafetyFlags(
  Map<dynamic, dynamic> profile,
  List<(String, double)> ins, {
  required String todayKey,
  String? sinceKey,
}) {
  final today = parseDayKey(todayKey);
  if (today == null) return const ['age_unknown', 'safety_unknown'];
  int age(String key) => today.difference(parseDayKey(key)!).inDays;
  final inWindow = [
    for (final w in ins)
      if (parseDayKey(w.$1) != null &&
          age(w.$1) >= 0 &&
          age(w.$1) < kWeightTrendWindowDays)
        w,
  ];

  final years = ageYearsOn(profile['date_of_birth'], today);
  final stored = profile['current_weight_kg'];
  final kg = forecastWeightKg(inWindow,
          profileKg: stored is num ? stored.toDouble() : null,
          todayKey: todayKey)
      ?.kg;
  final cm = heightCmOf(profile);
  final thin = cm == null ? null : thinUnderKgAt(cm);
  final target = profile['target_weight_kg'];
  final goal = storedGoalOf(profile);
  final gains = goal != null && FitnessGoals.of(goal).deltaMult > 0;
  final since =
      sinceKey != null && sinceKey.compareTo(todayKey) > 0 ? null : sinceKey;
  final movement = weightMovementOf(
      weightTrend(inWindow, todayKey: todayKey, sinceKey: since));
  return [
    if (years == null) 'age_unknown',
    if (years != null && years < kAdultYears) 'minor',
    if (thin == null || kg == null) 'safety_unknown',
    if (thin != null && kg != null && kg < thin) 'underweight_now',
    if (thin != null &&
        target is num &&
        target > 0 &&
        target < thin &&
        !gains)
      'underweight_target',
    if (movement == WeightMovement.fastDown || _dropped(inWindow, age))
      'rapid_loss',
  ];
}

bool _dropped(List<(String, double)> ins, int Function(String key) age) {
  if (ins.isEmpty || age(ins.last.$1) > _dropMaxAgeDays) return false;
  final last = ins.last;
  final before = [
    for (final (key, kg) in ins)
      if (age(key) - age(last.$1) case final days
          when days >= _dropMinDays && days <= _dropMaxDays)
        kg,
  ];
  if (before.isEmpty) return false;
  final was = medianOf(before);
  return was - last.$2 > was * _dropShare;
}
