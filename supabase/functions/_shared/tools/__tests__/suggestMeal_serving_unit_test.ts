// Programme step 6e part 2b (OI-590, docs/plans/food-database-weight-unit.md): suggestMeal carries the
// unit of each pick's serving (serving_unit, from _shared/serving_unit.ts) and ONE note when a pick is ml.
// Own small fixture (not the shared FOODS) so a change to those rows cannot move these expectations.
// deno-lint-ignore-file no-explicit-any
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { fakeSb } from "./fake_sb.ts";
import { anyMlPick, ML_PICK_NOTE, suggestMealTool } from "../nutrition/suggestMeal.ts";

let n = 0;
/** A veg, vegan row of 300 kcal whose protein sets its rank (more protein = higher in the picks). */
function row(name: string, protein: number, unit?: unknown, extra: Record<string, unknown> = {}) {
  n++;
  const r: Record<string, unknown> = {
    id: `u${n}`,
    name,
    category: "x",
    calories_std: 300,
    protein_std: protein,
    carbs_std: 20,
    fat_std: 8,
    standard_serving_desc: "1 serving",
    standard_serving_g: 250,
    is_indian: true,
    is_veg: true,
    is_vegan: true,
    ...extra,
  };
  if (unit !== undefined) r.weight_unit = unit; // undefined = the key is absent
  return r;
}

const COLS_TOKEN = "weight_unit";

async function run(
  foods: unknown[],
  opts: { diet?: string; strategy?: string; legacy?: boolean; failProfile?: boolean; args?: Record<string, unknown> } = {},
) {
  const selects: string[] = [];
  const base = fakeSb({
    user_profile: [{ user_id: "u1", diet_preference: opts.diet ?? "veg", diet_strategy: opts.strategy ?? "balanced" }],
    food_database: foods,
  }, opts.failProfile ? { failTables: ["user_profile"] } : {}).sb;
  const sb: any = {
    from(t: string) {
      const b = base.from(t);
      const orig = b.select;
      b.select = (c?: string, o?: any) => {
        if (t === "food_database") selects.push(c ?? "");
        return orig(c, o);
      };
      return b;
    },
  };
  if (opts.legacy) Deno.env.set("DISABLE_SUGGESTMEAL_STORED_FOOD_TYPE", "true");
  try {
    const res: any = await suggestMealTool.handler!(
      { userId: "u1", isPro: true, sb, requestId: "r" } as any,
      { remainingKcal: 800, ...(opts.args ?? {}) } as any,
    );
    return { res, selects };
  } finally {
    Deno.env.delete("DISABLE_SUGGESTMEAL_STORED_FOOD_TYPE");
  }
}

const hasCol = (cols: string) => cols.split(",").map((s) => s.trim()).includes(COLS_TOKEN);
const unitOf = (res: any, name: string) => res.top_picks.find((p: any) => p.name === name)?.serving_unit;
const noteCount = (res: any) => res.notes.filter((x: string) => x === ML_PICK_NOTE).length;

// ---- the select names the column in every query site ----
Deno.test("6e part 2b: every food_database select names weight_unit (default, 500+250, strategy, legacy)", async () => {
  const foods = [row("Cola", 1, "ml"), row("Dal", 20, "g")];
  const cases: Array<[string, Parameters<typeof run>[1]]> = [
    ["default veg", {}],
    ["eggetarian (two queries)", { diet: "eggetarian" }],
    ["pescatarian (two queries)", { diet: "pescatarian" }],
    ["keto carb cap", { strategy: "keto" }],
    ["legacy", { legacy: true }],
  ];
  for (const [label, o] of cases) {
    const { selects } = await run(foods, o);
    assert(selects.length >= 1, `${label}: the food query ran`);
    for (const s of selects) assert(hasCol(s), `${label}: select "${s}" lacks weight_unit`);
  }
  assertEquals((await run(foods, { diet: "eggetarian" })).selects.length, 2);
});

