// OI-623 (docs/plans/coach-suggest-own-foods.md): suggestMeal also offers the user's OWN saved foods.
// Own small fixtures (not the shared FOODS) so a change to those rows cannot move these expectations.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { fakeSb } from "./fake_sb.ts";
import {
  OWN_CUISINE_NOTE,
  OWN_PICK_NOTE,
  OWN_READ_FAILED_NOTE,
  ownCarbsUnknownNote,
  ownNameAllowed,
  suggestMealOwnFoodsOff,
  suggestMealTool,
} from "../nutrition/suggestMeal.ts";

let n = 0;
/** A library row: veg and vegan, 300 kcal; protein sets its rank. */
function lib(name: string, protein: number, extra: Record<string, unknown> = {}) {
  n++;
  return {
    id: `lib${n}`, name, category: "x", calories_std: 300, protein_std: protein, carbs_std: 20, fat_std: 8,
    standard_serving_desc: "1 serving", standard_serving_g: 250, weight_unit: "g", is_indian: true, is_veg: true, is_vegan: true,
    ...extra,
  };
}
/** An own food row (per-100 columns, as the app writes them). 200 g serving of 100 kcal per 100 = 200 kcal. */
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
  saved: unknown[] | "fail" | "hang",
  opts: { diet?: string; strategy?: string; isPro?: boolean; args?: Record<string, unknown>; env?: Record<string, string> } = {},
) {
  const failTables = saved === "fail" ? ["user_custom_foods"] : [];
  const hangTables = saved === "hang" ? ["user_custom_foods"] : [];
  const fake = fakeSb({
    user_profile: [{ user_id: "u1", diet_preference: opts.diet ?? "non_veg", diet_strategy: opts.strategy ?? "balanced" }],
    food_database: foods as any[],
    user_custom_foods: Array.isArray(saved) ? saved as any[] : [],
  }, { failTables, hangTables });
  for (const [k, v] of Object.entries(opts.env ?? {})) Deno.env.set(k, v);
  try {
    const res: any = await suggestMealTool.handler!(
      { userId: "u1", isPro: opts.isPro ?? true, sb: fake.sb, requestId: "r" } as any,
      { remainingKcal: 800, ...(opts.args ?? {}) } as any,
    );
    return { res, calls: fake.calls };
  } finally {
    for (const k of Object.keys(opts.env ?? {})) Deno.env.delete(k);
  }
}
const ownReads = (calls: any[]) => calls.filter((c) => c.table === "user_custom_foods");
const names = (res: any) => res.top_picks.map((p: any) => p.name);

Deno.test("an own food is offered, marked own, with the app's serving values, and the note says how to read it", async () => {
  const { res, calls } = await run([lib("Dal", 20)], [own("Amul Shake", { protein_per_100g: 12.5 })]);
  const pick = res.top_picks.find((p: any) => p.name === "Amul Shake");
  assert(pick, JSON.stringify(res.top_picks));
  assertEquals(pick.own, true);
  assertEquals(pick.id, "");
  assertEquals([pick.serving_g, pick.serving_unit, pick.serving_desc], [200, "g", "1 bowl"]);
  assertEquals([pick.calories, pick.protein_g, pick.carbs_g, pick.fat_g], [200, 25, 10, 4]);
  assertEquals(pick.unknown, undefined);
  assertEquals(res.notes.filter((x: string) => x === OWN_PICK_NOTE).length, 1);
  assertEquals(ownReads(calls).length, 1);
  assert(ownReads(calls)[0].filters.some((f: any) => f[0] === "eq" && f[1] === "user_id" && f[2] === "u1"), "the read is filtered by user");
});

Deno.test("no uuid of a saved food ever reaches the answer", async () => {
  const row = own("Amul Shake");
  const { res } = await run([lib("Dal", 20)], [row]);
  assert(!JSON.stringify(res).includes(row.id as string));
});

