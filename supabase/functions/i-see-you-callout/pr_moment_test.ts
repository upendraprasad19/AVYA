// OI-538 Landing 4e-i-a (diagnose 4e1a7c) + B-pass seat B findings 2, 3 and 6: the PR-after-bad-sleep moment is the
// first recent PR after a night under 6 hours whose value the app's rule can state; its sleep date, name and value
// come from that one row; a PR on a good night costs no history load; none gives no moment.

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { buildDayMap } from "../_shared/exercise_day.ts";
import { workoutLogIdForDate } from "../_shared/uuid_v5.ts";
import { type ExerciseValues, loadExerciseValues } from "../_shared/pr_value.ts";
import { fakeSb } from "../_shared/tools/__tests__/fake_sb.ts";
import { prAfterBadSleep, sleepNightOf } from "./pr_moment.ts";

const NOW = new Date("2026-12-02T12:00:00+05:30");

async function pr(name: string, day = "2026-12-02") {
  return {
    user_id: "u1",
    exercise_id: name,
    exercise_name: name,
    workout_log_id: await workoutLogIdForDate(day),
    completed_at: `${day}T10:00:00+05:30`,
  };
}

async function summary(name: string, type: string, over: Record<string, unknown>, day = "2026-12-02") {
  return {
    id: `s-${name}-${day}`, user_id: "u1", workout_log_id: await workoutLogIdForDate(day), exercise_id: name,
    exercise_name: name, logging_type: type, set_number: 1, reps: 0, weight_kg: 0, is_pr: true,
    completed_at: `${day}T10:00:00+05:30`, created_at: `${day}T10:00:00+05:30`, deleted_at: null, ...over,
  };
}

const sleep = (byNight: Record<string, number>) => (d: string) => Promise.resolve(byNight[d] ?? null);

Deno.test("sleepNightOf: the IST day of the workout, minus one; null for an unreadable instant", () => {
  assertEquals(sleepNightOf("2026-12-02T10:00:00+05:30"), "2026-12-01");
  // 00:30 IST on Dec 2 is still Dec 1 in UTC: the IST day decides.
  assertEquals(sleepNightOf("2026-12-01T19:00:00Z"), "2026-12-01");
  assertEquals(sleepNightOf("not a date"), null);
  assertEquals(sleepNightOf(null), null);
});

Deno.test("a timed PR is stated in time, a bodyweight PR in reps, in the message", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await summary("Plank", "timed", { duration_seconds: 95 }),
      await summary("Push Up", "bodyweight_reps", { reps: 25 }),
    ],
  });
  const dayMap = await buildDayMap(NOW);
  const load = (u: string, n: string) => loadExerciseValues(sb, u, n, { now: NOW });
  const night = sleep({ "2026-12-01": 5 });
  assertEquals((await prAfterBadSleep("u1", [await pr("Plank")], dayMap, load, night))?.message,
    "5.0h of sleep last night and you still hit a PR on Plank: 1m 35s. Dum hai, Sailor. Carry on.");
  assertEquals((await prAfterBadSleep("u1", [await pr("Push Up")], dayMap, load, night))?.text, "25 reps");
});

Deno.test("the first PR without a value is skipped; the date, name and value all come from the one that has one", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await summary("Burpee", "bodyweight_reps", { set_number: 3, reps: 45 }), // multi-set, no set rows: no value
      await summary("Squat", "weight_reps", { weight_kg: 110 }, "2026-12-01"),
    ],
  });
  const asked: string[] = [];
  const got = await prAfterBadSleep(
    "u1",
    [await pr("Burpee"), await pr("Squat", "2026-12-01")],
    await buildDayMap(NOW),
    (u, n) => loadExerciseValues(sb, u, n, { now: NOW }),
    (d) => { asked.push(d); return Promise.resolve(d === "2026-12-01" ? 7 : 5); },
  );
  // Burpee's night (Dec 1) was 7 h: skipped before any load. Squat's night (Nov 30) was 5 h: its row decides it all.
  assertEquals([got?.row.exercise_id, got?.text, got?.hours], ["Squat", "110 kg", 5]);
  assertEquals(asked, ["2026-12-01", "2026-11-30"]);
  assert(got?.message.startsWith("5.0h of sleep last night and you still hit a PR on Squat: 110 kg."));
});

Deno.test("a PR after a good night costs no history load; a night with no log is not a bad night", async () => {
  let loads = 0;
  const load = (): Promise<ExerciseValues> => { loads++; return Promise.reject(new Error("never")); };
  const dayMap = await buildDayMap(NOW);
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, load, sleep({ "2026-12-01": 6 })), null);
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, load, sleep({})), null);
  assertEquals(loads, 0);
});

Deno.test("no valued PR, a failed read or unavailable values give no moment", async () => {
  const dayMap = await buildDayMap(NOW);
  const bad = sleep({ "2026-12-01": 4 });
  const failing = () => Promise.reject(new Error("down"));
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, failing, bad), null);
  const unavailable = (): Promise<ExerciseValues> =>
    Promise.resolve({ logs: [], pr: null, valuesAvailable: false, truncated: false });
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, unavailable, bad), null);
  assertEquals(await prAfterBadSleep("u1", [], dayMap, unavailable, bad), null);
});
