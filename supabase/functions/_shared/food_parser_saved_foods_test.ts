// Programme step 7 (docs/plans/saved-food-values.md): the coach's meal parse with the user's saved foods.
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/food_parser_saved_foods_test.ts

import {
  assert,
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");

const { applySavedFoods, parseFoodText } = await import("./food_parser.ts");
const { installFakeFetch, okText } = await import("./gemini_fake_fetch.ts");
const { selectSavedFoodCandidates, loadSavedFoodCandidates } = await import("./saved_foods.ts");
const { buildLogMealIntent, logMealByTextTool } = await import("./tools/nutrition/logMealByText.ts");
import type { ParsedMeal } from "./food_parser.ts";
import type { SavedFoodCandidate } from "./saved_foods.ts";

const here = new URL(".", import.meta.url).pathname;
const golden = JSON.parse(await Deno.readTextFile(`${here}testdata/food_parser_prompt_pre_step7.json`));

const U = "user-1";
const shake = {
  id: "11111111-1111-4111-8111-111111111111",
  user_id: U,
  name: "Amul Shake",
  calories_per_100g: 60,
  protein_per_100g: 8,
  carbs_per_100g: 5,
  fat_per_100g: 1,
  fiber_per_100g: 0,
  standard_serving_g: 250,
  standard_serving_desc: "1 pack",
  weight_unit: "ml",
};
const cands = (): SavedFoodCandidate[] => selectSavedFoodCandidates([shake], U, "amul shake and dal");
const norm = (s: string) => s.replace(/<<<(BEGIN|END)_([A-Z_]+)_[0-9a-f]{12}>>>/g, "<<<$1_$2_NONCE>>>");

const MODEL_ANSWER = JSON.stringify({
  food_name: "Shake and dal",
  total_calories: 999,
  total_protein_g: 99,
  total_carbs_g: 99,
  total_fat_g: 99,
  serving_description: "1 shake + 1 katori dal",
  confidence: "high",
  items: [
    { name: "shake", quantity: "1 pack", calories: 111, protein_g: 5, carbs_g: 5, fat_g: 5, fiber_g: 0, saved_ref: "S1", amount: 1, amount_unit: "serving" },
    { name: "Dal", quantity: "1 katori", calories: 120, protein_g: 6, carbs_g: 15, fat_g: 3, fiber_g: 4, quantity_g: 2 },
  ],
});

async function parseWith(candidates: SavedFoodCandidate[], answer = MODEL_ANSWER) {
  const { calls, restore } = installFakeFetch([okText(answer)]);
  try {
    const parsed = await parseFoodText("amul shake and dal", candidates);
    return { parsed, body: calls[0].body };
  } finally {
    restore();
  }
}

Deno.test("no candidates: the request is the one before step 7, byte for byte (prompt, limit)", async () => {
  const { body } = await parseWith([], '{"food_name":"x","items":[]}');
  // the golden was captured for the description "dal chawal 2 katoris"
  const { calls, restore } = installFakeFetch([okText('{"food_name":"x","items":[]}')]);
  try {
    await parseFoodText("dal chawal 2 katoris");
    const b = calls[0].body;
    assertEquals(norm(b.systemInstruction.parts[0].text), golden.system_instruction);
    assertEquals(norm(b.contents[0].parts[0].text), golden.user_prompt);
    assertEquals(b.generationConfig.maxOutputTokens, golden.max_output_tokens);
  } finally {
    restore();
  }
  assertEquals(body.generationConfig.maxOutputTokens, 800);
});

Deno.test("with candidates: today's system prompt plus the saved-food block, and a larger output limit", async () => {
  const { body } = await parseWith(cands());
  const sys = norm(body.systemInstruction.parts[0].text);
  assert(sys.startsWith(golden.system_instruction.replace(/<<<(BEGIN|END)_MEAL_NONCE>>>/g, "<<<$1_MEAL_NONCE>>>").slice(0, 400)));
  assertStringIncludes(sys, "SAVED FOODS");
  assertStringIncludes(sys, "S1 | name:");
  assert(!sys.includes(shake.id), "the uuid never goes to the model");
  assertEquals(body.generationConfig.maxOutputTokens, 1200);
});

Deno.test("a resolved item takes the saved values and the totals are recomputed from the final items", async () => {
  const { parsed } = await parseWith(cands());
  const [a, b] = parsed.items;
  assertEquals(a.name, "Amul Shake");
  assertEquals(a.quantity, "250 ml");
  assertEquals(a.quantity_g, 250);
  assertEquals(a.calories, 150);
  assertEquals(a.protein_g, 20);
  assertEquals(a.saved_food_id, shake.id);
  // the model's own item stays the model's, and a stray quantity_g is removed
  assertEquals(b.calories, 120);
  assertEquals("quantity_g" in b, false);
  assertEquals("saved_food_id" in b, false);
  // totals: the model said 999 / 99 / 99 / 99, the items say otherwise
  assertEquals(parsed.total_calories, 270);
  assertEquals(parsed.total_protein_g, 26);
  assertEquals(parsed.total_carbs_g, 28);
  assertEquals(parsed.total_fat_g, 6);
});

Deno.test("nothing resolved: the model's totals stay (an unresolved meal is today's meal)", async () => {
  const answer = JSON.stringify({
    food_name: "Dal", total_calories: 321, total_protein_g: 12, total_carbs_g: 30, total_fat_g: 8,
    items: [{ name: "Dal", quantity: "1 katori", calories: 120, protein_g: 6, carbs_g: 15, fat_g: 3, fiber_g: 4, saved_ref: "S7", amount: 1, amount_unit: "g" }],
  });
  const { parsed } = await parseWith(cands(), answer);
  assertEquals(parsed.total_calories, 321);
  assertEquals("saved_ref" in parsed.items[0], false);
});

Deno.test("applySavedFoods: no candidates is the same object; a bad meal is returned as given", () => {
  const meal = { food_name: "x", total_calories: 1, total_protein_g: 1, total_carbs_g: 1, total_fat_g: 1, serving_description: "s", confidence: "high", items: [] } as ParsedMeal;
  assert(applySavedFoods(meal, []) === meal);
  // deno-lint-ignore no-explicit-any
  assert(applySavedFoods(null as any, cands()) === null);
});

// ---------- buildLogMealIntent ----------

const meal = (over: Partial<ParsedMeal> = {}): ParsedMeal => ({
  food_name: "Shake", total_calories: 150.4, total_protein_g: 20.2, total_carbs_g: 12.5, total_fat_g: 2.6,
  serving_description: "1 pack", confidence: "high", items: [], ...over,
});
const args = { description: "amul shake please" };

Deno.test("buildLogMealIntent: the candidates reach the parser and the payload keeps the items", async () => {
  let seen: SavedFoodCandidate[] | null = null;
  let seenText = "";
  const out = await buildLogMealIntent(args, { userId: U, sb: {} }, {
    loadCandidates: (_sb, _u, text) => { seenText = text; return Promise.resolve(cands()); },
    parse: (_d, c) => { seen = c; return Promise.resolve(meal({ items: [{ name: "Amul Shake", quantity: "250 ml", calories: 150, protein_g: 20, carbs_g: 12, fat_g: 2, fiber_g: 0, quantity_g: 250, saved_food_id: shake.id }] })); },
  });
  assertEquals(seen!.length, 1);
  assertEquals(seenText, "amul shake please");
  assertEquals(out.type, "log_meal_by_text");
  assertEquals(out.payload.total_calories, 150);
  assertEquals(out.payload.items[0].saved_food_id, shake.id);
  assertEquals(out.previewSummary, "Shake — 150 kcal");
});

Deno.test("buildLogMealIntent fails open: a throwing or hanging read is no candidates, the switch skips the read", async () => {
  let seen: SavedFoodCandidate[] | null = null;
  const parse = (_d: string, c: SavedFoodCandidate[]) => { seen = c; return Promise.resolve(meal()); };
  await buildLogMealIntent(args, { userId: U, sb: {} }, { loadCandidates: () => Promise.reject(new Error("boom")), parse });
  assertEquals(seen, []);
  // the real loader with no client and with a client that has no builder: no throw, no candidates
  seen = null;
  await buildLogMealIntent(args, { userId: U, sb: null }, { loadCandidates: loadSavedFoodCandidates, parse });
  assertEquals(seen, []);
  seen = null;
  await buildLogMealIntent(args, undefined, { loadCandidates: loadSavedFoodCandidates, parse });
  assertEquals(seen, []);
  seen = null;
  await buildLogMealIntent(args, { userId: U, sb: { from: () => ({}) } }, { loadCandidates: loadSavedFoodCandidates, parse });
  assertEquals(seen, []);
  // the switch
  Deno.env.set("DISABLE_SAVED_FOOD_LOOKUP", "true");
  try {
    let called = false;
    seen = null;
    await buildLogMealIntent(args, { userId: U, sb: {} }, {
      loadCandidates: () => { called = true; return Promise.resolve(cands()); },
      parse,
    });
    assertEquals(called, false);
    assertEquals(seen, []);
  } finally {
    Deno.env.delete("DISABLE_SAVED_FOOD_LOOKUP");
  }
});

Deno.test("the tool's intentBuilder runs the REAL loader and parser: the saved food reaches the prompt and the payload", async () => {
  const builder = {
    select() { return builder; },
    eq() { return builder; },
    order() { return builder; },
    limit() { return builder; },
    then(res: (v: unknown) => void) { res({ data: [shake], error: null }); },
  };
  const sb = { from: (_t: string) => builder };
  const answer = JSON.stringify({
    food_name: "Shake",
    total_calories: 999,
    total_protein_g: 99,
    total_carbs_g: 99,
    total_fat_g: 99,
    serving_description: "1 pack",
    confidence: "high",
    items: [{ name: "shake", quantity: "1 pack", calories: 111, protein_g: 5, carbs_g: 5, fat_g: 5, fiber_g: 0, saved_ref: "S1", amount: 1, amount_unit: "serving" }],
  });
  const { calls, restore } = installFakeFetch([okText(answer)]);
  try {
    // deno-lint-ignore no-explicit-any
    const out: any = await logMealByTextTool.intentBuilder!({ description: "amul shake please" } as never, { userId: U, sb } as never);
    assertStringIncludes(calls[0].body.systemInstruction.parts[0].text, "S1 | name:");
    assertEquals(calls[0].body.generationConfig.maxOutputTokens, 1200);
    assertEquals(out.payload.items[0].saved_food_id, shake.id);
    assertEquals(out.payload.total_calories, 150, "totals follow the resolved items");
    assertEquals(out.payload.total_protein_g, 20);
  } finally {
    restore();
  }
  // no ctx at all: today's request (800 tokens, no saved block) and the model's own numbers
  const second = installFakeFetch([okText(answer)]);
  try {
    // deno-lint-ignore no-explicit-any
    const out: any = await logMealByTextTool.intentBuilder!({ description: "amul shake please" } as never, undefined as never);
    assertEquals(second.calls[0].body.generationConfig.maxOutputTokens, 800);
    assert(!second.calls[0].body.systemInstruction.parts[0].text.includes("SAVED FOODS"));
    assertEquals("saved_food_id" in out.payload.items[0], false);
  } finally {
    second.restore();
  }
});

Deno.test("applySavedFoods with no candidates strips a key a model typed and leaves a clean meal as the same object", () => {
  const clean = { food_name: "x", total_calories: 1, total_protein_g: 1, total_carbs_g: 1, total_fat_g: 1, serving_description: "s", confidence: "high", items: [{ name: "Dal", quantity: "1", calories: 1, protein_g: 1, carbs_g: 1, fat_g: 1, fiber_g: 0 }] } as ParsedMeal;
  assert(applySavedFoods(clean, []) === clean);
  const forged = { ...clean, items: [{ ...clean.items[0], saved_food_id: "forged", quantity_g: 3, unknown: ["fat"] }] } as ParsedMeal;
  const out = applySavedFoods(forged, []);
  assertEquals("saved_food_id" in out.items[0], false);
  assertEquals("quantity_g" in out.items[0], false);
  assertEquals("unknown" in out.items[0], false);
  assertEquals(out.total_calories, 1, "nothing resolved keeps the model's totals");
});
