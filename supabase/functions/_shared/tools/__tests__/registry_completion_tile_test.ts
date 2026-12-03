// supabase/functions/_shared/tools/__tests__/registry_completion_tile_test.ts
//
// Coach workout parity S3 (OI-492). Against the REAL registry: an app build
// that does not declare request_completion_tile sees exactly today's tool
// list (frozen goldens), the new tool appears for free AND PRO only with the
// capability, no other tool carries queuedStatus/queuedNote, and the
// tile-surfacing set is logSet alone (intent log_set). Mutants M1, M10, M39.

import {
  assert,
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { allTools } from "../registry.ts";
import { logSetTool } from "../workout/logSet.ts";
import { TILE_SURFACING_TOOL_NAMES } from "../../completion_tile_routing.ts";
import type { ToolContext } from "../types.ts";

const PRO_TODAY = [
  "swapExercise",
  "logSet",
  "getProgressSummary",
  "shortenWorkout",
  "createCustomExercise",
  "modifyWorkoutForInjury",
  "rescheduleWeek",
  "generateHotelWorkout",
  "logMealByText",
  "suggestMeal",
  "getNutritionHistory",
  "getExerciseHistory",
  "getPromotionStatus",
  "getPRTimeline",
  "regeneratePlanBlock",
  "switchGoal",
  "createCustomTemplate",
  "scheduleTemplate",
  "getFormCues",
];
const FREE_TODAY = [
  "logSet",
  "getProgressSummary",
  "shortenWorkout",
  "createCustomExercise",
  "logMealByText",
  "getNutritionHistory",
  "getExerciseHistory", // free since OI-538 Landing 4e-iii (founder decision 1)
  "getPromotionStatus",
  "getPRTimeline",
  "getFormCues",
];

const names = (isPro: boolean, caps?: string[]) =>
  allTools(isPro, caps ? new Set(caps) : undefined).map((t) => t.name);

Deno.test("no capabilities: today's lists, unchanged (19 PRO / 10 free)", () => {
  assertEquals(names(true), PRO_TODAY);
  assertEquals(names(false), FREE_TODAY);
  assertEquals(names(true, []), PRO_TODAY);
});

Deno.test("swap_workout_days only: today's 20 PRO list", () => {
  const n = names(true, ["swap_workout_days"]);
  assertEquals(n.length, 20);
  assert(n.includes("swapWorkoutDays"));
  assert(!n.includes("requestCompletionTile"));
});

Deno.test("request_completion_tile: the tool appears for PRO (20) and free (11)", () => {
  const pro = names(true, ["request_completion_tile"]);
  const free = names(false, ["request_completion_tile"]);
  assertEquals(pro.length, 20);
  assertEquals(free.length, 11);
  assert(pro.includes("requestCompletionTile"));
  assert(free.includes("requestCompletionTile"));
});

Deno.test("both capabilities: PRO sees 21", () => {
  assertEquals(names(true, ["swap_workout_days", "request_completion_tile"]).length, 21);
});

Deno.test("the pause tool is gone for every tier and capability set (ADR-0023)", () => {
  const everything = [
    ...names(true, ["swap_workout_days", "request_completion_tile"]),
    ...names(false, ["swap_workout_days", "request_completion_tile"]),
    ...names(true),
    ...names(false),
  ];
  assert(!everything.includes("pausePlan"));
  assert(!everything.some((n) => /pause/i.test(n)));
});

Deno.test("no other tool carries queuedStatus or queuedNote", () => {
  const all = allTools(true, new Set(["swap_workout_days", "request_completion_tile"]));
  for (const t of all) {
    if (t.name === "requestCompletionTile") continue;
    assertEquals(t.queuedStatus, undefined, t.name);
    assertEquals(t.queuedNote, undefined, t.name);
  }
});

Deno.test("TILE_SURFACING_TOOL_NAMES is {logSet}, and logSet's intent type is log_set", async () => {
  assertEquals([...TILE_SURFACING_TOOL_NAMES], ["logSet"]);
  // deno-lint-ignore no-explicit-any
  const ctx: ToolContext = { userId: "u", isPro: false, sb: null as any, requestId: "r" };
  const intent = await logSetTool.intentBuilder!(
    { exerciseId: "x", weightKg: 1, reps: 1, sets: 1 },
    ctx,
  );
  assertEquals(intent.type, "log_set");
});
