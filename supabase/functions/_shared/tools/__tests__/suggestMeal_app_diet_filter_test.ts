// OI-599 (docs/plans/coach-one-rule-batch5.md PR 3, CLAUDE.md rule 25): suggestMeal judges a library
// row's food type and a food's carbs by the app's rule, through the port `_shared/diet_filter.ts`.
// The port itself is pinned against the app in `_shared/diet_filter_test.ts`; this file pins the
// HANDLER: where the port runs, what stays the coach's own, and the kill switch.
// Own small fixtures, so a change to another file's rows cannot move these expectations.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { fakeSb } from "./fake_sb.ts";
import { passesFoodType } from "../../diet_filter.ts";
import {
  LOW_CARB_PLAN_NOTE,
  LOW_CARB_PREFER_CARBS_G,
  ownCarbsUnknownNote,
  suggestMealAppDietFilterOff,
  suggestMealTool,
  veganRowAllowed,
} from "../nutrition/suggestMeal.ts";

const SWITCH = "DISABLE_SUGGESTMEAL_APP_DIET_FILTER";
const OFF = { [SWITCH]: "true" };

let n = 0;
/** A library row, 300 kcal. `veg` / `vegan` null = the tag is missing. */
function lib(name: string, veg: boolean | null, vegan: boolean | null, extra: Record<string, unknown> = {}) {
  n++;
  return {
    id: `d${n}`, name, category: "x", calories_std: 300, protein_std: 20, carbs_std: 20, fat_std: 8,
    standard_serving_desc: "1 serving", standard_serving_g: 250, weight_unit: "g", is_indian: true,
    is_veg: veg, is_vegan: vegan, ...extra,
  };
}
function own(name: string, extra: Record<string, unknown> = {}) {
  n++;
  return {
    id: `own-${n}`, user_id: "u1", name, calories_per_100g: 100, protein_per_100g: 10, carbs_per_100g: 5, fat_per_100g: 2,
    fiber_per_100g: 1, standard_serving_g: 200, standard_serving_desc: "1 bowl", weight_unit: "g", created_at: "2026-12-01",
    ...extra,
  };
}

async function run(
  foods: unknown[],
  opts: {
    diet?: string;
    strategy?: string;
    isPro?: boolean;
    args?: Record<string, unknown>;
    env?: Record<string, string>;
    saved?: unknown[];
    failProfile?: boolean;
  } = {},
) {
  const fake = fakeSb({
    user_profile: [{ user_id: "u1", diet_preference: opts.diet ?? "non_veg", diet_strategy: opts.strategy ?? "balanced" }],
    food_database: foods as any[],
    user_custom_foods: (opts.saved ?? []) as any[],
  }, { failTables: opts.failProfile ? ["user_profile"] : [], hangTables: [] });
  const selects: string[] = [];
  const sb: any = {
    from(t: string) {
      const b: any = fake.sb.from(t);
      const orig = b.select;
      b.select = (c?: string, o?: any) => {
        if (t === "food_database") selects.push(c ?? "");
        return orig(c, o);
      };
      return b;
    },
  };
  for (const [k, v] of Object.entries(opts.env ?? {})) Deno.env.set(k, v);
  try {
    const res: any = await suggestMealTool.handler!(
      { userId: "u1", isPro: opts.isPro ?? true, sb, requestId: "r" } as any,
      { remainingKcal: 800, ...(opts.args ?? {}) } as any,
    );
    return { res, calls: fake.calls, selects };
  } finally {
    for (const k of Object.keys(opts.env ?? {})) Deno.env.delete(k);
  }
}
const names = (res: any): string[] => res.top_picks.map((p: any) => p.name);
const foodCalls = (calls: any[]) => calls.filter((c) => c.table === "food_database");

Deno.test("the switch is exactly the string true, read per call", () => {
  for (const [v, want] of [["true", true], ["TRUE", false], ["1", false], ["", false]] as const) {
    Deno.env.set(SWITCH, v);
    try {
      assertEquals(suggestMealAppDietFilterOff(), want, v);
    } finally {
      Deno.env.delete(SWITCH);
    }
  }
  assertEquals(suggestMealAppDietFilterOff(), false);
});