// ---- the unit of a pick: ml only for the exact stored value, in both handlers ----
for (const legacy of [false, true]) {
  const which = legacy ? "legacy handler" : "default handler";

  Deno.test(`6e part 2b (${which}): an ml row is served as ml and the note appears once`, async () => {
    const { res } = await run([row("Cola", 5, "ml"), row("Dal", 20, "g")], { legacy });
    assertEquals(unitOf(res, "Cola"), "ml");
    assertEquals(unitOf(res, "Dal"), "g");
    assertEquals(noteCount(res), 1);
    assertEquals(res.top_picks.find((p: any) => p.name === "Cola").serving_g, 250);
  });

  Deno.test(`6e part 2b (${which}): g, null, absent and junk units are grams and add no note`, async () => {
    const foods = [
      row("A g", 20, "g"),
      row("B null", 19, null),
      row("C absent", 18),
      row("D upper", 17, "ML"),
      row("E padded", 16, " ml"),
    ];
    const { res } = await run(foods, { legacy });
    for (const name of ["A g", "B null", "C absent", "D upper", "E padded"]) assertEquals(unitOf(res, name), "g", name);
    assertEquals(noteCount(res), 0);
    assert(!anyMlPick(res.top_picks));
  });

  Deno.test(`6e part 2b (${which}): two ml picks among grams still give ONE note`, async () => {
    const { res } = await run([row("Cola", 5, "ml"), row("Milk", 8, "ml"), row("Dal", 20, "g")], { legacy });
    assertEquals(res.top_picks.filter((p: any) => p.serving_unit === "ml").length, 2);
    assertEquals(noteCount(res), 1);
  });

  Deno.test(`6e part 2b (${which}): no note for an ml row ranked below the top five`, async () => {
    const six = [20, 19, 18, 17, 16].map((p, i) => row(`Dish ${i}`, p, "g"));
    const { res } = await run([...six, row("Cola", 1, "ml")], { legacy });
    assertEquals(res.top_picks.length, 5);
    assert(!res.top_picks.some((p: any) => p.name === "Cola"));
    assertEquals(noteCount(res), 0);
  });

  Deno.test(`6e part 2b (${which}): no note for an ml row the caller excluded`, async () => {
    const { res } = await run([row("Cola", 5, "ml"), row("Dal", 20, "g")], {
      legacy,
      args: { excludeIngredients: ["cola"] },
    });
    assert(!res.top_picks.some((p: any) => p.name === "Cola"));
    assertEquals(noteCount(res), 0);
  });

  Deno.test(`6e part 2b (${which}): no note on an empty answer (the ml row is over the calorie budget)`, async () => {
    const { res } = await run([row("Cola", 5, "ml", { calories_std: 2000 })], { legacy });
    assertEquals(res.top_picks.length, 0);
    assertEquals(noteCount(res), 0);
  });
}

// B-pass seat A (P2): the note is pushed after the profile-dependent notes, never inside one of them.
Deno.test("6e part 2b (default handler): the note still appears when the stored profile cannot be read", async () => {
  const { res } = await run([row("Cola", 5, "ml"), row("Dal", 20, "g")], { failProfile: true });
  assert(res.notes.includes("Could not read the user's food type; showing vegan options, which suit every food type."), "precondition: the read failed");
  assertEquals(unitOf(res, "Cola"), "ml");
  assertEquals(noteCount(res), 1);
});

Deno.test("6e part 2b (default handler): the note appears with a meal type and a carb cap too (no other note gates it)", async () => {
  const { res } = await run([row("Cola", 5, "ml", { carbs_std: 2 })], { strategy: "keto", args: { mealType: "snack", cuisine: "indian" } });
  assertEquals(noteCount(res), 1);
});

Deno.test("6e part 2b: the note names the unit rule and the tool declaration is untouched", () => {
  assertEquals(
    ML_PICK_NOTE,
    "When a pick's serving_unit is ml, give its serving_g as millilitres (ml), never grams.",
  );
  // The declaration is pinned byte for byte by parity_text_rules_test.ts; the unit travels in the data.
  assert(!String(suggestMealTool.description).includes("serving_unit"));
});
