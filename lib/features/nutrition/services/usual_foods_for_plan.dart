// AS4b-2 (plan docs/plans/athlete-state-as4b2-usual-foods.md, D1, D3): the
// user's usual foods as catalog foods, and whether the diet plans use them. The
// memory of the accept is the decision log.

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
import 'learned_diet_plan_flag.dart';
import 'nutrition_history.dart';
import 'usual_foods.dart';

/// The key of the N4 card and of every answer to it.
const String kUsualFoodsKey = 'n4';

/// The most food names that are looked up.
const int _maxNames = 20;

/// [names]: the usual foods a plan of this kind can hold, the most frequent
/// first. [ids]: the catalog foods they stand for, those of the plan's pool.
/// [enough]: whether enough days with foods stand behind them.
typedef UsualFoods = ({List<String> names, Set<String> ids, bool enough});

/// Whether the latest answer to the card is an accept.
bool usualFoodsOn(List<ProposalDecision> decisions) =>
    lastAnswerTo(ProposalCode.n4, decisions)?.kind ==
    ProposalDecisionKind.accepted;

/// The user's usual foods for a plan of [foodType] and [request]: the
/// favourites of the Captain's Log's days (the 28 before today), all meals.
UsualFoods usualFoodsFor(FoodType foodType, DietPlanRequest request) {
  final today = parseDayKey(istTodayStr());
  if (today == null) return (names: const [], ids: const {}, enough: false);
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
  final names = <String>[], ids = <String>{};
  for (final f in foods.favourites) {
    final found = usualCatalogFoods(f.name, catalog).intersection(pool);
    if (found.isEmpty) continue;
    names.add(f.name);
    ids.addAll(found);
  }
  return (
    names: names,
    ids: ids,
    enough: favouriteFoodsConfidence(foods).usable,
  );
}

/// What a new diet plan is built with: the usual foods while they are on, else
/// none. Never throws.
Set<String> usualFoodsForPlan(FoodType foodType, DietPlanRequest request) {
  if (!LearnedDietPlanFlag.enabled) return const {};
  try {
    if (!usualFoodsOn(ProposalDecisionStore.ordered())) return const {};
    return usualFoodsFor(foodType, request).ids;
  } catch (e, st) {
    debugPrint('[usualFoodsForPlan] $e');
    unawaited(ErrorTelemetry.recordNonFatal(e, st,
        reason: 'usual_foods_for_plan'));
    return const {};
  }
}