Deno.test("switch on: every request recorded BEFORE the change answers as it did, byte for byte", async () => {
  const gold = JSON.parse(await Deno.readTextFile(new URL("../../testdata/suggest_meal_pre_oi599.json", import.meta.url)));
  assert(gold.cases.length >= 76);
  let differsByDefault = 0;
  let veganCases = 0;
  let veganDiffers = 0;
  const goldFood = new Map<string, any>(gold.foods.map((f: any) => [f.name, f]));
  for (const c of gold.cases) {
    const opts = {
      diet: c.diet ?? "non_veg",
      strategy: c.strategy ?? "balanced",
      isPro: c.isPro,
      args: c.args,
      saved: c.saved,
      failProfile: c.failProfile === true,
    };
    const off = await run(gold.foods, { ...opts, env: OFF });
    assertEquals(off.res, c.answer, c.name);
    const on = await run(gold.foods, opts);
    if (JSON.stringify(on.res) !== JSON.stringify(c.answer)) differsByDefault++;
    // Balanced, and Keto with a cap, on rows whose tags and names agree: the new rule gives the same
    // answer for a vegetarian and a non-vegetarian (the name lists differ only for egg / fish).
    // OI-699 step 2: NOT for a vegan. The coach's own vegan name check left this path, so a row tagged
    // vegan whose name holds a dairy or honey word is offered now, as the app offers it.
    const sameRule = (c.strategy === "balanced" || c.strategy === "keto") && c.diet !== "vegan" &&
      ["non_veg", "veg"].includes(c.diet);
    if (sameRule) assertEquals(on.res, c.answer, `${c.name} (default)`);
    if (c.diet === "vegan" && c.strategy === "balanced") {
      // The ONLY way a Balanced vegan answer moved is the removed name check: never fewer candidates,
      // and every pick the golden did not hold is a row tagged vegan that the name check rejected.
      veganCases++;
      assert(on.res.total_candidates_searched >= c.answer.total_candidates_searched, c.name);
      const before = new Set<string>(c.answer.top_picks.map((p: any) => p.name));
      for (const p of on.res.top_picks) {
        // a saved food is judged by its own rule (B-pass finding 2: skipped by its flag, not by its name)
        if (before.has(p.name) || p.own === true) continue;
        const row = goldFood.get(p.name);
        assert(row !== undefined, `${c.name}: ${p.name} is no golden food`);
        assertEquals(row.is_vegan, true, `${c.name}: ${p.name}`);
        assert(passesFoodType(row, "vegan"), `${c.name}: ${p.name}`);
        assert(!veganRowAllowed(p.name), `${c.name}: ${p.name} was not hidden by the name check`);
      }
      if (JSON.stringify(on.res) !== JSON.stringify(c.answer)) veganDiffers++;
    }
  }
  assert(veganCases >= 3, `only ${veganCases} Balanced vegan requests in the golden`);
  assert(veganDiffers >= 1, "no Balanced vegan answer moved: the assertion above proved nothing");
  // the golden is not vacuous: the default path differs from it on many requests (every Low carb one)
  assert(differsByDefault >= 20, `only ${differsByDefault} recorded requests differ under the new rule`);
});

Deno.test("the two tag columns are selected on the new path only", async () => {
  const foods = [lib("Dal", true, true)];
  for (const diet of ["non_veg", "veg", "vegan", "eggetarian", "pescatarian"]) {
    const on = await run(foods, { diet });
    assert(on.selects.length > 0);
    for (const s of on.selects) assert(/, is_veg, is_vegan$/.test(s), `${diet}: ${s}`);
    const off = await run(foods, { diet, env: OFF });
    for (const s of off.selects) assert(!s.includes("is_veg"), `${diet} switch: ${s}`);
  }
});

