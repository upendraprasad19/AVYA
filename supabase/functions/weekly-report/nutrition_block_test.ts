// OI-538 Landing 4c: the weekly report's nutrition part (founder decision 3: on-target days over complete days).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { weeklyNutritionBlock, weeklyNutritionReadsOf } from "./nutrition_block.ts";

const WEEK = ["2026-11-26", "2026-11-27", "2026-11-28", "2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02"];
const TODAY = "2026-12-02";

let seq = 0;
/** One cloud nutrition_logs row (new shape: one entry) for a day and slot. */
function meal(date: string, mealType: string, calories: number, protein: number) {
  seq++;
  return {
    id: `r${seq}`,
    date,
    rev: 1,
    meal_type: mealType,
    entries: [{ id: `e${seq}`, t: { calories, protein, carbs: 100, fat: 40, fiber: 5 } }],
  };
}

const T2000 = [{ from: "2026-11-01", calories: 2000, protein: 150, carbs: 200, fat: 60 }];

Deno.test("decision 3: on-target over complete days; partial days, today and protein misses judged as the app does", () => {
  const rows = [
    meal("2026-11-26", "lunch", 2000, 150), // on target
    meal("2026-11-27", "lunch", 2100, 120), // calories in band, protein 80 % -> low protein (judged, not on target)
    meal("2026-11-28", "lunch", 400, 30), // partial (< 25 % of 2000): not complete, not judged
    meal("2026-11-29", "lunch", 2300, 150), // over
    meal("2026-12-01", "breakfast", 900, 70),
    meal("2026-12-01", "dinner", 1000, 70), // 1900 / 140: on target
    meal(TODAY, "lunch", 2000, 150), // today: never judged
  ];
  const b = weeklyNutritionBlock({ nutritionRows: rows, targetHistory: T2000, profileFailed: false }, WEEK, TODAY);
  assertEquals(b.daysLogged, 6);
  assertEquals(b.completeDays, 4);
  assertEquals(b.compliance, { onTarget: 2, judged: 4 });
  assertEquals(b.compliancePercent, 50);
  assertEquals(b.avgCalories, Math.round((2000 + 2100 + 2300 + 1900) / 4));
  assertEquals(b.avgProtein, Math.round((150 + 120 + 150 + 140) / 4));
  assertEquals([b.calorieTarget, b.proteinTarget, b.targetState], [2000, 150, "set"]);
  assertEquals([b.calorieTargetText, b.proteinTargetText], ["2000 kcal", "150g"]);
  assert(b.weekSection.includes("- Nutrition on target: 2 of 4 judged days"));
  assert(b.weekSection.includes("- Compliance rate: 50%"));
  assert(b.weekSection.includes("- Complete days of eating: 4"));
  assert(b.weekSection.includes("  2026-11-28: 400 kcal, 30g protein, 100g carbs, 40g fat (partial day, not judged)"));
  assert(b.weekSection.includes(`  ${TODAY}: 2000 kcal, 150g protein, 100g carbs, 40g fat (today, still in progress, not judged)`));
  assert(b.weekSection.includes("(calories on target, protein under 90 % of target)"));
  assertEquals(b.weekSection.includes("2026-11-30:"), false, "a day with no meal is not listed");
});

Deno.test("a mid-week target change judges each day against its own target; the report quotes today's", () => {
  const targets = [
    { from: "2026-11-01", calories: 2500, protein: 120, carbs: 250, fat: 80 },
    { from: "2026-11-29", calories: 1800, protein: 140, carbs: 150, fat: 60 },
  ];
  const rows = [
    meal("2026-11-27", "lunch", 2500, 120), // on target against 2500
    meal("2026-11-30", "lunch", 2500, 140), // over against 1800
  ];
  const b = weeklyNutritionBlock({ nutritionRows: rows, targetHistory: targets, profileFailed: false }, WEEK, TODAY);
  assertEquals(b.compliance, { onTarget: 1, judged: 2 });
  assertEquals([b.calorieTarget, b.proteinTarget], [1800, 140]);
});

Deno.test("no target: complete days are averaged, nothing is judged, compliance is null (never 0)", () => {
  const rows = [meal("2026-11-27", "lunch", 1500, 90), meal("2026-11-28", "lunch", 250, 10)];
  for (const th of [null, [], "junk", [{ from: "2026-11-01", calories: 0, protein: 0, carbs: 0, fat: 0 }]]) {
    const b = weeklyNutritionBlock({ nutritionRows: rows, targetHistory: th, profileFailed: false }, WEEK, TODAY);
    assertEquals(b.targetState, "none");
    assertEquals([b.calorieTarget, b.proteinTarget], [null, null]);
    assertEquals([b.calorieTargetText, b.proteinTargetText], ["not set", "not set"]);
    assertEquals(b.compliance, null);
    assertEquals(b.compliancePercent, null);
    assertEquals(b.completeDays, 1); // 250 kcal is under the 300 kcal floor
    assertEquals(b.avgCalories, 1500);
    assert(b.weekSection.includes("- Nutrition on target: not judged (no calorie target set)."));
    assertEquals(b.weekSection.includes("Compliance rate"), false);
  }
});

Deno.test("targets but no complete day: not judged yet, averages none", () => {
  const b = weeklyNutritionBlock(
    { nutritionRows: [meal(TODAY, "lunch", 2000, 150)], targetHistory: T2000, profileFailed: false },
    WEEK,
    TODAY,
  );
  assertEquals(b.daysLogged, 1);
  assertEquals(b.completeDays, 0);
  assertEquals([b.avgCalories, b.compliance, b.compliancePercent], [null, null, null]);
  assert(b.weekSection.includes("- Averages: none yet (no complete day this week)"));
  assert(b.weekSection.includes("- Nutrition on target: not judged yet (no complete day with a target)."));
});

