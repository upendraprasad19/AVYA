// AS4a-1 (plan docs/plans/athlete-state-as4a1-daily-burn.md, D3): who the app
// shows calories worked out from their own logs. Pure and total: a value of a
// wrong type is a missing one.

import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/utils/age_years.dart';

import 'goal_change_stamp.dart' show storedGoalOf;

/// A body mass index under this is underweight.
const double kUnderweightBmi = 18.5;

const int _adultYears = 18;

/// Whether [profile] may see what the user burns, on the day of [now]: an adult
/// with a readable date of birth, a height and a weight, not underweight unless
/// the goal is to gain.
bool mayShowBurn(Map<dynamic, dynamic> profile, DateTime now) {
  final age = ageYearsOn(profile['date_of_birth'], now);
  if (age == null || age < _adultYears) return false;
  final kg = _positive(profile['current_weight_kg']);
  final cm = _positive(profile['height_cm']);
  if (kg == null || cm == null) return false;
  if (kg / (cm / 100 * (cm / 100)) >= kUnderweightBmi) return true;
  final goal = storedGoalOf(profile);
  return goal != null && FitnessGoals.of(goal).deltaMult > 0;
}

double? _positive(Object? v) =>
    v is num && v.isFinite && v > 0 ? v.toDouble() : null;