Deno.test("a row the query's column filter ADMITS and the app's rule rejects is not offered", async () => {
  const foods = [
    lib("Moong Dal", true, true),
    // the vegan query filters is_vegan only: a row with no is_veg tag passes it
    lib("Untagged Sprouts", null, true),
    // tagged vegetarian and vegan, named exactly as a non-veg list entry
    lib("Chicken Curry", true, true),
    // tagged vegetarian, no vegan tag
    lib("Untagged Vegan Rice", true, null),
  ];
  const vegan = await run(foods, { diet: "vegan" });
  assertEquals(names(vegan.res).sort(), ["Moong Dal"]);
  const veg = await run(foods, { diet: "veg" });
  assertEquals(names(veg.res).sort(), ["Moong Dal", "Untagged Vegan Rice"]);
  // the two-query path filters its VEG rows too (query A)
  for (const diet of ["eggetarian", "pescatarian"]) {
    const r = await run(foods, { diet });
    assertEquals(names(r.res).sort(), ["Moong Dal", "Untagged Vegan Rice"], diet);
  }
  // a non-vegetarian is offered every row, tagged or not
  const nonVeg = await run(foods, { diet: "non_veg" });
  assertEquals(names(nonVeg.res).sort(), ["Chicken Curry", "Moong Dal", "Untagged Sprouts", "Untagged Vegan Rice"]);
  // before the change (the switch) the column filters alone decided
  const old = await run(foods, { diet: "vegan", env: OFF });
  assertEquals(names(old.res).sort(), ["Chicken Curry", "Moong Dal", "Untagged Sprouts"]);
});

Deno.test("egg and fish rows by the app's name rule: fish beside egg is fish, bhurji is egg, an added meat word is meat", async () => {
  const foods = [
    lib("Moong Dal", true, true),
    lib("Basa Fillet, Grilled", false, false),
    lib("Tuna Egg Salad", false, false),
    lib("Mushroom Bhurji", false, false),
    lib("Egg Fishcake", false, false),
    lib("Egg Shawarma Wrap", false, false),
    lib("Boiled Eggs", false, false),
    lib("Chicken Curry", false, false),
  ];
  const egg = await run(foods, { diet: "eggetarian", args: { remainingKcal: 3000 } });
  assertEquals(new Set(names(egg.res)), new Set(["Moong Dal", "Mushroom Bhurji", "Boiled Eggs"]));
  const pesc = await run(foods, { diet: "pescatarian", args: { remainingKcal: 3000 } });
  assertEquals(pesc.res.total_candidates_searched, 6);
  for (const x of ["Basa Fillet, Grilled", "Tuna Egg Salad", "Mushroom Bhurji", "Egg Fishcake", "Boiled Eggs"]) {
    // five picks at most: read the candidates through a query without the others
    const one = await run([lib(x, false, false)], { diet: "pescatarian" });
    assertEquals(names(one.res), [x]);
  }
  for (const x of ["Egg Shawarma Wrap", "Chicken Curry"]) {
    for (const diet of ["eggetarian", "pescatarian"]) {
      const one = await run([lib(x, false, false)], { diet });
      assertEquals(names(one.res), [], `${diet} ${x}`);
    }
  }
  // the coach's rule before the change allowed the egg shawarma and missed the bhurji
  const old = await run([lib("Egg Shawarma Wrap", false, false), lib("Mushroom Bhurji", false, false)], { diet: "eggetarian", env: OFF });
  assertEquals(names(old.res), ["Egg Shawarma Wrap"]);
});

Deno.test("own: a capsule is never suggested to an eggetarian or a pescatarian; a non-vegetarian's rows are not name-filtered", async () => {
  const foods = [lib("Fish Oil Capsule (1g)", false, false), lib("Egg Yolk Lecithin Capsule", false, false), lib("Fish Curry", false, false)];
  assertEquals(names((await run(foods, { diet: "pescatarian" })).res), ["Fish Curry"]);
  assertEquals(names((await run(foods, { diet: "eggetarian" })).res), []);
  assertEquals(names((await run(foods, { diet: "non_veg" })).res).sort(), ["Egg Yolk Lecithin Capsule", "Fish Curry", "Fish Oil Capsule (1g)"]);
});

