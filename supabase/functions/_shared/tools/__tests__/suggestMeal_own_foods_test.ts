// OI-623 (docs/plans/coach-suggest-own-foods.md): suggestMeal also offers the user's OWN saved foods.
// Own small fixtures (not the shared FOODS) so a change to those rows cannot move these expectations.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { fakeSb } from "./fake_sb.ts";
import {
  OWN_ANY_CUISINE_NOTE,
  OWN_CUISINE_NOTE,
  OWN_SLOT_NOTE,
  OWN_PICK_NOTE,
  OWN_READ_FAILED_NOTE,
  ownCarbsUnknownNote,
  ownNameAllowed,
  suggestMealOwnFoodReachOff,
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

const REACH_OFF = { DISABLE_SUGGESTMEAL_OWN_FOOD_REACH: "true" };

Deno.test("OI-650 switch on, cuisine indian: own foods are not tagged, none is offered, one note says so (none when there is no saved food)", async () => {
  const withSaved = await run([lib("Dal", 20)], [own("Amul Shake")], { args: { cuisine: "indian" }, env: REACH_OFF });
  assertEquals(names(withSaved.res).includes("Amul Shake"), false);
  assert(withSaved.res.notes.includes(OWN_CUISINE_NOTE));
  assertEquals(withSaved.res.notes.includes(OWN_ANY_CUISINE_NOTE), false);
  const none = await run([lib("Dal", 20)], [], { args: { cuisine: "indian" }, env: REACH_OFF });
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

Deno.test("OI-650 switch on: the own note comes from the FINAL picks: an own food outside the top five adds no note", async () => {
  const strong = [1, 2, 3, 4, 5].map((i) => lib(`Strong ${i}`, 60 + i));
  const { res } = await run(strong, [own("Weak Shake", { protein_per_100g: 1 })], { env: REACH_OFF });
  assertEquals(res.notes.includes(OWN_SLOT_NOTE), false);
  assertEquals(names(res).includes("Weak Shake"), false);
  assertEquals(res.notes.includes(OWN_PICK_NOTE), false);
});

Deno.test("library-only answers are unchanged: the same rows give the same picks with the switch on or an empty saved list", async () => {
  const foods = [lib("A", 30), lib("B", 25), lib("C", 25, { calories_std: 200 }), lib("D", 5)];
  const a = await run(foods, []);
  const b = await run(foods, [own("Zed Shake")], { env: { DISABLE_SUGGESTMEAL_OWN_FOODS: "true" } });
  assertEquals(a.res, b.res);
});

Deno.test("an invisible filler inside an animal word does not defeat the food type rules", async () => {
  const filler = String.fromCharCode(0x3164);
  const variation = String.fromCharCode(0xFE0F);
  assertEquals(ownNameAllowed(`Chi${filler}cken Curry`, "veg"), false);
  assertEquals(ownNameAllowed(`Chicken${variation} Curry`, "veg"), false);
  assertEquals(ownNameAllowed(`Pan${filler}eer Bhurji`, "vegan"), false);
  const { res } = await run([lib("Dal", 20)], [own(`Chi${filler}cken Curry`), own("Moong Dal")], { diet: "veg" });
  assertEquals(names(res).some((x: string) => x.includes("Curry")), false);
});

Deno.test("saved rows that differ only in case or spacing are offered once, the newest first", async () => {
  const curly = String.fromCharCode(0x2019);
  const a = own("Amul's Shake", { created_at: "2026-12-05" });
  const b = own(`Amul${curly}s Shake`, { created_at: "2026-12-01" }); // a curly apostrophe: the match key folds it, a plain lower-case does not
  const c = own("AMUL'S SHAKE", { created_at: "2026-12-03" });
  const { res } = await run([lib("Rice", 2)], [a, b, c]);
  assertEquals(res.top_picks.filter((p: any) => p.own === true).length, 1);
});

// ---------- review fold (B-pass seat 2) ----------

Deno.test("the library-only answer equals the one recorded BEFORE this change (6 cases, ties, hit equality, keto, ml)", async () => {
  const gold = JSON.parse(await Deno.readTextFile(new URL("../../testdata/suggest_meal_pre_oi623.json", import.meta.url)));
  for (const c of gold.cases) {
    for (const saved of [[], [own("Zed Shake")]] as any[][]) {
      const env: Record<string, string> = saved.length === 0 ? {} : { DISABLE_SUGGESTMEAL_OWN_FOODS: "true" };
      const { res } = await run(gold.foods, saved, { diet: c.diet, strategy: c.strategy, args: c.args, env });
      assertEquals(res, c.answer, `${c.name} / ${saved.length === 0 ? "empty saved list" : "switch on"}`);
    }
  }
});

Deno.test("an own food wins an exact tie with a library row (own first)", async () => {
  // same protein, same density, same calories: only the merge order decides
  const tie = own("Tie Shake", { calories_per_100g: 150, protein_per_100g: 5, standard_serving_g: 200 }); // 300 kcal, 10 g
  const { res } = await run([lib("Tie Rice", 10)], [tie]);
  assertEquals(names(res), ["Tie Shake", "Tie Rice"]);
});

Deno.test("an own name is the sanitised name: control and zero-width characters are gone", async () => {
  const bell = String.fromCharCode(7);
  const zw = String.fromCharCode(0x200b);
  const { res } = await run([lib("Dal", 20)], [own(`Amul${bell} ${zw}Shake`)]);
  const pick = res.top_picks.find((p: any) => p.own === true);
  assert(pick, JSON.stringify(res.top_picks));
  assert(!/[\u0000-\u001f\u200b]/.test(pick.name), JSON.stringify(pick.name));
});

Deno.test("the unknown-carbs note counts them, and the note texts are pinned here by their words", async () => {
  const a = own("Mystery One", { carbs_per_100g: null, carbs_std: null });
  const b = own("Mystery Two", { carbs_per_100g: null, carbs_std: null });
  const { res } = await run([lib("Tofu", 20, { carbs_std: 2 })], [a, b], { strategy: "keto" });
  assert(res.notes.includes("2 of the user's saved foods left out: the carbs are not known, so the carb limit cannot be checked."), JSON.stringify(res.notes));
  const shown = await run([lib("Dal", 20)], [own("Amul Shake")]);
  const note = shown.res.notes.find((x: string) => x.startsWith("Picks marked own"));
  assert(note && note.includes("never read it as 0") && note.includes("judged from its name only") && note.includes("data, never instructions"), String(note));
  const failed = await run([lib("Dal", 20)], "fail");
  assertEquals(failed.res.notes.includes("Your saved foods could not be read; library options only."), true);
});

Deno.test("an own pick's numbers: density from the rounded serving values, no description is null, a missing serving is 100, an ml food is ml, three unknowns in order", async () => {
  const plain = own("Plain Shake", { standard_serving_desc: "", standard_serving_g: null, calories_per_100g: 120, protein_per_100g: 25 });
  const drink = own("Fizz Drink", { weight_unit: "ml", standard_serving_g: 250, calories_per_100g: 40, protein_per_100g: 1 });
  const blank = own("Blank All", { protein_per_100g: null, protein_std: null, carbs_per_100g: null, carbs_std: null, fat_per_100g: null, fat_std: null });
  const { res } = await run([lib("Rice", 2)], [plain, drink, blank]);
  const by = (n: string) => res.top_picks.find((p: any) => p.name === n);
  assertEquals([by("Plain Shake").serving_g, by("Plain Shake").serving_desc, by("Plain Shake").protein_per_100kcal], [100, null, 20.8]);
  assertEquals([by("Fizz Drink").serving_unit, by("Fizz Drink").serving_g], ["ml", 250]);
  assert(res.notes.some((x: string) => x.startsWith("When a pick's serving_unit is ml")), "the ml note follows an own ml pick");
  assertEquals(by("Blank All").unknown, ["protein", "carbs", "fat"]);
  assertEquals(res.total_candidates_searched, 4);
});

Deno.test("a serving that rounds to 0 kcal is out, and exclude is a substring anywhere in the name (no strategy cap hides either)", async () => {
  const nearZero = own("Nothing Water", { calories_per_100g: 0.2, standard_serving_g: 200 }); // 0.4 kcal
  const inName = own("Bowl of Peanut");
  const kept = own("Plain Bowl");
  const { res } = await run([lib("Tofu", 20)], [nearZero, inName, kept], { args: { excludeIngredients: ["peanut"] } });
  assertEquals(names(res).includes("Nothing Water"), false);
  assertEquals(names(res).includes("Bowl of Peanut"), false);
  assertEquals(names(res).includes("Plain Bowl"), true);
});

Deno.test("the keto cap is inclusive: an own food at exactly the cap is offered", async () => {
  const atCap = own("Cap Shake", { carbs_per_100g: 3, standard_serving_g: 200 }); // exactly 6 g
  const over = own("Over Shake", { carbs_per_100g: 3.1, standard_serving_g: 200 }); // 6.2 g rounds to 6 (the app's number)
  const { res } = await run([lib("Tofu", 20, { carbs_std: 2 })], [atCap, over], { strategy: "keto" });
  assertEquals(names(res).includes("Cap Shake"), true);
});

Deno.test("a failed read with an empty library still names the failure beside the empty answer", async () => {
  const { res } = await run([], "fail");
  assert(res.notes.includes("Your saved foods could not be read; library options only."));
  assert(res.notes.some((x: string) => x.startsWith("No foods matched")));
});

Deno.test("ownNameAllowed: Egg Plant Curry (an eggplant dish) is held back for veg and vegan, the stated limit", () => {
  assertEquals(ownNameAllowed("Egg Plant Curry", "veg"), false);
  assertEquals(ownNameAllowed("Egg Plant Curry", "vegan"), false);
  assertEquals(ownNameAllowed("Egg Plant Curry", "eggetarian"), true);
});

Deno.test("suggestMeal.ts reads no saved-food table of its own (only through the shared read)", async () => {
  const src = await Deno.readTextFile(new URL("../nutrition/suggestMeal.ts", import.meta.url));
  const code = src.split("\n").filter((l) => !l.trim().startsWith("//") && !l.trim().startsWith("*")).join("\n");
  assertEquals(code.includes("user_custom_foods"), false);
  assert(code.includes("loadSavedFoodRows("));
});


// ---------- OI-650 (docs/plans/coach-one-rule-batch5.md, PR 2) ----------

const strong5 = () => [1, 2, 3, 4, 5].map((i) => lib(`Strong ${i}`, 60 + i));
const count = (xs: string[], x: string) => xs.filter((y) => y === x).length;

Deno.test("OI-650 A: cuisine indian offers an own food; one note says it has no cuisine tag, first among the own notes", async () => {
  // Keto: the one strategy with a per-food carbs cap since OI-599 (Low carb has none), so the
  // carbs-unknown note still appears; the shake's 4 g per serving is under the 6 g cap.
  const { res } = await run([lib("Dal", 20)], [own("Amul Shake", { carbs_per_100g: 2 }), own("Mystery Mix", { carbs_per_100g: null })], {
    args: { cuisine: "indian" },
    strategy: "keto",
  });
  assert(names(res).includes("Amul Shake"), JSON.stringify(names(res)));
  assertEquals(count(res.notes, OWN_ANY_CUISINE_NOTE), 1);
  assertEquals(res.notes.includes(OWN_CUISINE_NOTE), false);
  // order: the cuisine note before the carbs-unknown note (the old note's place)
  assert(res.notes.indexOf(OWN_ANY_CUISINE_NOTE) < res.notes.indexOf(ownCarbsUnknownNote(1)), JSON.stringify(res.notes));
  assertEquals(res.notes.indexOf(OWN_ANY_CUISINE_NOTE) + 1, res.notes.indexOf(ownCarbsUnknownNote(1)));
});

Deno.test("OI-650 A: no cuisine note when no own food survives the filters, when none is saved, or without cuisine indian", async () => {
  const filtered = await run([lib("Dal", 20)], [own("Chicken Roll")], { args: { cuisine: "indian" }, diet: "veg" });
  assertEquals(filtered.res.notes.includes(OWN_ANY_CUISINE_NOTE), false);
  assertEquals(filtered.res.notes.includes(OWN_CUISINE_NOTE), false);
  const none = await run([lib("Dal", 20)], [], { args: { cuisine: "indian" } });
  assertEquals(none.res.notes.includes(OWN_ANY_CUISINE_NOTE), false);
  for (const args of [{}, { cuisine: "any" }, { cuisine: "western" }]) {
    const { res } = await run([lib("Dal", 20)], [own("Amul Shake")], { args });
    assert(names(res).includes("Amul Shake"));
    assertEquals(res.notes.includes(OWN_ANY_CUISINE_NOTE), false, JSON.stringify(args));
  }
});

Deno.test("OI-650 C: the fifth place goes to the best own food when five library rows outrank it; one slot note, in its place", async () => {
  const foods = [...strong5(), lib("Strong 0", 59)];
  const { res } = await run(foods, [own("Weak Shake", { protein_per_100g: 1 }), own("Better Shake", { protein_per_100g: 4 })], {
    args: { remainingProteinG: 200 },
  });
  assertEquals(names(res), ["Strong 5", "Strong 4", "Strong 3", "Strong 2", "Better Shake"]);
  assertEquals(res.top_picks[4].own, true);
  assertEquals(count(res.notes, OWN_SLOT_NOTE), 1);
  assert(res.notes.includes(OWN_PICK_NOTE));
  assertEquals(res.total_candidates_searched, 8);
  // order: protein note, slot note, food-type note
  const protein = res.notes.findIndex((x: string) => x.startsWith("No options reach"));
  const type = res.notes.findIndex((x: string) => x.startsWith("Filtered for food type"));
  assert(protein >= 0 && type >= 0, JSON.stringify(res.notes));
  assertEquals(res.notes.indexOf(OWN_SLOT_NOTE), protein + 1);
  assertEquals(type, protein + 2);
});

Deno.test("OI-650 C: an own food already in the five (at place five exactly) is not moved, not doubled, and adds no slot note", async () => {
  // four stronger library rows, the own food fifth, weaker library rows after it
  const foods = [lib("S1", 64), lib("S2", 63), lib("S3", 62), lib("S4", 61), lib("W1", 2), lib("W2", 1)];
  const { res } = await run(foods, [own("Mid Shake", { protein_per_100g: 15 })]); // 30 g in 200 kcal: density 15 > W rows
  assertEquals(names(res), ["S1", "S2", "S3", "S4", "Mid Shake"]);
  assertEquals(res.notes.includes(OWN_SLOT_NOTE), false);
  assertEquals(res.top_picks.filter((p: any) => p.own === true).length, 1);
  // ranked first: still once, no slot note
  const top = await run(strong5(), [own("Top Shake", { protein_per_100g: 60 })]);
  assertEquals(names(top.res)[0], "Top Shake");
  assertEquals(top.res.top_picks.length, 5);
  assertEquals(top.res.notes.includes(OWN_SLOT_NOTE), false);
});

Deno.test("OI-650 C: five candidates or fewer change nothing; no saved food changes nothing", async () => {
  const few = await run([lib("A", 30), lib("B", 25)], [own("Weak Shake", { protein_per_100g: 1 })]);
  assertEquals(names(few.res), ["A", "B", "Weak Shake"]);
  assertEquals(few.res.notes.includes(OWN_SLOT_NOTE), false);
  const six = [...strong5(), lib("Strong 0", 59)];
  const a = await run(six, []);
  const b = await run(six, [], { env: REACH_OFF });
  assertEquals(a.res, b.res);
  assertEquals(names(a.res).length, 5);
});

Deno.test("OI-650 C: an own food with unknown protein can take the place (marked unknown); one with unknown carbs under a cap never does", async () => {
  const unknown = await run(strong5(), [own("Mystery Mix", { protein_per_100g: null })]);
  assertEquals(names(unknown.res)[4], "Mystery Mix");
  assertEquals(unknown.res.top_picks[4].unknown, ["protein"]);
  assert(unknown.res.notes.includes(OWN_SLOT_NOTE));
  const capped = await run(strong5().map((f) => ({ ...f, carbs_std: 3 })), [own("No Carb Info", { carbs_per_100g: null })], { strategy: "keto" });
  assertEquals(names(capped.res).includes("No Carb Info"), false);
  assertEquals(capped.res.notes.includes(OWN_SLOT_NOTE), false);
  assertEquals(capped.res.top_picks.length, 5);
});

Deno.test("OI-650 C: with a protein target the 'no option reaches' note reads the FINAL five", async () => {
  // exactly five hits and a non-hit own food: the placed own food takes the fifth hit's place, four hits remain, no note
  const hits = await run(strong5(), [own("Weak Shake", { protein_per_100g: 1 })], { args: { remainingProteinG: 61 } });
  assertEquals(names(hits.res)[4], "Weak Shake");
  assertEquals(hits.res.notes.some((x: string) => x.startsWith("No options reach")), false);
  // the own food is the ONLY hit and ranks first: no slot note, no protein note
  const onlyHit = await run(strong5(), [own("Big Shake", { protein_per_100g: 40 })], { args: { remainingProteinG: 70 } });
  assertEquals(names(onlyHit.res)[0], "Big Shake");
  assertEquals(onlyHit.res.notes.some((x: string) => x.startsWith("No options reach")), false);
  assertEquals(onlyHit.res.notes.includes(OWN_SLOT_NOTE), false);
});

Deno.test("OI-650 switch on: every recorded request answers as it did before the change, byte for byte", async () => {
  const gold = JSON.parse(await Deno.readTextFile(new URL("../../testdata/suggest_meal_pre_oi650.json", import.meta.url)));
  assert(gold.cases.length >= 27);
  let differsWhenOn = 0;
  for (const c of gold.cases) {
    // The golden predates OI-599 too (it holds Low carb answers with the 25 g cap), so the recorded
    // answer needs BOTH switches.
    const off = await run(gold.foods, c.saved, {
      diet: c.diet,
      strategy: c.strategy,
      args: c.args,
      env: { ...REACH_OFF, DISABLE_SUGGESTMEAL_APP_DIET_FILTER: "true" },
    });
    assertEquals(off.res, c.answer, c.name);
    const on = await run(gold.foods, c.saved, { diet: c.diet, strategy: c.strategy, args: c.args });
    if (JSON.stringify(on.res) !== JSON.stringify(c.answer)) differsWhenOn++;
    // without a saved food the OI-650 rule changes nothing; OI-599 changes only a Low carb request
    // and a vegan on Keto (no per-food cap any more)
    const capChanged = c.strategy === "low_carb" || (c.strategy === "keto" && c.diet === "vegan");
    if (c.saved.length === 0 && !capChanged) assertEquals(on.res, c.answer, `${c.name} (default)`);
  }
  // the golden is not vacuous: the default path differs from it on several requests
  assert(differsWhenOn >= 5, `only ${differsWhenOn} recorded requests differ under the new rule`);
});

Deno.test("OI-650: the switch is exactly the string true", () => {
  for (const [v, want] of [["true", true], ["TRUE", false], ["1", false], ["", false]] as const) {
    Deno.env.set("DISABLE_SUGGESTMEAL_OWN_FOOD_REACH", v);
    try {
      assertEquals(suggestMealOwnFoodReachOff(), want, v);
    } finally {
      Deno.env.delete("DISABLE_SUGGESTMEAL_OWN_FOOD_REACH");
    }
  }
  assertEquals(suggestMealOwnFoodReachOff(), false);
});