Deno.test("a failed nutrition read: everything null, the model is told not to comment", () => {
  const b = weeklyNutritionBlock({ nutritionRows: null, targetHistory: T2000, profileFailed: false }, WEEK, TODAY);
  assertEquals([b.daysLogged, b.completeDays, b.avgCalories, b.compliance, b.compliancePercent], [null, null, null, null, null]);
  assertEquals(b.calorieTarget, 2000, "the target is still known");
  assert(b.weekSection.includes("The food log could not be read this time."));
  assertEquals(b.weekSection.includes("Days logged"), false);
});

Deno.test("a failed profile read: targets unavailable, no day judged against a guess", () => {
  const rows = [meal("2026-11-27", "lunch", 2000, 150), meal("2026-11-28", "lunch", 400, 30)];
  const b = weeklyNutritionBlock({ nutritionRows: rows, targetHistory: T2000, profileFailed: true }, WEEK, TODAY);
  assertEquals(b.targetState, "unavailable");
  assertEquals([b.calorieTargetText, b.proteinTargetText], ["unavailable (could not be read)", "unavailable (could not be read)"]);
  assertEquals([b.completeDays, b.avgCalories, b.compliance, b.compliancePercent], [null, null, null, null]);
  assertEquals(b.daysLogged, 2);
  assert(b.weekSection.includes("unavailable (the nutrition targets could not be read)"));
  assert(b.weekSection.includes("  2026-11-28: 400 kcal, 30g protein, 100g carbs, 40g fat\n") ||
    b.weekSection.endsWith("  2026-11-28: 400 kcal, 30g protein, 100g carbs, 40g fat"));
});

Deno.test("rows outside the window, saved by the restore's rules (bad slot, no id), never count", () => {
  const rows = [
    meal("2026-11-25", "lunch", 2000, 150), // the day before the window
    { ...meal("2026-11-27", "supper", 2000, 150) }, // not a slot the app admits
    { ...meal("2026-11-28", "lunch", 2000, 150), id: "" }, // no id: the restore skips the row
  ];
  const b = weeklyNutritionBlock({ nutritionRows: rows, targetHistory: T2000, profileFailed: false }, WEEK, TODAY);
  assertEquals(b.daysLogged, 0);
  assert(b.weekSection.includes("  (no meals logged)"));
});

// ── B-pass seat B F3: the handler's reads as the block's input ──────────────────────────────────────────────────
Deno.test("weeklyNutritionReadsOf: a failed nutrition read is unavailable (null rows), never an empty week", () => {
  const ok = weeklyNutritionReadsOf({ data: [{ id: "x" }], error: null }, { data: { target_history: T2000 }, error: null });
  assertEquals(ok.nutritionRows, [{ id: "x" }]);
  assertEquals(ok.targetHistory, T2000);
  assertEquals(ok.profileFailed, false);

  const failed = weeklyNutritionReadsOf({ data: null, error: { message: "boom" } }, { data: { target_history: T2000 }, error: null });
  assertEquals(failed.nutritionRows, null);
  const b = weeklyNutritionBlock(failed, WEEK, TODAY);
  assertEquals(b.daysLogged, null);
  assertEquals(b.compliancePercent, null);

  // No rows and no error is an empty week (nothing logged), not a failure.
  assertEquals(weeklyNutritionReadsOf({ data: null, error: null }, { data: null, error: null }).nutritionRows, []);
});

Deno.test("weeklyNutritionReadsOf: a failed profile read judges nothing and names no target", () => {
  const r = weeklyNutritionReadsOf(
    { data: [meal(WEEK[0], "lunch", 2000, 150)], error: null },
    { data: null, error: { code: "PGRST116" } },
  );
  assertEquals(r.profileFailed, true);
  const b = weeklyNutritionBlock(r, WEEK, TODAY);
  assertEquals(b.compliancePercent, null);
  assertEquals(b.calorieTarget, null);
  assertEquals(b.targetState, "unavailable");
});

// ── hermes 4c folds ─────────────────────────────────────────────────────────────────────────────────────────────
Deno.test("weeklyNutritionReadsOf: no profile row (data null, no error) is 'not set', never 'unavailable'", () => {
  const r = weeklyNutritionReadsOf({ data: [], error: null }, { data: null, error: null });
  assertEquals(r.profileFailed, false);
  assertEquals(weeklyNutritionBlock(r, WEEK, TODAY).targetState, "none");
});

Deno.test("compliance percent is rounded half up: 2 of 3 judged days is 67", () => {
  const rows = [meal("2026-11-26", "lunch", 2000, 150), meal("2026-11-27", "lunch", 2000, 150), meal("2026-11-28", "lunch", 2400, 150)];
  const b = weeklyNutritionBlock({ nutritionRows: rows, targetHistory: T2000, profileFailed: false }, WEEK, TODAY);
  assertEquals(b.compliance, { onTarget: 2, judged: 3 });
  assertEquals(b.compliancePercent, 67);
});

Deno.test("a target dated after today is not the app's yet: no target set, nothing judged (historyAsOf)", () => {
  const future = [{ from: "2026-12-05", calories: 2000, protein: 150, carbs: 200, fat: 60 }];
  const b = weeklyNutritionBlock({ nutritionRows: [meal("2026-11-26", "lunch", 2000, 150)], targetHistory: future, profileFailed: false }, WEEK, TODAY);
  assertEquals(b.targetState, "none");
  assertEquals(b.compliance, null);
  assertEquals(b.calorieTarget, null);
});