Deno.test("OI-699 step 2: for a vegan the tag and the app's rule decide a library row; the coach's name check is the switch's and the saved foods'", async () => {
  // new path: a row tagged vegan is offered whatever its name says
  const foods = [lib("Moong Dal", true, true), lib("Honey Oat Bar", true, true), lib("Pav Bhaji", true, true)];
  assert(!veganRowAllowed("Honey Oat Bar") && !veganRowAllowed("Pav Bhaji"), "precondition: the name check rejects both");
  const { res } = await run(foods, { diet: "vegan" });
  assertEquals(names(res).sort(), ["Honey Oat Bar", "Moong Dal", "Pav Bhaji"]);
  // the same name tagged not vegan, or with no vegan tag, is not offered (the tag decides both ways)
  const tagged = await run([lib("Moong Dal", true, true), lib("Honey Oat Bar", true, false), lib("Oat Bar", true, null)], { diet: "vegan" });
  assertEquals(names(tagged.res), ["Moong Dal"]);
  // a name on the app's exact dairy-or-egg list is hidden by the PORT although tagged vegan (the old
  // name check passes "Dal Makhani", so only the port can be what hides it)
  assert(veganRowAllowed("Dal Makhani"), "precondition: the old name check passes it");
  const exact = await run([lib("Moong Dal", true, true), lib("Dal Makhani", true, true)], { diet: "vegan" });
  assertEquals(names(exact.res), ["Moong Dal"]);
  // the switch: the path before OI-599, name check included
  const old = await run(foods, { diet: "vegan", env: OFF });
  assertEquals(names(old.res), ["Moong Dal"]);
  // the user's SAVED food has no tags: the name check still judges it, on both paths. The library here
  // holds no row of that name (a held-back saved food does not hide a same-named library row).
  for (const env of [undefined, OFF]) {
    const r = await run([lib("Moong Dal", true, true)], { diet: "vegan", saved: [own("Honey Oat Bar"), own("Oat Bar")], env });
    assert(!names(r.res).includes("Honey Oat Bar"), `saved Honey Oat Bar offered (${env ? "switch" : "default"})`);
    assert(names(r.res).includes("Oat Bar"), `control: a saved food with a plain name is offered (${env ? "switch" : "default"})`);
  }
});

// B-pass finding 1 (docs/reviews/e0d3db5ea-review.md): the removal was pinned on the plain Balanced
// request only; a name check kept for one strategy or one argument stayed green.
Deno.test("OI-699 step 2: the tag decides for a vegan under every strategy and every argument; the switch hides the row in each", async () => {
  const foods = [
    lib("Moong Dal", true, true, { calories_std: 200 }),
    lib("Honey Oat Bar", true, true, { calories_std: 200 }),
  ];
  const cases: Array<{ name: string; strategy?: string; args?: Record<string, unknown> }> = [
    { name: "balanced" },
    { name: "low carb", strategy: "low_carb" },
    { name: "keto (a vegan's plan is Low carb)", strategy: "keto" },
    { name: "cuisine indian", args: { cuisine: "indian" } },
    { name: "meal type", args: { mealType: "lunch" } },
    { name: "a small budget", args: { remainingKcal: 250 } },
    { name: "an excluded ingredient", args: { excludeIngredients: ["paneer"] } },
    { name: "a protein ask", args: { remainingProteinG: 30 } },
    { name: "isVeg", args: { isVeg: true } },
    { name: "low carb, indian, lunch, exclude", strategy: "low_carb", args: { cuisine: "indian", mealType: "lunch", excludeIngredients: ["paneer"] } },
  ];
  for (const c of cases) {
    const opts = { diet: "vegan", strategy: c.strategy, args: c.args };
    const on = await run(foods, opts);
    assertEquals(names(on.res).sort(), ["Honey Oat Bar", "Moong Dal"], c.name);
    const old = await run(foods, { ...opts, env: OFF });
    assertEquals(names(old.res), ["Moong Dal"], `${c.name} (switch)`);
  }
});

