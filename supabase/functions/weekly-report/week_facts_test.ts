// Coach one-rule Batch 4, OI-592 (diagnose b4e592): the weekly report states the app's adherence and never an
// invented default. Pure functions first, then source pins over index.ts (it serves at module scope).

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { istDateWindow } from "../_shared/exercise_day.ts";
import {
  adherencePctForTone, NONE_PLANNED_TEXT, NOT_SET_TEXT, progressLines, storedCountText, storedNumberText, storedWordText,
  UNAVAILABLE_TEXT, weekAdherenceText, weekWorkoutLines, workoutSummaryOf,
} from "./week_facts.ts";

Deno.test("weekAdherenceText: completed of planned, none planned, unavailable", () => {
  assertEquals(weekAdherenceText({ planned: 3, completed: 2, ratePercent: 66 }), "2 of 3");
  assertEquals(weekAdherenceText({ planned: 4, completed: 0, ratePercent: 0 }), "0 of 4");
  assertEquals(weekAdherenceText({ planned: 0, completed: 0 }), NONE_PLANNED_TEXT);
  assertEquals(weekAdherenceText(null), UNAVAILABLE_TEXT);
  assertEquals(UNAVAILABLE_TEXT, "unavailable (could not be read)");
});

Deno.test("adherencePctForTone: the rule's percent; null when nothing was planned or unavailable, never 0", () => {
  assertEquals(adherencePctForTone({ planned: 3, completed: 2, ratePercent: 66 }), 66);
  assertEquals(adherencePctForTone({ planned: 4, completed: 0, ratePercent: 0 }), 0);
  assertEquals(adherencePctForTone({ planned: 0, completed: 0 }), null);
  assertEquals(adherencePctForTone({ planned: 0, completed: 0, ratePercent: 0 }), null);
  assertEquals(adherencePctForTone({ planned: 2, completed: 1 }), null);
  assertEquals(adherencePctForTone(null), null);
});

Deno.test("storedNumberText: the stored number with its unit; not set; unavailable; never a default", () => {
  assertEquals(storedNumberText(72.5, "kg", false), "72.5 kg");
  assertEquals(storedNumberText(2350, "kcal", false), "2350 kcal");
  assertEquals(storedNumberText(5, "", false), "5");
  for (const v of [null, undefined, 0, -3, Number.NaN, Number.POSITIVE_INFINITY, "70", {}]) {
    assertEquals(storedNumberText(v, "kg", false), NOT_SET_TEXT, String(v));
  }
  assertEquals(storedNumberText(72.5, "kg", true), UNAVAILABLE_TEXT);
  assertEquals(storedNumberText(null, "kg", true), UNAVAILABLE_TEXT);
});

Deno.test("storedCountText: 0 is a count; no row is not set; a failed read is unavailable", () => {
  assertEquals(storedCountText(0, false), "0");
  assertEquals(storedCountText(12, false), "12");
  // No progress row (maybeSingle gives null data, no error): every field is undefined.
  const noRow: { current_phase?: number } | null = null;
  assertEquals(storedCountText((noRow as { current_phase?: number } | null)?.current_phase, false), NOT_SET_TEXT);
  assertEquals(storedCountText(null, false), NOT_SET_TEXT);
  assertEquals(storedCountText(-1, false), NOT_SET_TEXT);
  assertEquals(storedCountText("3", false), NOT_SET_TEXT);
  assertEquals(storedCountText(12, true), UNAVAILABLE_TEXT);
});

Deno.test("storedWordText: a real value is formatted; the two fixed texts never are", () => {
  const seen: string[] = [];
  const shout = (v: string) => { seen.push(v); return v.toUpperCase(); };
  assertEquals(storedWordText("lose_fat", false, shout), "LOSE_FAT");
  assertEquals(storedWordText(null, false, shout), NOT_SET_TEXT);
  assertEquals(storedWordText("   ", false, shout), NOT_SET_TEXT);
  assertEquals(storedWordText(7, false, shout), NOT_SET_TEXT);
  assertEquals(storedWordText("lose_fat", true, shout), UNAVAILABLE_TEXT);
  assertEquals(seen, ["lose_fat"]);
});

