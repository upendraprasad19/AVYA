// OI-538 Landing 3d-iii: the parity text rules (DISABLE_COACH_PARITY_TEXT_RULES).
// ON = the texts name the snapshot keys the app really sends; OFF = every
// text byte for byte as before 3d-iii (goldens captured at db5ca20c by
// testdata/capture_pre_3d_iii_goldens.ts).

import {
  assert,
  assertEquals,
  assertNotEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { installFakeFetch, okText } from "./gemini_fake_fetch.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const manualMod = await import("./captain_manual.ts");
const {
  captainManual,
  CAPTAIN_MANUAL,
  CAPTAIN_MANUAL_LEGACY_FOOD,
  DIET_STRATEGY_MANUAL_PASSAGE,
  DIET_SUPPLEMENTS_MANUAL_PASSAGE,
  FOOD_TYPE_MANUAL_RULES_LEGACY,
  FOOD_TYPE_MANUAL_RULES_NEW,
  PARITY_MANUAL_NEW,
  PARITY_MANUAL_PAIRS,
  withParityManualOff,
} = manualMod;
const { antiFabricationRule } = await import("./ai_proxy_prompt_parts.ts");
const { applyParityDeclarations, parityPathNode, PARITY_TOOL_TEXTS } = await import(
  "./parity_declarations.ts"
);
const { PARITY_TOOL_OLD, isParityTextRulesDisabled } = await import("./parity_text_legacy.ts");
const { allTools } = await import("./tools/registry.ts");
const { applyWriteClaimDescriptions, MEAL_OLD_CARD, MEAL_NEW_CARD, MEAL_OLD_LOG, MEAL_NEW_LOG } = await import("./write_claim_prompt.ts");
const { toolToFunctionDeclaration } = await import("./tools/zodToGemini.ts");
const { runToolLoop } = await import("./tool-loop.ts");
import type { GeminiFunctionDeclaration, GeminiSchema } from "./tools/zodToGemini.ts";
import { withoutDefaultFieldDescription } from "./tools/__tests__/default_description_golden.ts";
import { withoutLogSetTimeFields } from "./tools/__tests__/log_set_time_fields_golden.ts";
import type { ToolContext } from "./tools/types.ts";

const golden = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/parity_texts_pre_3d_iii.json", import.meta.url)),
);
const SWITCHES = golden.switches as string[];
const FLAG = "DISABLE_COACH_PARITY_TEXT_RULES";
const ALL_CAPS = new Set(["swap_workout_days", "request_completion_tile"]);

function withEnv<T>(mask: string, parityOff: boolean, f: () => T): T {
  const names = [...SWITCHES, FLAG];
  const saved = names.map((n) => Deno.env.get(n));
  try {
    SWITCHES.forEach((n, i) => (mask[i] === "1" ? Deno.env.set(n, "true") : Deno.env.delete(n)));
    if (parityOff) Deno.env.set(FLAG, "true");
    else Deno.env.delete(FLAG);
    return f();
  } finally {
    names.forEach((n, i) => (saved[i] === undefined ? Deno.env.delete(n) : Deno.env.set(n, saved[i]!)));
  }
}

function count(hay: string, needle: string): number {
  return hay.split(needle).length - 1;
}

const MASKS = Object.keys(golden.manual);

// ── the manual ─────────────────────────────────────────────────────────────

Deno.test("manual OFF equals the pre-3d-iii golden in all 8 combinations of the older switches", () => {
  assertEquals(MASKS.length, 8);
  for (const m of MASKS) {
    assertEquals(withEnv(m, true, captainManual), golden.manual[m].text, `variant ${m}`);
  }
});

Deno.test("manual ON differs from OFF in every combination", () => {
  for (const m of MASKS) {
    assertNotEquals(withEnv(m, false, captainManual), golden.manual[m].text, `variant ${m}`);
  }
});