Deno.test("another user's row is never offered even when the query's own filter is ignored (the second check)", async () => {
  const fake = fakeSb({
    user_profile: [{ user_id: "u1", diet_preference: "non_veg" }],
    food_database: [lib("Dal", 20)] as any[],
  });
  const sb: any = {
    from(t: string) {
      if (t !== "user_custom_foods") return fake.sb.from(t);
      const rows = [own("Their Shake", { user_id: "u2" }), own("My Shake")];
      const b: any = { select: () => b, eq: () => b, order: () => b, limit: () => b, then: (r: any) => r({ data: rows, error: null }) };
      return b;
    },
  };
  const res: any = await suggestMealTool.handler!({ userId: "u1", isPro: true, sb, requestId: "r" } as any, { remainingKcal: 800 } as any);
  assertEquals(names(res).includes("Their Shake"), false);
  assertEquals(names(res).includes("My Shake"), true);
});

Deno.test("ownNameAllowed: the five food types over realistic names", () => {
  const T = (name: string, expected: Record<string, boolean>) => {
    for (const [type, ok] of Object.entries(expected)) assertEquals(ownNameAllowed(name, type as any), ok, `${name} / ${type}`);
  };
  T("Paneer Bhurji", { non_veg: true, veg: true, vegan: false, eggetarian: true, pescatarian: true });
  T("Egg Bhurji", { non_veg: true, veg: false, vegan: false, eggetarian: true, pescatarian: true });
  T("Moong Dal", { non_veg: true, veg: true, vegan: true, eggetarian: true, pescatarian: true });
  T("Soya Chunks Curry", { non_veg: true, veg: true, vegan: true, eggetarian: true, pescatarian: true });
  T("Chicken Biryani", { non_veg: true, veg: false, vegan: false, eggetarian: false, pescatarian: false });
  T("Fish Curry Rice", { non_veg: true, veg: false, vegan: false, eggetarian: false, pescatarian: true });
  T("Whey Shake", { non_veg: true, veg: true, vegan: false, eggetarian: true, pescatarian: true });
  T("Quail Egg Salad", { non_veg: true, veg: false, vegan: false, eggetarian: true, pescatarian: true });
  // the stated limit: a name with no animal word passes, a few vegetarian dishes with a meat word are held back
  assertEquals(ownNameAllowed("Amul Protein Shake", "vegan"), true);
  assertEquals(ownNameAllowed("Meatless Burger", "veg"), false);
});

Deno.test("food type: a veg user is never offered an own food whose name says egg, fish or meat", async () => {
  const { res } = await run([lib("Dal", 20)], [own("Egg Bhurji"), own("Chicken Biryani"), own("Moong Dal")], { diet: "veg" });
  assertEquals(names(res).includes("Moong Dal"), true);
  assertEquals(names(res).includes("Egg Bhurji"), false);
  assertEquals(names(res).includes("Chicken Biryani"), false);
});

Deno.test("a failed profile read behaves as the library does: vegan options (the vegan name rule)", async () => {
  const fake = fakeSb({
    user_profile: [], food_database: [lib("Dal", 20)] as any[], user_custom_foods: [own("Paneer Bhurji"), own("Moong Dal")] as any[],
  }, { failTables: ["user_profile"] });
  const res: any = await suggestMealTool.handler!({ userId: "u1", isPro: true, sb: fake.sb, requestId: "r" } as any, { remainingKcal: 800 } as any);
  assertEquals(names(res).includes("Paneer Bhurji"), false);
  assertEquals(names(res).includes("Moong Dal"), true);
});

Deno.test("the carbs cap: a known low-carb own food is offered, an unknown one is left out and counted, a high one is out", async () => {
  const lowCarb = own("Keto Shake", { carbs_per_100g: 2 }); // 4 g carbs per serving
  const highCarb = own("Sweet Shake", { carbs_per_100g: 20 }); // 40 g
  const noCarb = own("Mystery Shake", { carbs_per_100g: null, carbs_std: null });
  const { res } = await run([lib("Tofu", 20, { carbs_std: 2 })], [lowCarb, highCarb, noCarb], { diet: "non_veg", strategy: "keto" });
  assertEquals(names(res).includes("Keto Shake"), true);
  assertEquals(names(res).includes("Sweet Shake"), false);
  assertEquals(names(res).includes("Mystery Shake"), false);
  assert(res.notes.includes(ownCarbsUnknownNote(1)), JSON.stringify(res.notes));
});

