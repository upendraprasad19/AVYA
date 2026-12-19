// OI-599 (CLAUDE.md rule 25): the server ports of the app's food-type rule and carbs-cap table,
// against the ONE fixture the Dart test writes from the app's own code
// (test/contracts/server_diet_filter_parity_test.dart).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  EXACT_DAIRY_OR_EGG_NAMES,
  EXACT_NON_VEG_NAMES,
  itemCarbCapFor,
  KETO_ITEM_CARB_CAP,
  passesFoodType,
  SEARCH_EGG_PATTERN,
  SEARCH_FISH_PATTERN,
  SEARCH_MEAT_PATTERN,
  SEARCH_NAME_REWRITES,
  searchFamilyOf,
} from "./diet_filter.ts";
import { FOOD_TYPE_KEYS, type FoodTypeKey } from "./food_types.ts";
import type { DietStrategyKey } from "./diet_strategies.ts";

type Row = { id: string; name: string; is_veg: boolean | null; is_vegan: boolean | null; asset: boolean; pass: string };
type Fixture = {
  keto_item_carb_cap: number;
  pass_order: FoodTypeKey[];
  caps: Array<{ strategy: DietStrategyKey; food_type: FoodTypeKey; cap: number | null }>;
  patterns: { egg: string; fish: string; meat: string };
  rewrites: Array<{ pattern: string; replacement: string }>;
  exact_names: { non_veg: string[]; dairy_or_egg: string[] };
  rows: Row[];
};

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/diet_filter_fixture.json", import.meta.url)),
) as Fixture;

const passOf = (r: Row): string => fixture.pass_order.map((t) => (passesFoodType(r, t) ? "y" : "n")).join("");

Deno.test("fixture is non-trivial: every library row, hand rows, both outcomes per food type", () => {
  assertEquals(fixture.pass_order, ["vegan", "veg", "eggetarian", "pescatarian"]);
  assert(fixture.rows.filter((r) => r.asset).length >= 1444);
  assert(fixture.rows.filter((r) => !r.asset).length >= 100);
  for (let i = 0; i < 4; i++) {
    assert(fixture.rows.some((r) => r.pass[i] === "y"));
    assert(fixture.rows.some((r) => r.pass[i] === "n"));
  }
  assert(fixture.rows.some((r) => r.is_veg === null));
  assert(fixture.rows.some((r) => r.is_vegan === null));
});

Deno.test("passesFoodType: every fixture row has the app's verdict for every food type", () => {
  const wrong: string[] = [];
  for (const r of fixture.rows) {
    const got = passOf(r);
    if (got !== r.pass) wrong.push(`${r.id} ${r.name}: port ${got}, app ${r.pass}`);
  }
  assertEquals(wrong, []);
});

Deno.test("passesFoodType: a non-vegetarian passes every row, tagged or not", () => {
  for (const r of fixture.rows) assert(passesFoodType(r, "non_veg"), r.name);
});

Deno.test("passesFoodType: a key that is absent reads as a missing tag", () => {
  assertEquals(passesFoodType({ name: "Plain Rice" }, "veg"), false);
  assertEquals(passesFoodType({ name: "Plain Rice", is_veg: true }, "vegan"), false);
  assertEquals(passesFoodType({ name: "Plain Rice", is_veg: true }, "veg"), true);
  assertEquals(passesFoodType({ is_veg: true, is_vegan: true }, "vegan"), true);
});

Deno.test("the port's patterns, rewrites and exact-name lists are the fixture's (the app's)", () => {
  assertEquals(SEARCH_EGG_PATTERN, fixture.patterns.egg);
  assertEquals(SEARCH_FISH_PATTERN, fixture.patterns.fish);
  assertEquals(SEARCH_MEAT_PATTERN, fixture.patterns.meat);
  assertEquals(SEARCH_NAME_REWRITES.map((r) => ({ ...r })), fixture.rewrites);
  assertEquals([...EXACT_NON_VEG_NAMES], fixture.exact_names.non_veg);
  assertEquals([...EXACT_DAIRY_OR_EGG_NAMES], fixture.exact_names.dairy_or_egg);
});

Deno.test("itemCarbCapFor: every cell of the app's strategy x food type table, and the number", () => {
  assertEquals(KETO_ITEM_CARB_CAP, fixture.keto_item_carb_cap);
  assertEquals(fixture.caps.length, 3 * FOOD_TYPE_KEYS.length);
  for (const c of fixture.caps) {
    assertEquals(itemCarbCapFor(c.strategy, c.food_type), c.cap, `${c.strategy} ${c.food_type}`);
  }
  // Literal: only a non-vegan Keto caller has a cap.
  assertEquals(itemCarbCapFor("keto", "non_veg"), 6);
  assertEquals(itemCarbCapFor("keto", "vegan"), null);
  assertEquals(itemCarbCapFor("low_carb", "non_veg"), null);
  assertEquals(itemCarbCapFor("balanced", "veg"), null);
});

Deno.test("searchFamilyOf: rewrites are global and run before all three tests; repeat calls agree", () => {
  assertEquals(searchFamilyOf("Bombay Duck Fry"), "fish");
  assertEquals(searchFamilyOf("Bombay Duck Egg Curry"), "fish");
  assertEquals(searchFamilyOf("Duck Egg and Quail Egg Salad"), "egg");
  assertEquals(searchFamilyOf("Lobster Meat Roll"), "fish");
  assertEquals(searchFamilyOf("Egg and Meat Pie"), null);
  assertEquals(searchFamilyOf("TUNA EGG SALAD"), "fish");
  assertEquals(searchFamilyOf("Basanti Pulao"), null);
  // A regex that kept state between calls would flip one of these.
  for (let i = 0; i < 3; i++) {
    assertEquals(searchFamilyOf("Egg Curry"), "egg");
    assertEquals(searchFamilyOf("Fish Curry"), "fish");
    assertEquals(searchFamilyOf("Chicken Curry"), null);
  }
});

Deno.test("each library row of the fixture is the bundled asset's row (id, name, tags)", async () => {
  const asset = JSON.parse(
    await Deno.readTextFile(new URL("../../../assets/data/food_database.json", import.meta.url)),
  ) as Array<{ id: string; name: string; is_veg?: boolean; is_vegan?: boolean }>;
  const rows = fixture.rows.filter((r) => r.asset);
  assertEquals(rows.length, asset.length);
  const wrong: string[] = [];
  asset.forEach((a, i) => {
    const r = rows[i];
    if (r.id !== a.id || r.name !== a.name || r.is_veg !== (a.is_veg ?? null) || r.is_vegan !== (a.is_vegan ?? null)) {
      wrong.push(a.id);
    }
  });
  assertEquals(wrong, []);
});