Deno.test("every pair's new text matches exactly once in every served ON variant, and its old text never does", () => {
  assertEquals(PARITY_MANUAL_PAIRS.length, 19); // 4b-ii-b: + rankLadder, rankQuestionsCeremony, rankAddress, promotionRouting, phaseExample, contractNotRank; 6d-iii: + unknownValues; OI-613: + adherenceSignal; + bodyFatEstimate; + freeTier.
  for (const m of MASKS) {
    const on = withEnv(m, false, captainManual);
    for (const p of PARITY_MANUAL_PAIRS) {
      assert(p.new.length > 0, `${p.key}: new is never empty`);
      assertEquals(count(on, p.new), 1, `${p.key} in variant ${m}`);
      if (p.old.length > 0) assertEquals(count(on, p.old), 0, `${p.key} old in variant ${m}`);
    }
  }
});

Deno.test("no pair lies inside a passage an older switch removes", () => {
  for (const p of PARITY_MANUAL_PAIRS) {
    assert(!DIET_STRATEGY_MANUAL_PASSAGE.includes(p.new), p.key);
    assert(!DIET_SUPPLEMENTS_MANUAL_PASSAGE.includes(p.new), p.key);
  }
});

Deno.test("the food-type copies: NEW[0] is the manual's own line, the legacy variant holds the edited LEGACY[0] and not NEW[0]", () => {
  assertEquals(count(CAPTAIN_MANUAL, FOOD_TYPE_MANUAL_RULES_NEW[0]), 1);
  assertEquals(count(CAPTAIN_MANUAL_LEGACY_FOOD, FOOD_TYPE_MANUAL_RULES_LEGACY[0]), 1);
  assertEquals(count(CAPTAIN_MANUAL_LEGACY_FOOD, FOOD_TYPE_MANUAL_RULES_NEW[0]), 0);
  for (const line of [FOOD_TYPE_MANUAL_RULES_NEW[0], FOOD_TYPE_MANUAL_RULES_LEGACY[0]]) {
    assertStringIncludes(line, "nutrition_trend_7d[].protein_g");
    assert(!line.includes("protein_avg"));
  }
});

Deno.test("withParityManualOff replaces every occurrence (split/join), so a doubled sentence cannot half-revert", () => {
  const p = PARITY_MANUAL_PAIRS.find((x) => x.key === "protein")!;
  const twice = `${p.new} and ${p.new}`;
  assertEquals(withParityManualOff(twice), `${p.old} and ${p.old}`);
});

Deno.test("price: ON names no figure and reads purchase_mode; voice is not a PRO unlock; OFF keeps the old price lines", () => {
  const on = withEnv("000", false, captainManual);
  assert(!on.includes("₹"), "no rupee figure in the ON manual");
  assertStringIncludes(on, "snapshot.subscription.purchase_mode");
  assertStringIncludes(on, "snapshot.subscription.list_price_inr.monthly");
  assertStringIncludes(on, '"none", or no purchase_mode in your data: name no price');
  assert(!on.includes("Voice notes to coach"));
  assertStringIncludes(on, '- Phrase (only when the PRICE rule above');
  const off = withEnv("000", true, captainManual);
  assertStringIncludes(off, "₹349/month or ₹2,999/year");
  assertStringIncludes(off, "- Voice notes to coach\n");
});

Deno.test("ON names the keys the app sends, never the old ones", () => {
  const on = withEnv("000", false, captainManual);
  for (const gone of ["snapshot.usage", "protein_avg", "calories_consumed_today", "protein_today", "(cadence, weight_trend,"]) {
    assert(!on.includes(gone), gone);
  }
  for (const key of ["today_nutrition", "calories_logged", "targets_are_default", "weekly_sessions[].exercises[].name", "personal_records[]", "progress.week_label", "streak_freezes_max", "saved_templates[].days_count", "latest_weight"]) {
    assertStringIncludes(on, key);
  }
});

// ── the anti-fabrication rule ──────────────────────────────────────────────

// B-pass seats A and C: the ON texts are pinned whole. A meaning change that
// keeps every path valid ("lists today's whole plan", the price labels
// swapped, "coach_notices" dropped) reddens here; the golden is re-captured
// only after a reviewed wording change (testdata/capture_on_3d_iii_golden.ts).
const goldenOn = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/parity_texts_on_3d_iii.json", import.meta.url)),
);

Deno.test("the ON texts equal the reviewed ON golden (manual pieces, anti-fabrication rule, tool texts)", () => {
  assertEquals({ ...PARITY_MANUAL_NEW }, goldenOn.manual_new);
  assertEquals(antiFabricationRule(true), goldenOn.anti_fabrication_on);
  assertEquals(
    Object.fromEntries(PARITY_TOOL_TEXTS.map((r) => [r.id, r.new])),
    goldenOn.tool_texts,
  );
});