Deno.test("cuisine indian: own foods are not tagged, none is offered, one note says so (none when there is no saved food)", async () => {
  const withSaved = await run([lib("Dal", 20)], [own("Amul Shake")], { args: { cuisine: "indian" } });
  assertEquals(names(withSaved.res).includes("Amul Shake"), false);
  assert(withSaved.res.notes.includes(OWN_CUISINE_NOTE));
  const none = await run([lib("Dal", 20)], [], { args: { cuisine: "indian" } });
  assertEquals(none.res.notes.includes(OWN_CUISINE_NOTE), false);
});

Deno.test("the calorie ceiling is kcal * 1.1 inclusive, and excludeIngredients applies to an own name", async () => {
  // remainingKcal 120: 120 * 1.1 is exactly 132 in floating point; 100 kcal per 100 g * 132 g = 132
  const edge = own("Edge Bowl", { standard_serving_g: 132 });
  const over = own("Over Bowl", { standard_serving_g: 133 });
  const peanut = own("Peanut Bowl", { standard_serving_g: 100 });
  const { res } = await run([lib("Dal", 20, { calories_std: 100 })], [edge, over, peanut], { args: { remainingKcal: 120, excludeIngredients: ["peanut"] } });
  assertEquals(names(res).includes("Edge Bowl"), true);
  assertEquals(names(res).includes("Over Bowl"), false);
  assertEquals(names(res).includes("Peanut Bowl"), false);
});

Deno.test("a blank macro is unknown, never 0: null, named in unknown, never a protein-target hit, ranked after known", async () => {
  const blank = own("Blank Shake", { protein_per_100g: null, protein_std: null, calories_per_100g: 100 });
  const lowLib = lib("Rice", 2);
  const target = await run([lowLib], [blank], { args: { remainingProteinG: 40 } });
  const pick = target.res.top_picks.find((p: any) => p.name === "Blank Shake");
  assertEquals([pick.protein_g, pick.protein_per_100kcal, pick.unknown], [null, null, ["protein"]]);
  // never a hit: the "no options reach" note appears and the known library row ranks first
  assert(target.res.notes.some((x: string) => x.startsWith("No options reach 40g protein")), JSON.stringify(target.res.notes));
  assertEquals(names(target.res)[0], "Rice");
  // no protein target: still never a hit (null >= 0 is true in JS), and it sorts after a known density
  const noTarget = await run([lowLib], [blank]);
  assertEquals(names(noTarget.res), ["Rice", "Blank Shake"]);
});

Deno.test("with a target nobody reaches, an unknown protein is no hit (the note stays) and its unknown density sorts after a known zero", async () => {
  // both are outside the hit group (target 40): the library row has protein 0 (density 0), the own food has none (density unknown).
  // Ideal calories are 560: the own food (560 kcal) is the closer one, so ONLY the null-last rule keeps the library row first.
  const blank = own("Blank Shake", { protein_per_100g: null, protein_std: null, standard_serving_g: 560 });
  const zero = lib("Zero Rice", 0);
  const { res } = await run([zero], [blank], { args: { remainingProteinG: 40 } });
  assertEquals(names(res), ["Zero Rice", "Blank Shake"]);
  assert(res.notes.some((x: string) => x.startsWith("No options reach 40g protein")));
});

Deno.test("a known own protein reaches the target and ranks by density like a library row", async () => {
  const strong = own("Strong Shake", { protein_per_100g: 30 }); // 60 g in 200 g
  const { res } = await run([lib("Rice", 2)], [strong], { args: { remainingProteinG: 40 } });
  assertEquals(names(res)[0], "Strong Shake");
  assertEquals(res.notes.some((x: string) => x.startsWith("No options reach")), false);
});