Deno.test("progressLines: stored values; no row is not set (the week too); a failed read is unavailable (B-pass F1)", () => {
  assertEquals(
    progressLines({ current_phase: 2, current_week: 3, current_streak_weeks: 5, total_workouts_done: 41 }, false, "Current week: 3"),
    ["- Current phase: 2", "- Current week: 3", "- Streak weeks: 5", "- Total workouts all time: 41"],
  );
  // No progress row: reportWeekLineFor answers "Current week: 1"; the report must not print it.
  assertEquals(
    progressLines(null, false, "Current week: 1"),
    ["- Current phase: not set", "- Current week: not set", "- Streak weeks: not set", "- Total workouts all time: not set"],
  );
  assertEquals(progressLines({ current_phase: 1 }, false, "Current week: 1")[1], "- Current week: not set");
  // A stored week 1 is a real week 1.
  assertEquals(progressLines({ current_phase: 1, current_week: 1 }, false, "Current week: 1")[1], "- Current week: 1");
  // A hold line is the helper's own fact and is kept.
  const hold = "Current week: hold week H1 (the user chose to keep training Phase I; a repeat of a Phase I week)";
  assertEquals(progressLines({ current_phase: 1, current_week: 4 }, false, hold)[1], `- ${hold}`);
  // A failed read: every line, the week included, whatever the helper answered.
  for (const l of progressLines(null, true, "Current week: 1")) assert(l.endsWith(UNAVAILABLE_TEXT), l);
  for (const l of progressLines({ current_week: 3 }, true, "Current week: 3")) assert(l.endsWith(UNAVAILABLE_TEXT), l);
});

const whole = { unavailable: false, daysTrained: 4, totalSets: 52, prNames: ["Squat", "Row"], avgRpe: "7.5" };

Deno.test("weekWorkoutLines / workoutSummaryOf: a whole read prints the numbers and sends the tiles", () => {
  assertEquals(weekWorkoutLines(whole), [
    "- Days trained: 4", "- Total sets completed: 52", "- PRs hit: 2 (Squat, Row)", "- Average RPE: 7.5",
  ]);
  assertEquals(weekWorkoutLines({ ...whole, prNames: [] })[2], "- PRs hit: 0");
  // Nobody was asked how hard it was: three lines, none of them about RPE; an old app still gets its key.
  assertEquals(weekWorkoutLines({ ...whole, avgRpe: "N/A" }), weekWorkoutLines(whole).slice(0, 3));
  assertEquals(workoutSummaryOf({ ...whole, avgRpe: "N/A" })?.avg_rpe, "N/A");
  assertEquals(workoutSummaryOf(whole), { days_trained: 4, total_sets: 52, prs_hit: 2, avg_rpe: "7.5" });
});

Deno.test("a failed or page-cut exercise read: every line says unavailable and NO workout summary is sent", () => {
  const cut = { ...whole, unavailable: true };
  for (const l of weekWorkoutLines(cut)) assert(l.endsWith(UNAVAILABLE_TEXT), l);
  assertEquals(weekWorkoutLines(cut).length, 4);
  assertEquals(workoutSummaryOf(cut), undefined);
  // What index.ts does with it: the key is absent from the response body, not null and not zeros.
  const body = { ...(workoutSummaryOf(cut) ? { workout_summary: workoutSummaryOf(cut) } : {}) };
  assertEquals("workout_summary" in body, false);
});

Deno.test("the promotion read's lower bound is the IST start of the window, not UTC midnight", () => {
  assertEquals(istDateWindow(["2026-12-11"]).start, "2026-12-10T18:30:00.000Z");
});