// B-pass finding 4: a saved food the name rule holds back does not hide a library row of the same name.
Deno.test("OI-699 step 2: a held-back saved food does not hide a same-named library row tagged vegan", async () => {
  const foods = [lib("Moong Dal", true, true), lib("Honey Oat Bar", true, true)];
  const { res } = await run(foods, { diet: "vegan", saved: [own("Honey Oat Bar")] });
  const bar = res.top_picks.filter((p: any) => p.name === "Honey Oat Bar");
  assertEquals(bar.length, 1);
  assert(bar[0].own !== true, "the pick is the library row, not the saved food");
});

Deno.test("a failed profile read: vegan options through the app's rule, no cap, no strategy note", async () => {
  const foods = [
    lib("Moong Dal", true, true),
    lib("Paneer Tikka", true, false),
    lib("Untagged Sprouts", null, true),
    lib("Veg Pulao", true, true, { carbs_std: 45 }),
    lib("Chicken Curry", false, false),
  ];
  const { res, calls } = await run(foods, { diet: "non_veg", strategy: "low_carb", failProfile: true });
  assertEquals(names(res).sort(), ["Moong Dal", "Veg Pulao"]);
  for (const c of foodCalls(calls)) assert(!c.filters.some((f: unknown[]) => f[1] === "carbs_std" || f[1] === "category"));
  assert(!res.notes.includes(LOW_CARB_PLAN_NOTE));
  assert(!res.notes.some((x: string) => x.startsWith("Filtered for diet strategy")));
  assert(res.notes.includes("Could not read the user's food type; showing vegan options, which suit every food type."));
});

Deno.test("Low carb: a saved food with unknown carbs is offered (no cap to check); Keto still leaves it out and says so", async () => {
  const foods = [lib("Moong Dal", true, true, { carbs_std: 3 })];
  const saved = [own("Mystery Mix", { carbs_per_100g: null })];
  const low = await run(foods, { strategy: "low_carb", saved });
  assert(names(low.res).includes("Mystery Mix"), JSON.stringify(names(low.res)));
  assert(!low.res.notes.includes(ownCarbsUnknownNote(1)));
  assert(low.res.notes.includes(LOW_CARB_PLAN_NOTE));
  const keto = await run(foods, { strategy: "keto", saved });
  assert(!names(keto.res).includes("Mystery Mix"));
  assert(keto.res.notes.includes(ownCarbsUnknownNote(1)));
  // before the change Low carb left it out
  const old = await run(foods, { strategy: "low_carb", saved, env: OFF });
  assert(!names(old.res).includes("Mystery Mix"));
  assert(old.res.notes.includes(ownCarbsUnknownNote(1)));
});

Deno.test("Keto (not vegan) keeps the 6 g cap and leaves powders out, on every query", async () => {
  const foods = [
    lib("Paneer Tikka", true, false, { carbs_std: 6 }),
    lib("Masala Peanuts", true, true, { carbs_std: 6.1 }),
    lib("Boiled Eggs", false, false, { carbs_std: 1 }),
    lib("Whey Isolate", true, false, { carbs_std: 2, category: "supplements", protein_std: 80 }),
  ];
  for (const diet of ["non_veg", "veg", "eggetarian", "pescatarian"]) {
    const { res, calls } = await run(foods, { diet, strategy: "keto" });
    for (const c of foodCalls(calls)) {
      assert(c.filters.some((f: unknown[]) => f[0] === "lte" && f[1] === "carbs_std" && f[2] === 6), diet);
      assert(c.filters.some((f: unknown[]) => f[0] === "neq" && f[1] === "category" && f[2] === "supplements"), diet);
    }
    assert(names(res).includes("Paneer Tikka"), diet);
    assert(!names(res).includes("Masala Peanuts") && !names(res).includes("Whey Isolate"), diet);
    assert(res.notes.includes("Filtered for diet strategy: Keto (at most 6 g carbs per serving; protein powders left out)."));
    assert(!res.notes.includes(LOW_CARB_PLAN_NOTE));
  }
});

// ---------- review fold (B-pass of 65c7ef288) ----------