Deno.test("antiFabricationRule(false) equals the pre-3d-iii literal byte for byte", () => {
  assertEquals(antiFabricationRule(false), golden.anti_fabrication.text);
});

Deno.test("antiFabricationRule(true) names keys the app sends; recent_logs is gone", () => {
  const on = antiFabricationRule(true);
  assert(!on.includes("recent_logs"));
  for (const k of ['"today_workout"', '"yesterday_workout"', '"this_week_workouts"', '"nutrition_trend_7d"', '"meals_today"']) {
    assertStringIncludes(on, k);
  }
  assertStringIncludes(on, "Do NOT invent statistics");
});

// ── the tool texts ─────────────────────────────────────────────────────────

function declsFor(wc: boolean, mi: boolean): GeminiFunctionDeclaration[] {
  return applyWriteClaimDescriptions(allTools(true, ALL_CAPS), wc, { mealItems: mi })
    .map(toolToFunctionDeclaration);
}
const STATES: Array<[boolean, boolean]> = [[true, false], [true, true], [false, false], [false, true]];

Deno.test("declarations OFF equal the pre-3d-iii golden byte for byte (both write-claim states, meal items both)", () => {
  for (const [wc, mi] of STATES) {
    // Landing 4c: the converter now keeps getNutritionHistory.aggregation's text (a `.describe()` after `.default()`);
    // every other byte still equals the golden (default_description_golden.ts).
    // OI-693: logSet's two new optional fields and its optional reps are a shape the switch does not
    // map back; the comparison takes exactly them off (log_set_time_fields_golden.ts).
    assertEquals(
      withoutLogSetTimeFields(withoutDefaultFieldDescription(applyParityDeclarations(declsFor(wc, mi), false))),
      golden.declarations[`write_claim_${wc}_meal_items_${mi}`],
      `write_claim ${wc} meal_items ${mi}`,
    );
  }
});

function shape(s: unknown): unknown {
  if (Array.isArray(s)) return s.map(shape);
  if (s && typeof s === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(s)) if (k !== "description") out[k] = shape(v);
    return out;
  }
  return s;
}

Deno.test("declarations ON are structurally identical to the golden: only description strings differ", () => {
  for (const [wc, mi] of STATES) {
    const key = `write_claim_${wc}_meal_items_${mi}`;
    const on = applyParityDeclarations(declsFor(wc, mi), true);
    assertEquals(shape(withoutLogSetTimeFields(on)), shape(golden.declarations[key]), key);
    assertNotEquals(on, golden.declarations[key], key);
  }
});

Deno.test("ON is the identity; OFF works on a copy (the input is not changed)", () => {
  const d = declsFor(true, false);
  assert(applyParityDeclarations(d, true) === d);
  const before = structuredClone(d);
  applyParityDeclarations(d, false);
  assertEquals(d, before);
});

function textAt(d: GeminiFunctionDeclaration, path: string): string {
  if (path === "description") return d.description;
  const node: GeminiSchema | null = parityPathNode(d, path);
  return node?.description ?? "";
}

Deno.test("every tool-text entry matches exactly once under ON and its old text exactly once under OFF", () => {
  // OI-538 Landing 3d-v: + createCustomTemplate.askOnce. Landing 4c: + getNutritionHistory.completeDays / .aggregation, getProgressSummary.completeDays. Landing 4b-ii-b: + getPromotionStatus.description / .scenarioCadence. Landing 4e-ii-b: + getProgressSummary.adherence. OI-600: + modifyWorkoutForInjury.severity. OI-601: + logMealByText.suggestMeal. OI-604: + createCustomExercise.name.
  // OI-403: + modifyWorkoutForInjury.description.
  // OI-767: + modifyWorkoutForInjury.whenNot.
  // Web check O9: + createCustomTemplate.name.
  assertEquals(PARITY_TOOL_TEXTS.length, 32);
  assertEquals(Object.keys(PARITY_TOOL_OLD).sort(), PARITY_TOOL_TEXTS.map((r) => r.id).sort());
  for (const [wc, mi] of STATES) {
    const on = declsFor(wc, mi);
    const off = applyParityDeclarations(on, false);
    for (const r of PARITY_TOOL_TEXTS) {
      const dOn = on.find((d) => d.name === r.tool);
      const dOff = off.find((d) => d.name === r.tool);
      assert(dOn && dOff, `${r.tool} is offered`);
      assertEquals(count(textAt(dOn, r.path), r.new), 1, `${r.id} ON`);
      assertEquals(count(textAt(dOff, r.path), PARITY_TOOL_OLD[r.id]), 1, `${r.id} OFF`);
      assertEquals(count(textAt(dOff, r.path), r.new), 0, `${r.id} OFF has no ON text`);
    }
  }
});

