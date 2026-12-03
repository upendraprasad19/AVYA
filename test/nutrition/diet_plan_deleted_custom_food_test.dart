// test/nutrition/diet_plan_deleted_custom_food_test.dart
//
// Programme step 4b (OI-577, docs/plans/custom-food-delete.md section 2.10 / 4.4):
// what a deleted custom food does to a SAVED diet plan that holds it.
//
//   - A plan stamped with `food_type` (every plan `_savePlan` writes since Unit
//     2a) loads whatever the food box holds: `savedPlanMatchesFoodType` never
//     consults a food row for it, so a deleted own food cannot hide the plan.
//   - The item keeps its stored name, macros and role; the swap resolves its
//     role from the item itself and never reads the missing food row.
//   - An UNSTAMPED plan (saved before Unit 2a) for a non-Non-veg user is judged
//     by its foods and a missing row hides it: pinned, not changed (an
//     unstamped plan cannot hold a custom food: custom foods enter plans
//     through "Search any food", which came after the stamp).
//
// Pure functions, no Hive: the row lookup is the matcher's own test seam.
//
// Mutants (each reddens a test below): the matcher consulting the food rows for
// a stamped plan; the swap role ignoring the item's own role.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/features/nutrition/providers/diet_plan_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_catalog.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_swap.dart';

const _deletedCustomId = 'aaaaaaaa-1111-2222-3333-444444444444';

Map<String, dynamic> _plan({String? foodType}) => {
      if (foodType != null) 'food_type': foodType,
      'meals': [
        {
          'slot': 'lunch',
          'items': [
            {
              'food_id': _deletedCustomId,
              'name': 'My Home Dal',
              'calories': 210,
              'role': 'mainProtein',
              'serving_desc': '1 bowl',
              'serving_g': 200,
            },
          ],
        },
      ],
    };

void main() {
  test('a STAMPED plan loads for every food type though its custom food is '
      'gone from the box (M: the matcher consults rows for a stamped plan)', () {
    for (final t in FoodType.values) {
      final plan = _plan(foodType: t.storageKey);
      var looked = 0;
      final shown = savedPlanMatchesFoodType(plan, t, rowOf: (_) {
        looked++;
        return null; // the deleted food has no row
      });
      expect(shown, isTrue, reason: '${t.storageKey}: the stamp decides');
      expect(looked, 0, reason: 'a stamped plan never reads a food row');
    }
  });

  test('the item keeps its stored role: the swap resolves it without the '
      'food row (M: the item role ignored)', () {
    final role = resolveSwapRole(
      foodId: _deletedCustomId,
      category: 'custom',
      role: 'mainProtein',
      slotKey: 'lunch',
    );
    expect(role, DietRole.mainProtein);
  });

  test('an UNSTAMPED plan for a Veg user is hidden when a row is missing, and '
      'always shown for Non-veg (pinned, unchanged)', () {
    final plan = _plan();
    expect(savedPlanMatchesFoodType(plan, FoodType.veg, rowOf: (_) => null),
        isFalse);
    expect(savedPlanMatchesFoodType(plan, FoodType.nonVeg, rowOf: (_) => null),
        isTrue);
  });
}
