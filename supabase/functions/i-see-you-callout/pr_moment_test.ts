// OI-538 Landing 4e-i-a (diagnose 4e1a7c) + B-pass seat B findings 2, 3 and 6: the PR-after-bad-sleep moment is the
// first recent PR after a night under 6 hours whose value the app's rule can state; its sleep date, name and value
// come from that one row; a PR on a good night costs no history load; none gives no moment.

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { buildDayMap } from "../_shared/exercise_day.ts";
import { workoutLogIdForDate } from "../_shared/uuid_v5.ts";
import { type ExerciseValues, loadExerciseValues } from "../_shared/pr_value.ts";
import { fakeSb } from "../_shared/tools/__tests__/fake_sb.ts";
import { prAfterBadSleep, sleepHoursReader, sleepRowDateOf } from "./pr_moment.ts";
import fixture from "../_shared/testdata/sleep_night_fixture.json" with { type: "json" };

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

Deno.test("sleepRowDateOf: the row dated the RESOLVED workout day (the night before it); completed_at only as the fallback", async () => {
  const dayMap = await buildDayMap(NOW);
  assertEquals(sleepRowDateOf(await pr("Squat"), dayMap), "2026-12-02");
  // B-pass C1: yesterday's workout logged today reads YESTERDAY's row, not the write time's.
  const late = { ...(await pr("Squat", "2026-12-01")), completed_at: "2026-12-02T08:00:00+05:30" };
  assertEquals(sleepRowDateOf(late, dayMap), "2026-12-01");
  // No resolvable id: the IST day of completed_at (19:00 UTC on Dec 1 is 00:30 IST on Dec 2).
  assertEquals(sleepRowDateOf({ workout_log_id: null, completed_at: "2026-12-01T19:00:00Z" }, dayMap), "2026-12-02");
  assertEquals(sleepRowDateOf({ workout_log_id: null, completed_at: "not a date" }, dayMap), null);
});

Deno.test("OI-595 fixture: the row read is the workout day's, and only today's row is 'last night'", async () => {
  assert(fixture.workouts.length >= 4);
  for (const c of fixture.workouts) {
    const now = new Date(`${c.today}T12:00:00+05:30`);
    const dayMap = await buildDayMap(now);
    const row = await pr("Squat", c.workout_day);
    assertEquals(sleepRowDateOf(row, dayMap), c.row_date, c.workout_day);
    const { sb } = fakeSb({ workout_log_exercises: [await summary("Squat", "weight_reps", { weight_kg: 100 }, c.workout_day)] });
    const asked: string[] = [];
    const got = await prAfterBadSleep("u1", [row], dayMap, (u, n) => loadExerciseValues(sb, u, n, { now }),
      (d) => { asked.push(d); return Promise.resolve(d === c.row_date ? 5 : 9); }, now);
    assertEquals(asked, [c.row_date], c.workout_day);
    assertEquals(got?.message, `5.0h of sleep ${c.wording} and you still hit a PR on Squat: 100 kg. Dum hai, Sailor. Carry on.`);
  }
});

/** One `sleep_logs` table that, like the REST server, sends the asked columns only and refuses one it does not have. */
function nights(rows: Array<Record<string, unknown>>) {
  const columns = ["id", "user_id", "date", "duration_hrs", "quality", "bed_time", "wake_time", "notes", "created_at"];
  return {
    from(table: string) {
      assertEquals(table, "sleep_logs");
      let asked: string[] = [];
      const by: Array<[string, unknown]> = [];
      const b = {
        select: (c: string) => { asked = c.split(",").map((x) => x.trim()); return b; },
        eq: (c: string, v: unknown) => { by.push([c, v]); return b; },
        maybeSingle: () => {
          if (asked.some((c) => !columns.includes(c))) return Promise.resolve({ data: null, error: { code: "42703" } });
          const hit = rows.filter((r) => by.every(([c, v]) => r[c] === v));
          if (hit.length > 1) return Promise.resolve({ data: null, error: { code: "PGRST116" } });
          return Promise.resolve({
            data: hit.length === 0 ? null : Object.fromEntries(asked.map((c) => [c, hit[0][c]])),
            error: null,
          });
        },
      };
      return b;
    },
  };
}

Deno.test("OI-727: the night is read from the user's own row of that date and stated by the app's rule", async () => {
  const db = nights([
    { user_id: "u1", date: "2026-12-01", duration_hrs: 8 },
    { user_id: "u1", date: "2026-12-02", duration_hrs: 5.5 },
    { user_id: "u1", date: "2026-12-03", duration_hrs: 0 },
    { user_id: "u1", date: "2026-12-04", duration_hrs: 24.5 },
    { user_id: "u1", date: "2026-12-05", duration_hrs: null },
    { user_id: "u2", date: "2026-12-02", duration_hrs: 3 },
    { user_id: "u2", date: "2026-12-06", duration_hrs: 3 },
  ]);
  const read = sleepHoursReader(db, "u1");
  assertEquals(await read("2026-12-01"), 8);
  assertEquals(await read("2026-12-02"), 5.5);
  for (const none of ["2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06", "2026-12-07"]) {
    assertEquals(await read(none), null, none);
  }
  assertEquals(await sleepHoursReader(db, "u2")("2026-12-02"), 3, "the user asked for, not always the same one");
});

