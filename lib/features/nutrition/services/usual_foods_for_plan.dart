// AS4b-2 (plan docs/plans/athlete-state-as4b2-usual-foods.md, D1, D3): the
// user's usual foods as catalog foods, and whether the diet plans use them.
// AS4b-3 (athlete-state-as4b3-protein-meal.md, D1): the meal they put more
// protein in. The memory of an accept is the decision log.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/nutrition/repositories/nutrition_repository.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/shared/repositories/food_repository.dart';

import 'curated_diet_plan_generator.dart';
import 'diet_plan_catalog.dart';
import 'diet_plan_strategy_state.dart';
import 'diet_plan_flags.dart';
import 'diet_plan_shake.dart';
import 'nutrition_history.dart';
import 'protein_meal.dart';
import 'usual_foods.dart';

/// The key of the N4 card and of every answer to it.
const String kUsualFoodsKey = 'n4';

/// The key of the N3 card for one meal, and of every answer to it.
String proteinMealKey(String slot) => 'n3:$slot';

/// The meal of such a key, or null.
String? proteinMealOfKey(String? key) {
  for (final slot in kProteinMeals) {
    if (key == proteinMealKey(slot)) return slot;
  }
  return null;
}

/// The most food names that are looked up.
const int _maxNames = 20;

/// [names]: the usual foods a plan of this kind can hold, the most frequent
/// first. [ids]: the catalog foods they stand for, those of the plan's pool.
/// [enough]: whether enough days with foods stand behind them. [shake]: whether
/// the protein shake is one of them; it is no food of the pool.
typedef UsualFoods = ({
  List<String> names,
  Set<String> ids,
  bool enough,
  bool shake,
});

/// Whether the latest answer to the card is an accept.
bool usualFoodsOn(List<ProposalDecision> decisions) =>
    lastAnswerTo(ProposalCode.n4, decisions)?.kind ==
    ProposalDecisionKind.accepted;

/// The user's usual foods for a plan of [foodType] and [request]: the
/// favourites of the Captain's Log's days (the 28 before today), all meals.
UsualFoods usualFoodsFor(FoodType foodType, DietPlanRequest request) {
  final today = parseDayKey(istTodayStr());
  if (today == null) {
    return (names: const [], ids: const {}, enough: false, shake: false);
  }
  final foods = topFoods(
    NutritionRepository.instance.loadHistoryInputs().rows,
    fromDay:
        dayKeyOf(today.subtract(const Duration(days: kLoggingWindowDays))),
    toDay: dayKeyOf(today.subtract(const Duration(days: 1))),
    limit: _maxNames,
  );
  final pool = CuratedDietPlanGenerator.instance.foodIdsFor(
      foodType: foodType,
      strategy: request.strategy,
      carbTarget: request.carbTarget);
  final catalog = {
    for (final e in kDietPlanCatalog)
      if (FoodRepository.instance.getById(e.foodId)?['name']
          case final String name)
        e.foodId: name,
  };
  final shakeId = shakeFoodIdFor(foodType);
  final shakeRow = {
    if (FoodRepository.instance.getById(shakeId)?['name']
        case final String name)
      shakeId: name,
  };
  final names = <String>[], ids = <String>{};
  var shake = false;
  for (final f in foods.favourites) {
    if (usualCatalogFoods(f.name, shakeRow).isNotEmpty) shake = true;
    final found = usualCatalogFoods(f.name, catalog).intersection(pool);
    if (found.isEmpty) continue;
    names.add(f.name);
    ids.addAll(found);
  }
  return (
    names: names,
    ids: ids,
    enough: favouriteFoodsConfidence(foods).usable,
    shake: shake,
  );
}

/// What a new diet plan is built with: the usual foods while they are on, else
/// none (as with the legacy generator, which knows none). Never throws.
Set<String> usualFoodsForPlan(FoodType foodType, DietPlanRequest request) =>
    _whileOn(foodType, request)?.ids ?? const {};

/// The same with the protein shake, when the user often has one: the foods a
/// plan on the screen marks as the user's own (OI-783). Never throws.
Set<String> usualFoodsInPlan(FoodType foodType, DietPlanRequest request) {
  final usual = _whileOn(foodType, request);
  return {
    ...?usual?.ids,
    if (usual?.shake ?? false) shakeFoodIdFor(foodType),
  };
}

UsualFoods? _whileOn(FoodType foodType, DietPlanRequest request) {
  if (!DietPlanFlags.curatedEnabled) return null;
  try {
    if (!usualFoodsOn(ProposalDecisionStore.ordered())) return null;
    return usualFoodsFor(foodType, request);
  } catch (e, st) {
    debugPrint('[usualFoodsForPlan] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'usual_foods_for_plan'));
    return null;
  }
}

/// The meal the diet plans put more protein in: the one of the latest accept,
/// unless something else was answered under that same key since. An answer about
/// another meal does not touch it. [decisions] are in the order of the log. An
/// accept under a key this build does not know (a newer app's) is still the
/// latest one: then none is on here.
String? proteinMealOn(List<ProposalDecision> decisions) {
  String? on;
  for (final d in decisions) {
    if (d.code != ProposalCode.n3) continue;
    if (d.kind == ProposalDecisionKind.accepted) {
      on = d.key;
    } else if (d.key == on) {
      on = null;
    }
  }
  return proteinMealOfKey(on);
}

/// What a new diet plan is built with. Never throws.
String? proteinMealForPlan() {
  if (!DietPlanFlags.curatedEnabled) return null;
  try {
    return proteinMealOn(ProposalDecisionStore.ordered());
  } catch (e, st) {
    debugPrint('[proteinMealForPlan] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'protein_meal_for_plan'));
    return null;
  }
}