Deno.test("no entry touches a span applyWriteClaimDescriptions rewrites (OI-601: one logMealByText entry, on another clause)", () => {
  const spans = [MEAL_OLD_CARD, MEAL_NEW_CARD, MEAL_OLD_LOG, MEAL_NEW_LOG];
  for (const r of PARITY_TOOL_TEXTS) {
    assert(r.tool !== "scheduleTemplate", r.id);
    if (r.tool !== "logMealByText") continue;
    assertEquals(r.id, "logMealByText.suggestMeal");
    for (const text of [r.new, PARITY_TOOL_OLD[r.id]]) {
      for (const span of spans) {
        assert(!text.includes(span) && !span.includes(text), `${r.id} overlaps a write-claim span`);
      }
    }
  }
  // The write-claim layer still finds its own sentences in the new base text.
  const wcOn = declsFor(true, false).find((d) => d.name === "logMealByText")!.description;
  assertStringIncludes(wcOn, MEAL_NEW_CARD);
  assertStringIncludes(wcOn, MEAL_NEW_LOG);
});

// OI-601: what the coach is served with every rule on (the order of tool-loop.ts: write-claim
// descriptions, the converter, then the parity texts). No description of any tool, or of any of its
// fields, may describe a timer card or a tool that is "coming later". The one tool that did is
// supabase/functions/_shared/tools/nutrition/logMealByText.ts.
function allDescriptions(s: unknown, out: string[] = []): string[] {
  if (Array.isArray(s)) for (const v of s) allDescriptions(v, out);
  else if (s && typeof s === "object") {
    for (const [k, v] of Object.entries(s)) {
      if (k === "description" && typeof v === "string") out.push(v);
      else allDescriptions(v, out);
    }
  }
  return out;
}

// The registry row of this rule (docs/architecture/coach-one-rule.md) names this file.
const MEAL_TOOL_FILE = "supabase/functions/_shared/tools/nutrition/logMealByText.ts";
const STALE_TOOL_PHRASES = ["auto-confirm", "5-second", "5 seconds", "coming later", "Phase C", "Phase D"];

Deno.test("OI-601: no served tool text describes a timer card or a tool that is coming later", async () => {
  let seen = 0;
  for (const mi of [true, false]) {
    for (const isPro of [true, false]) {
      const served = applyParityDeclarations(
        applyWriteClaimDescriptions(allTools(isPro, ALL_CAPS), true, { mealItems: mi }).map(toolToFunctionDeclaration),
        true,
      );
      assert(served.some((d) => d.name === "logMealByText"));
      for (const d of served) {
        for (const text of allDescriptions(d)) {
          seen++;
          for (const p of STALE_TOOL_PHRASES) assert(!text.includes(p), `${d.name}: "${p}" in "${text.slice(0, 80)}"`);
        }
      }
    }
  }
  assert(seen > 100, `only ${seen} descriptions read`);
  const meal = declsFor(true, true).find((d) => d.name === "logMealByText")!.description;
  assertStringIncludes(meal, "(the suggestMeal tool answers that, when it is offered)");
  const base = await Deno.readTextFile(new URL("../../../" + MEAL_TOOL_FILE, import.meta.url));
  assertEquals(count(base, "(the suggestMeal tool answers that, when it is offered)"), 1);
  assert(!base.includes("coming later"));
});

// The registry row of this rule (docs/architecture/coach-one-rule.md) names this file.
const INJURY_TOOL_FILE = "supabase/functions/_shared/tools/workout/modifyWorkoutForInjury.ts";