Deno.test("an empty library does not hide an own food; with none the empty answer is today's", async () => {
  const withOwn = await run([], [own("Amul Shake")]);
  assertEquals(names(withOwn.res), ["Amul Shake"]);
  assertEquals(withOwn.res.notes.some((x: string) => x.startsWith("No foods matched")), false);
  const without = await run([], []);
  const off = await run([], [own("Amul Shake")], { env: { DISABLE_SUGGESTMEAL_OWN_FOODS: "true" } });
  assertEquals(without.res, off.res);
  assertEquals(without.res.top_picks, []);
  assert(without.res.notes.some((x: string) => x.startsWith("No foods matched")));
});

Deno.test("a food promoted into the library is not offered twice: the user's own copy wins", async () => {
  const { res } = await run([lib("Amul Shake", 30), lib("Dal", 20)], [own("Amul Shake")]);
  assertEquals(names(res).filter((x: string) => x === "Amul Shake").length, 1);
  assertEquals(res.top_picks.find((p: any) => p.name === "Amul Shake").own, true);
});

Deno.test("a failed own read is named and the answer is the library's; a read with no row is silent and equals the switch-off answer", async () => {
  const failed = await run([lib("Dal", 20)], "fail");
  assert(failed.res.notes.includes(OWN_READ_FAILED_NOTE));
  assertEquals(names(failed.res), ["Dal"]);
  const dal = [lib("Dal", 20)];
  const empty = await run(dal, []);
  const off = await run(dal, [own("Amul Shake")], { env: { DISABLE_SUGGESTMEAL_OWN_FOODS: "true" } });
  assertEquals(empty.res, off.res);
  assertEquals(empty.res.notes.includes(OWN_READ_FAILED_NOTE), false);
});

Deno.test("a read that never answers ends at the deadline with the failed-read note, not a hang", async () => {
  const t0 = Date.now();
  const { res } = await run([lib("Dal", 20)], "hang");
  assert(Date.now() - t0 < 3500);
  assert(res.notes.includes(OWN_READ_FAILED_NOTE));
});

Deno.test("the switch: exactly 'true' stops the read (zero user_custom_foods calls) and restores today's answer", async () => {
  const { res, calls } = await run([lib("Dal", 20)], [own("Amul Shake")], { env: { DISABLE_SUGGESTMEAL_OWN_FOODS: "true" } });
  assertEquals(ownReads(calls).length, 0);
  assertEquals(names(res), ["Dal"]);
  for (const v of ["TRUE", "1", "false", ""]) {
    Deno.env.set("DISABLE_SUGGESTMEAL_OWN_FOODS", v);
    assertEquals(suggestMealOwnFoodsOff(), false, v);
  }
  Deno.env.delete("DISABLE_SUGGESTMEAL_OWN_FOODS");
  assertEquals(suggestMealOwnFoodsOff(), false);
});

Deno.test("the pre-2b switch restores the whole pre-2b tool: no own read", async () => {
  const { res, calls } = await run([lib("Dal", 20)], [own("Amul Shake")], { env: { DISABLE_SUGGESTMEAL_STORED_FOOD_TYPE: "true" } });
  assertEquals(ownReads(calls).length, 0);
  assertEquals(names(res).includes("Amul Shake"), false);
});

Deno.test("the own note comes from the FINAL picks: an own food outside the top five adds no note", async () => {
  const strong = [1, 2, 3, 4, 5].map((i) => lib(`Strong ${i}`, 60 + i));
  const { res } = await run(strong, [own("Weak Shake", { protein_per_100g: 1 })]);
  assertEquals(names(res).includes("Weak Shake"), false);
  assertEquals(res.notes.includes(OWN_PICK_NOTE), false);
});

Deno.test("library-only answers are unchanged: the same rows give the same picks with the switch on or an empty saved list", async () => {
  const foods = [lib("A", 30), lib("B", 25), lib("C", 25, { calories_std: 200 }), lib("D", 5)];
  const a = await run(foods, []);
  const b = await run(foods, [own("Zed Shake")], { env: { DISABLE_SUGGESTMEAL_OWN_FOODS: "true" } });
  assertEquals(a.res, b.res);
});
