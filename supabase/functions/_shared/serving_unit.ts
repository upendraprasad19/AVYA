// The ONE server rule for the unit a food row is measured in (programme step 6e part 2b,
// OI-590, docs/plans/food-database-weight-unit.md section 6.1).
//
// `weight_unit` is `"ml"` on a drink and absent / NULL / anything else on a food measured in
// grams: the library column `food_database.weight_unit` (migration 202), the custom-food column
// `user_custom_foods.weight_unit` (migration 200) and the bundled asset's `weight_unit` all say it
// the same way. This is the port of the app's `customFoodServingUnit`
// (`lib/core/services/custom_food_rules.dart`); `_shared/testdata/serving_unit_fixture.json` is read
// by the Deno test of this file AND by the Dart test of the app's own code (rule 25).
// Every server place that needs a food's unit imports this function: a second inline copy is a
// defect (a source pin in `serving_unit_test.ts`).
export type ServingUnit = "g" | "ml";

export function servingUnitOf(row: { weight_unit?: unknown } | null | undefined): ServingUnit {
  return row?.weight_unit === "ml" ? "ml" : "g";
}