Deno.test("B-pass 1: Low carb lists picks at or under 25 g carbs first, never drops a higher-carb food, and leaves powders out", async () => {
  assertEquals(LOW_CARB_PREFER_CARBS_G, 25);
  assert(LOW_CARB_PLAN_NOTE.includes("at or under 25 g carbs per serving are listed first"));
  // five protein-dense high-carb foods outrank the low-carb ones on protein alone
  const dense = [1, 2, 3, 4, 5].map((i) => lib(`Dense Shake ${i}`, true, true, { protein_std: 60 + i, carbs_std: 40 + i }));
  const foods = [
    ...dense,
    lib("At The Line", true, true, { protein_std: 12, carbs_std: 25 }),
    lib("Just Over", true, true, { protein_std: 59, carbs_std: 25.1 }),
    lib("Low Tofu", true, true, { protein_std: 20, carbs_std: 4 }),
    lib("Whey Isolate", true, false, { protein_std: 80, carbs_std: 2, category: "supplements" }),
  ];
  for (const profile of [{ diet: "veg", strategy: "low_carb" }, { diet: "vegan", strategy: "keto" }]) {
    const { res } = await run(foods, profile);
    // the two known-low picks first (by protein among themselves), then the best of the rest
    assertEquals(names(res), ["Low Tofu", "At The Line", "Dense Shake 5", "Dense Shake 4", "Dense Shake 3"], JSON.stringify(profile));
    assertEquals(res.total_candidates_searched, 8, "no food is dropped for its carbs; the powder is");
    assertEquals(res.notes[0], LOW_CARB_PLAN_NOTE);
  }
  // a protein target does not outrank the preference: a low-carb miss still comes before a high-carb hit
  const target = await run(foods, { diet: "veg", strategy: "low_carb", args: { remainingProteinG: 30 } });
  assertEquals(names(target.res).slice(0, 2), ["Low Tofu", "At The Line"]);
  // Balanced and Keto rank as before: protein first
  const balanced = await run(foods, { diet: "veg", strategy: "balanced" });
  assertEquals(names(balanced.res)[0], "Whey Isolate");
  assertEquals(names(balanced.res).includes("Low Tofu"), false);
  const free = await run(foods, { diet: "veg", strategy: "low_carb", isPro: false });
  assertEquals(names(free.res)[0], "Whey Isolate");
  // the switch: the old cap (nothing over 25 g at all)
  const old = await run(foods, { diet: "veg", strategy: "low_carb", env: OFF });
  assertEquals(names(old.res), ["Low Tofu", "At The Line"]);
});

Deno.test("B-pass 1: a saved food with unknown carbs is not known to be low: it ranks after the known-low picks", async () => {
  const foods = [lib("Low Tofu", true, true, { protein_std: 5, carbs_std: 4 }), lib("Rice Bowl", true, true, { protein_std: 6, carbs_std: 60 })];
  const saved = [own("Mystery Mix", { carbs_per_100g: null, protein_per_100g: 40 }), own("Known Shake", { carbs_per_100g: 2, protein_per_100g: 3 })];
  const { res } = await run(foods, { strategy: "low_carb", saved });
  const order = names(res);
  assert(order.indexOf("Low Tofu") < order.indexOf("Mystery Mix"), JSON.stringify(order));
  assert(order.indexOf("Known Shake") < order.indexOf("Mystery Mix"), JSON.stringify(order));
  assert(order.includes("Rice Bowl") && order.includes("Mystery Mix"));
});

Deno.test("B-pass 2: the model's isVeg narrows the rule too: a row tagged vegetarian that only the egg or fish exception admits is not offered", async () => {
  // tagged vegetarian, named exactly as a non-veg list entry: the veg rule rejects it, the eggetarian and
  // pescatarian rules admit it through the egg family, a non-vegetarian is offered everything
  const foods = [lib("Moong Dal", true, true), lib("Egg (Whole, boiled)", true, true)];
  for (const diet of ["eggetarian", "pescatarian", "non_veg"]) {
    const wide = await run(foods, { diet });
    assertEquals(names(wide.res).sort(), ["Egg (Whole, boiled)", "Moong Dal"], diet);
    const narrowed = await run(foods, { diet, args: { isVeg: true } });
    assertEquals(names(narrowed.res), ["Moong Dal"], `${diet} with isVeg`);
  }
});
