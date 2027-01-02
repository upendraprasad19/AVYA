// AS4b-3 (plan docs/plans/athlete-state-as4b3-protein-meal.md, D1): whether the
// user's lowest-protein meal is one a diet plan can help with. PURE: no Hive,
// no clock.

import 'curated_diet_plan_generator.dart';
import 'nutrition_history.dart';
import 'nutrition_history_views.dart';

/// The full days that must stand behind the card.
const int kProteinMealMinDays = 7;

/// The meal is short enough under this part of its share: a new plan then holds
/// more there in all but a few cases (measured, the plan's "Measured").
const double kProteinMealShortShare = 0.6;

/// The meals a plan can be asked to fix.
const Set<String> kProteinMeals = {'breakfast', 'lunch', 'dinner'};

/// The grams of protein a diet plan aims for at [slot] on a day of
/// [proteinTarget], or 0 for a slot it does not have.
double proteinShareOf(String slot, int proteinTarget) =>
    (curatedTemplateForSlot(slot)?.share ?? 0) * proteinTarget;

/// The meal of [days] (`recentDays`) that new diet plans should put more
/// protein in, with what the user has there on the days they eat it; null when
/// there is none. [savedProtein]: the protein of each meal of the saved plan
/// that the app shows, by slot.
({String slot, double averageG})? shortMealToPlan(
  List<JudgedDay> days, {
  required int proteinTarget,
  required Map<String, double> savedProtein,
}) {
  final full = [
    for (final j in days)
      if (j.isComplete) j.day,
  ];
  if (full.length < kProteinMealMinDays) return null;
  final slot = proteinShortFact(days).meal?.slot;
  if (slot == null) return null;
  // Nobody is asked to start a meal, and a good dinner on some evenings is not
  // a short one: the average is over the days it was eaten.
  final eaten = [
    for (final d in full)
      if (d.mealSlots.contains(slot)) d.proteinBySlot[slot] ?? 0,
  ];
  if (eaten.length * 2 < full.length) return null;
  final averageG = eaten.reduce((a, b) => a + b) / eaten.length;
  final shareG = proteinShareOf(slot, proteinTarget);
  if (averageG > kProteinMealShortShare * shareG) return null;
  // A saved plan with enough there is the answer already.
  if ((savedProtein[slot] ?? 0) >= kOnTargetProteinShare * shareG) return null;
  return (slot: slot, averageG: averageG);
}
