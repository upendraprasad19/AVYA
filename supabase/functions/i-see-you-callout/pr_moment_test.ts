// OI-538 Landing 4e-i-a (diagnose 4e1a7c): the PR-after-bad-sleep moment states the first recent PR that the app's
// rule can value, and gives no moment when none can be.

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { buildDayMap } from "../_shared/exercise_day.ts";
import { workoutLogIdForDate } from "../_shared/uuid_v5.ts";
import { type ExerciseValues, loadExerciseValues } from "../_shared/pr_value.ts";
import { fakeSb } from "../_shared/tools/__tests__/fake_sb.ts";
import { firstValuedPr } from "./pr_moment.ts";

const NOW = new Date("2026-12-02T12:00:00+05:30");
const DAY = "2026-12-02";

async function pr(name: string) {
  return {
    user_id: "u1",
    exercise_id: name,
    exercise_name: name,
    workout_log_id: await workoutLogIdForDate(DAY),
    completed_at: `${DAY}T10:00:00+05:30`,
  };
}

async function summary(name: string, type: string, over: Record<string, unknown>) {
  return {
    id: `s-${name}`, user_id: "u1", workout_log_id: await workoutLogIdForDate(DAY), exercise_id: name,
    exercise_name: name, logging_type: type, set_number: 1, reps: 0, weight_kg: 0, is_pr: true,
    completed_at: `${DAY}T10:00:00+05:30`, created_at: `${DAY}T10:00:00+05:30`, deleted_at: null, ...over,
  };
}

Deno.test("a timed PR is stated in time, a bodyweight PR in reps", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await summary("Plank", "timed", { duration_seconds: 95 }),
      await summary("Push Up", "bodyweight_reps", { reps: 25 }),
    ],
  });
  const dayMap = await buildDayMap(NOW);
  const load = (u: string, n: string) => loadExerciseValues(sb, u, n, { now: NOW });
  assertEquals((await firstValuedPr("u1", [await pr("Plank")], dayMap, load))?.text, "1m 35s");
  assertEquals((await firstValuedPr("u1", [await pr("Push Up")], dayMap, load))?.text, "25 reps");
});

Deno.test("the first PR without a value is skipped for the next one that has one", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await summary("Burpee", "bodyweight_reps", { set_number: 3, reps: 45 }), // multi-set, no set rows: no value
      await summary("Squat", "weight_reps", { weight_kg: 110 }),
    ],
  });
  const got = await firstValuedPr("u1", [await pr("Burpee"), await pr("Squat")], await buildDayMap(NOW),
    (u, n) => loadExerciseValues(sb, u, n, { now: NOW }));
  assertEquals([got?.row.exercise_id, got?.text], ["Squat", "110 kg"]);
});

Deno.test("no valued PR, a failed read or unavailable values give no moment", async () => {
  const dayMap = await buildDayMap(NOW);
  const failing = () => Promise.reject(new Error("down"));
  assertEquals(await firstValuedPr("u1", [await pr("Squat")], dayMap, failing), null);
  const unavailable = (): Promise<ExerciseValues> =>
    Promise.resolve({ logs: [], pr: null, valuesAvailable: false, truncated: false });
  assertEquals(await firstValuedPr("u1", [await pr("Squat")], dayMap, unavailable), null);
  assertEquals(await firstValuedPr("u1", [], dayMap, unavailable), null);
});
