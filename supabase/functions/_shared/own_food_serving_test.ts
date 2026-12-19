// OI-623 (docs/plans/coach-suggest-own-foods.md): the values of one serving of a saved food are the
// APP's rule (customFoodStdFields). ONE fixture, two readers: this test and
// test/contracts/own_food_serving_parity_test.dart.
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/own_food_serving_test.ts

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { candidateFromRow, ownFoodServingValues } from "./saved_foods.ts";

const here = new URL(".", import.meta.url).pathname;
const fixture = JSON.parse(await Deno.readTextFile(`${here}testdata/own_food_serving_fixture.json`));

// deno-lint-ignore no-explicit-any
function candidateOf(f: any) {
  const c = candidateFromRow({
    id: "11111111-1111-4111-8111-111111111111",
    user_id: "u",
    name: "Fixture food",
    calories_per_100g: f.per100.calories,
    protein_per_100g: f.per100.protein,
    carbs_per_100g: f.per100.carbs,
    fat_per_100g: f.per100.fat,
    standard_serving_g: f.serving_g,
    weight_unit: f.unit,
  });
  assert(c !== null, f.name);
  return c!;
}

Deno.test("own food serving values: every fixture row equals its stated server answer", () => {
  assert(fixture.rows.length >= 10);
  for (const f of fixture.rows) {
    assertEquals(ownFoodServingValues(candidateOf(f)), f.divergence ? f.expect_server : f.expect, f.name);
  }
});

Deno.test("own food serving values: a divergence row says why the app answers differently (the app answer is not the server's)", () => {
  const div = fixture.rows.filter((f: { divergence?: boolean }) => f.divergence);
  assert(div.length >= 4);
  for (const f of div) {
    assert(JSON.stringify(f.expect_app) !== JSON.stringify(f.expect_server), f.name);
  }
});

Deno.test("own food serving values: the unit does not change the numbers, an unknown macro stays null", () => {
  const ml = ownFoodServingValues(candidateOf({ per100: { calories: 45, protein: 1.2, carbs: 10, fat: 0 }, serving_g: 250, unit: "ml" }));
  const g = ownFoodServingValues(candidateOf({ per100: { calories: 45, protein: 1.2, carbs: 10, fat: 0 }, serving_g: 250, unit: "g" }));
  assertEquals(ml, g);
  const unknown = ownFoodServingValues(candidateOf({ per100: { calories: 400, protein: null, carbs: 50, fat: null }, serving_g: 40, unit: "g" }));
  assertEquals([unknown.protein, unknown.fat], [null, null]);
});