Deno.test("OI-403: the injury tool says what the app swaps: the loaded body part and the exercises marked unsafe", async () => {
  const says = "swaps exercises that load the affected body part, and those marked unsafe for that injury, for safe substitutes";
  assertStringIncludes(declsFor(true, true).find((d) => d.name === "modifyWorkoutForInjury")!.description, says);
  const base = await Deno.readTextFile(new URL("../../../" + INJURY_TOOL_FILE, import.meta.url));
  assertEquals(count(base, says), 1);
});

Deno.test("OI-767: the injury tool is for an injury they have, not for one to forget or one that is over", () => {
  const d = declsFor(true, true).find((d) => d.name === "modifyWorkoutForInjury")!.description;
  // Right after the sentence that says when to use it, so that the two are read together.
  assertStringIncludes(d, "Use when the user mentions an injury, pain, or limitation (e.g. 'tweaked my shoulder', 'knee acting up', 'pulled my hamstring'). NOT when they only ask you to forget an injury or a pain, or say that it is over. The system swaps");
});

// The free lists gained getExerciseHistory in OI-538 Landing 4e-iii (founder decision 1: exercise history is free).
// A tier change, not a text change: the golden's `offered` lists were edited by hand, `captured_at_base` kept.
Deno.test("the offered tool lists are the golden's (free gains getExerciseHistory, 4e-iii)", () => {
  for (const isPro of [true, false]) {
    for (const [name, caps] of [["all", ALL_CAPS], ["none", new Set<string>()]] as const) {
      assertEquals(
        allTools(isPro, caps).map((t) => t.name),
        golden.offered[`pro_${isPro}_caps_${name}`],
      );
    }
  }
});

function ctx(isPro = true): ToolContext {
  // deno-lint-ignore no-explicit-any
  return { userId: "u", isPro, sb: null as any, requestId: "r" };
}

async function sentDeclarations(
  parityTextRules: boolean | undefined,
  other: { writeClaimRule?: boolean; mealItemsRule?: boolean; isPro?: boolean } = {},
) {
  const { calls, restore } = installFakeFetch([okText("ok")]);
  try {
    await runToolLoop({
      systemPrompt: "you are The Captain",
      userMessage: "hi",
      ctx: ctx(other.isPro ?? true),
      capabilities: ALL_CAPS,
      model: "gemini-3.1-flash-lite",
      ...(parityTextRules === undefined ? {} : { parityTextRules }),
      ...(other.writeClaimRule === undefined ? {} : { writeClaimRule: other.writeClaimRule }),
      ...(other.mealItemsRule === undefined ? {} : { mealItemsRule: other.mealItemsRule }),
    });
    // deno-lint-ignore no-explicit-any
    return (calls[0].body as any).tools[0].functionDeclarations as GeminiFunctionDeclaration[];
  } finally {
    restore();
  }
}

Deno.test("runToolLoop: parityTextRules false sends the golden declarations; true and undefined send the ON texts", async () => {
  const golden0 = golden.declarations["write_claim_true_meal_items_false"];
  assertEquals(withoutLogSetTimeFields(withoutDefaultFieldDescription(await sentDeclarations(false))), golden0);
  const on = await sentDeclarations(true);
  assertEquals(on, declsFor(true, false));
  assertNotEquals(on, golden0);
  assertEquals(await sentDeclarations(undefined), on);
});

// B-pass seat A (A3): the switch reaches the loop's declarations alone, not
// coupled to the write-claim / meal-items switches, and for a free user too.
Deno.test("runToolLoop: parityTextRules false is the golden with write-claim OFF and meal items ON, and for a free user", async () => {
  assertEquals(
    withoutLogSetTimeFields(
      withoutDefaultFieldDescription(await sentDeclarations(false, { writeClaimRule: false, mealItemsRule: true })),
    ),
    golden.declarations["write_claim_false_meal_items_true"],
  );
  const offered = new Set<string>(golden.offered["pro_false_caps_all"]);
  const free = withoutLogSetTimeFields(
    withoutDefaultFieldDescription(
      await sentDeclarations(false, { isPro: false }),
      offered.has("getNutritionHistory") ? 1 : 0,
    ),
    offered.has("logSet") ? 1 : 0,
  );
  assertEquals(
    free,
    (golden.declarations["write_claim_true_meal_items_false"] as GeminiFunctionDeclaration[])
      .filter((d) => offered.has(d.name)),
  );
  assertNotEquals(await sentDeclarations(true, { isPro: false }), free);
});

