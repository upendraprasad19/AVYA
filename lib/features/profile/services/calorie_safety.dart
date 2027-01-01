// AS4a-1 (plan docs/plans/athlete-state-as4a1-daily-burn.md, D3): who the app
// shows calories worked out from their own logs. Pure and total: a value of a
// wrong type is a missing one.

import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/utils/age_years.dart';

import 'goal_change_stamp.dart' show storedGoalOf;

/// A body mass index under this is underweight.
const double kUnderweightBmi = 18.5;

const int kAdultYears = 18;

/// The heights the profile editor takes, in cm: a height in another unit must
/// not make a thin person look heavy.
const double _minHeightCm = 100;
const double _maxHeightCm = 250;

/// From which body weight on the owner of [profile] may see what they burn, on
/// the day of [now]; null for no weight at all. An adult with a readable date
/// of birth and a height: from a body mass index of [kUnderweightBmi], or with
/// a goal to gain from any weight (0).
///
/// The weight itself is the caller's: the newest one the app knows (the
/// forecast's), which the profile's may lag behind.
double? burnShownFromKg(Map<dynamic, dynamic> profile, DateTime now) {
  final thin = _thinUnderKg(profile, now);
  if (thin == null) return null;
  final goal = storedGoalOf(profile);
  return goal != null && FitnessGoals.of(goal).deltaMult > 0 ? 0 : thin;
}

/// AS4a-4 (plan docs/plans/athlete-state-as4a4-burn-cards.md, D1): from which
/// body weight on a card may ask the owner of [profile] to eat less; null for no
/// weight at all. As [burnShownFromKg], but a goal to gain does not help, and
/// nobody is asked on the way to a target weight that is underweight.
/// The least the app plans and the fastest pace stand in the formula itself.
double? lessCaloriesFromKg(Map<dynamic, dynamic> profile, DateTime now) {
  final thin = _thinUnderKg(profile, now);
  if (thin == null) return null;
  final goal = storedGoalOf(profile);
  final target = profile['target_weight_kg'];
  final toThin = goal != null &&
      FitnessGoals.of(goal).deltaMult < 0 &&
      target is num &&
      target > 0 &&
      target < thin;
  return toThin ? null : thin;
}

/// The weight of a body mass index of [kUnderweightBmi] at this height; null
/// without a readable date of birth, under 18, or without a height.
double? _thinUnderKg(Map<dynamic, dynamic> profile, DateTime now) {
  final age = ageYearsOn(profile['date_of_birth'], now);
  if (age == null || age < kAdultYears) return null;
  final cm = heightCmOf(profile);
  return cm == null ? null : thinUnderKgAt(cm);
}

/// The height the safety rules go by; null when it is none the profile editor
/// takes.
num? heightCmOf(Map<dynamic, dynamic> profile) {
  final cm = profile['height_cm'];
  return cm is num && cm >= _minHeightCm && cm <= _maxHeightCm ? cm : null;
}

/// The weight of a body mass index of [kUnderweightBmi] at [cm].
double thinUnderKgAt(num cm) => kUnderweightBmi * (cm / 100) * (cm / 100);