async function indexCode(): Promise<string> {
  const src = await Deno.readTextFile(new URL("./index.ts", import.meta.url));
  return src.split("\n").filter((l) => !/^\s*\/\//.test(l)).join("\n");
}

Deno.test("index.ts holds none of the invented defaults (source, comments stripped)", async () => {
  const code = await indexCode();
  for (
    const banned of [
      "days_per_week ?? 4", "current_phase ?? 1", "current_streak_weeks ?? 0", "total_workouts_done ?? 0",
      "|| 2000", "|| 70", "|| 4", '"moderate"', '"general_fitness"', '"general fitness"', "21:00", "T00:00:00Z",
      "plannedDays",
    ]
  ) {
    assertEquals(code.includes(banned), false, `index.ts still holds: ${banned}`);
  }
  // The scan sees the file: the one real `?? 0` (a quota count) is still there.
  assert(code.includes("(freeReportQuota?.used ?? 0)"));
});

Deno.test("index.ts wiring: the shared loader, the app's rule, the IST bound, the whole-read flag (source)", async () => {
  const code = await indexCode();
  assert(/const adherenceP = readAdherenceInputs\(supabase, targetUserId, reads\.from, todayStr, reads\.days, \{\s*label: "weekly-report",\s*deadlineMs: 10000,\s*\}\);/.test(code));
  assert(code.indexOf("const adherenceP = readAdherenceInputs(") < code.indexOf('.from("nutrition_logs")'), "started before the other reads");
  assert(code.includes("adherence = workoutAdherence(adherenceInputs.rows, anchor, sevenDaysAgoStr, todayStr, adherenceInputs.cloud);"));
  assert(code.includes("if (adherenceInputs !== null && !profileFailed) {"));
  assert(code.includes("const adherencePct = adherencePctForTone(adherence);"));
  assert(code.includes('.gte("created_at", istDateWindow([weekStart]).start)'));
  assert(code.includes("const exerciseUnavailable = exerciseError !== null || exerciseTruncated;"));
  assert(code.includes("exerciseTruncated = wle.truncated;"));
  assert(code.includes("unavailable: exerciseUnavailable,"));
  assert(code.includes("...(workoutSummaryOf(weekFacts) ? { workout_summary: workoutSummaryOf(weekFacts) } : {}),"));
  assertEquals(code.includes("workout_summary: {"), false, "no second, unconditional summary");
  // The progress read: no row is not an error; its error is kept.
  const progress = code.slice(code.indexOf('.from("user_progress")'));
  assert(progress.slice(0, progress.indexOf(";")).includes(".maybeSingle()"));
  assert(code.includes("const progressFailed = progressError != null;"));
  // The prompt's lines read the facts.
  for (
    const line of [
      "- Planned sessions completed: ${weekAdherenceText(adherence)}",
      '- Plan days per week: ${storedNumberText(userProfile?.days_per_week, "", profileFailed)}',
      '- TDEE: ${storedNumberText(userProfile?.tdee, "kcal", profileFailed)}',
      '- Current weight: ${storedNumberText(userProfile?.current_weight_kg, "kg", profileFailed)}',
      '- Target weight: ${storedNumberText(userProfile?.target_weight_kg, "kg", profileFailed)}',
      '${progressLines(userProgress, progressFailed, weekLine).join("\\n")}',
      '${weekWorkoutLines(weekFacts).join("\\n")}',
    ]
  ) {
    assert(code.includes(line), `missing prompt line: ${line}`);
  }
  assert(code.includes("— Sessions: the Planned sessions completed line, as written."));
  assert(code.includes("when none were planned or it is unavailable, give no verdict and say so"));
  assert(code.includes("— Sessions scheduled: the Plan days per week line, as written (when it says not set, say so)"));
  // B-pass F4: the format asks for nothing the user data does not hold.
  for (const invited of ["vs prior week", "sleep trend", "festival"]) {
    assertEquals(code.includes(invited), false, `the prompt still invites: ${invited}`);
  }
});