// ── the switch and its importers ───────────────────────────────────────────

Deno.test("the switch is exactly \"true\"", () => {
  const saved = Deno.env.get(FLAG);
  try {
    for (const [v, off] of [["true", true], ["TRUE", false], ["1", false], ["", false]] as const) {
      Deno.env.set(FLAG, v);
      assertEquals(isParityTextRulesDisabled(), off, v);
    }
    Deno.env.delete(FLAG);
    assertEquals(isParityTextRulesDisabled(), false);
  } finally {
    if (saved === undefined) Deno.env.delete(FLAG);
    else Deno.env.set(FLAG, saved);
  }
});

Deno.test("parity_text_legacy.ts (the OFF strings) is imported only by the modules that serve OFF", async () => {
  const root = new URL("../", import.meta.url);
  const importers: string[] = [];
  async function walk(dir: URL, rel: string) {
    for await (const e of Deno.readDir(dir)) {
      if (e.isDirectory) {
        if (e.name === "node_modules" || e.name === "testdata") continue;
        await walk(new URL(`${e.name}/`, dir), `${rel}${e.name}/`);
      } else if (e.name.endsWith(".ts") && !/(_test|\.test)\.ts$/.test(e.name) && !rel.includes("__tests__")) {
        const src = await Deno.readTextFile(new URL(e.name, dir));
        if (/from "[./]*(_shared\/)?parity_text_legacy\.ts"/.test(src)) importers.push(`${rel}${e.name}`);
      }
    }
  }
  await walk(root, "");
  assertEquals(importers.sort(), [
    "_shared/ai_proxy_prompt_parts.ts",
    "_shared/captain_manual.ts",
    "_shared/media_reply_lead.ts",
    "_shared/parity_declarations.ts",
    "ai-media-proxy/index.ts",
    "ai-proxy/index.ts",
  ]);
});

Deno.test("ai-proxy reads the switch once, logs it, and passes it to both sites", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  assertEquals(count(src, "isParityTextRulesDisabled()"), 1);
  assertEquals(count(src, "const parityTextOn = !isParityTextRulesDisabled();"), 1);
  assertEquals(count(src, "parity_text_rules=${parityTextOn}"), 1);
  assertEquals(count(src, "antiFabricationRule(parityTextOn)"), 1);
  // Two sites since OI-591: chatLeadParts (the app's water sizes in the ICBF block) and runToolLoop.
  assertEquals(count(src, "parityTextRules: parityTextOn,"), 2);
  assertEquals(count(src, "mealItems: mealOn,\n      parityTextRules: parityTextOn,\n    });"), 1);
});

// OI-693: the golden exception removes exactly logSet's two new fields and its optional reps, and
// cannot hide anything else.
Deno.test("withoutLogSetTimeFields throws when a field it removes is absent, when reps is not optional, and on a wrong count", () => {
  const decls = declsFor(true, false);
  const logSet = () => structuredClone(decls).find((d) => d.name === "logSet")!;
  assertEquals(withoutLogSetTimeFields(decls).find((d) => d.name === "logSet")!.parameters!.required, ["exerciseId", "weightKg", "reps", "sets"]);
  for (const f of ["durationSeconds", "distanceKm"]) {
    const d = logSet();
    delete d.parameters!.properties![f];
    let threw = false;
    try { withoutLogSetTimeFields([d]); } catch { threw = true; }
    assertEquals(threw, true, f);
  }
  const fixed = logSet();
  // deno-lint-ignore no-explicit-any
  delete (fixed.parameters!.properties!.reps as any).nullable;
  let threw = false;
  try { withoutLogSetTimeFields([fixed]); } catch { threw = true; }
  assertEquals(threw, true, "reps not optional");
  const required = logSet();
  required.parameters!.required!.push("reps");
  threw = false;
  try { withoutLogSetTimeFields([required]); } catch { threw = true; }
  assertEquals(threw, true, "reps already required");
  threw = false;
  try { withoutLogSetTimeFields(decls, 0); } catch { threw = true; }
  assertEquals(threw, true, "count");
});