Deno.test("OI-727: a failed read is no night, and its code, or 'error' without one, is written to the log", async () => {
  const said: string[] = [];
  const warn = console.warn;
  console.warn = (m: string) => { said.push(m); };
  try {
    const twice = nights([{ user_id: "u1", date: "2026-12-02", duration_hrs: 5 }, { user_id: "u1", date: "2026-12-02", duration_hrs: 5 }]);
    assertEquals(await sleepHoursReader(twice, "u1")("2026-12-02"), null);
    // deno-lint-ignore no-explicit-any
    const b: any = { select: () => b, eq: () => b, maybeSingle: () => Promise.resolve({ data: null, error: { message: "secret" } }) };
    assertEquals(await sleepHoursReader({ from: () => b }, "u1")("2026-12-02"), null);
  } finally {
    console.warn = warn;
  }
  assertEquals(said, ["[i-see-you] sleep read failed: PGRST116", "[i-see-you] sleep read failed: error"]);
});

Deno.test("OI-727: a night stored as 0 hours gives no message, 5 hours give it", async () => {
  const dayMap = await buildDayMap(NOW);
  const { sb } = fakeSb({ workout_log_exercises: [await summary("Squat", "weight_reps", { weight_kg: 100 })] });
  const told = async (hours: unknown) =>
    await prAfterBadSleep("u1", [await pr("Squat")], dayMap, (u, n) => loadExerciseValues(sb, u, n, { now: NOW }),
      sleepHoursReader(nights([{ user_id: "u1", date: "2026-12-02", duration_hrs: hours }]), "u1"), NOW);
  assertEquals(await told(0), null);
  assertEquals((await told(5))?.message, "5.0h of sleep last night and you still hit a PR on Squat: 100 kg. Dum hai, Sailor. Carry on.");
});

Deno.test("B-pass C1: the callout for yesterday's workout logged today reads yesterday's row (the night before it)", async () => {
  const { sb } = fakeSb({ workout_log_exercises: [await summary("Squat", "weight_reps", { weight_kg: 110 }, "2026-12-01")] });
  const late = { ...(await pr("Squat", "2026-12-01")), completed_at: "2026-12-02T08:00:00+05:30" };
  const got = await prAfterBadSleep("u1", [late], await buildDayMap(NOW),
    (u, n) => loadExerciseValues(sb, u, n, { now: NOW }), sleep({ "2026-11-30": 8, "2026-12-01": 4, "2026-12-02": 8 }), NOW);
  assertEquals([got?.text, got?.hours], ["110 kg", 4]);
  // That row is not today's: the message says so.
  assertEquals(got?.message, "4.0h of sleep the night before and you still hit a PR on Squat: 110 kg. Dum hai, Sailor. Carry on.");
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
  const night = sleep({ "2026-12-02": 5 });
  assertEquals((await prAfterBadSleep("u1", [await pr("Plank")], dayMap, load, night, NOW))?.message,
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
    (d) => { asked.push(d); return Promise.resolve(d === "2026-12-02" ? 7 : 5); },
    NOW,
  );
  // Burpee's row (Dec 2) says 7 h: skipped before any load. Squat's row (Dec 1) says 5 h: its row decides it all.
  assertEquals([got?.row.exercise_id, got?.text, got?.hours], ["Squat", "110 kg", 5]);
  assertEquals(asked, ["2026-12-02", "2026-12-01"]);
  // The Dec 1 row is not last night's (the Dec 2 row is): the message names the night before the workout.
  assert(got?.message.startsWith("5.0h of sleep the night before and you still hit a PR on Squat: 110 kg."));
});

Deno.test("a PR after a good night costs no history load; a night with no log is not a bad night", async () => {
  let loads = 0;
  const load = (): Promise<ExerciseValues> => { loads++; return Promise.reject(new Error("never")); };
  const dayMap = await buildDayMap(NOW);
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, load, sleep({ "2026-12-02": 6 })), null);
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, load, sleep({})), null);
  assertEquals(loads, 0);
});

Deno.test("no valued PR, a failed read or unavailable values give no moment", async () => {
  const dayMap = await buildDayMap(NOW);
  const bad = sleep({ "2026-12-02": 4 });
  const failing = () => Promise.reject(new Error("down"));
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, failing, bad), null);
  const unavailable = (): Promise<ExerciseValues> =>
    Promise.resolve({ logs: [], pr: null, valuesAvailable: false, truncated: false });
  assertEquals(await prAfterBadSleep("u1", [await pr("Squat")], dayMap, unavailable, bad), null);
  assertEquals(await prAfterBadSleep("u1", [], dayMap, unavailable, bad), null);
});
