// OI-538 Landing 4e-i-a (diagnose 4e1a7c): `loadExerciseValues`'s reads, over the table-backed fake client (the
// real `fetchPagesBounded` loop runs against it). The set rows are read by the DISTINCT `workout_log_id`s of the
// summaries in chunks of 100; a cut or failed read gives no value (never a fallback); a row the app's restore never
// reads (`completed_at` before 2020-01-01) is never read.

import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { fakeSb } from "./tools/__tests__/fake_sb.ts";
import { workoutLogIdForDate } from "./uuid_v5.ts";
import { istDatePlus } from "./plateau_scan.ts";
import { loadExerciseValues } from "./pr_value.ts";

const USER = "u-load";
const NOW = new Date("2026-12-02T12:00:00+05:30");

async function history(days: number, start = "2026-01-01") {
  const summaries: Record<string, unknown>[] = [];
  const sets: Record<string, unknown>[] = [];
  for (let i = 0; i < days; i++) {
    const day = istDatePlus(start, i);
    const wl = await workoutLogIdForDate(day);
    const at = `${day}T10:00:00+05:30`;
    summaries.push({
      id: `s${String(i).padStart(4, "0")}`, user_id: USER, workout_log_id: wl, exercise_id: "Push Up",
      exercise_name: "Push Up", logging_type: "bodyweight_reps", set_number: 2, reps: 2 * (10 + i), is_pr: false,
      completed_at: at, created_at: at, deleted_at: null,
    });
    for (const n of [1, 2]) {
      sets.push({
        id: `t${String(i).padStart(4, "0")}${n}`, user_id: USER, workout_log_id: wl, exercise_id: "Push Up",
        set_number: n, reps: 10 + i, completed_at: at, created_at: at,
      });
    }
  }
  return { summaries, sets };
}

Deno.test("150 days: the set rows of BOTH id chunks join, so every multi-set reps log is valued", async () => {
  const { summaries, sets } = await history(150);
  const { sb, calls } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets });
  const r = await loadExerciseValues(sb, USER, "Push Up", { now: NOW });
  assert(r.valuesAvailable);
  assertEquals(r.logs.length, 150);
  assert(r.logs.every((l) => l.value !== null), "a log whose set rows were not read is null (multi-set, no top level)");
  const last = r.logs.find((l) => l.day === istDatePlus("2026-01-01", 149));
  assertEquals(last?.text, "159 reps");
  assertEquals(r.pr, { value: 159, unit: "reps", loggingType: "bodyweight_reps", text: "159 reps", day: "2026-05-30" });
  const setCalls = calls.filter((c) => c.table === "workout_log_sets");
  const inLists = setCalls.flatMap((c) => c.filters.filter(([op, col]) => op === "in" && col === "workout_log_id"))
    .map(([, , v]) => (v as string[]).length);
  // Two chunks (100 + 50) of DISTINCT day ids, each read once (a page under the cap needs no second request).
  assertEquals(inLists.sort((a, b) => a - b), [50, 100]);
  for (const c of setCalls) {
    assert(c.filters.some(([op, col, v]) => op === "eq" && col === "user_id" && v === USER));
    assert(c.filters.some(([op, col]) => op === "ilike" && col === "exercise_id"));
  }
});

Deno.test("a cut summary read lists the logs it got with no value and truncated: true", async () => {
  const { summaries, sets } = await history(15);
  const { sb } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets }, { pageCap: 10 });
  const r = await loadExerciseValues(sb, USER, "Push Up", { now: NOW, maxPages: 1 });
  assertEquals(r.valuesAvailable, false);
  assertEquals(r.truncated, true);
  assertEquals(r.logs.length, 10);
  assert(r.logs.every((l) => l.value === null && l.text === null));
  assertEquals(r.pr, null);
});

Deno.test("a failed set read gives no value (never the top-level fallback)", async () => {
  const { summaries, sets } = await history(3);
  const { sb } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets }, { failTables: ["workout_log_sets"] });
  const r = await loadExerciseValues(sb, USER, "Push Up", { now: NOW });
  assertEquals(r.valuesAvailable, false);
  assertEquals(r.truncated, false);
  assertEquals(r.logs.map((l) => l.day), ["2026-01-03", "2026-01-02", "2026-01-01"]);
  assert(r.logs.every((l) => l.value === null));
});

Deno.test("a cut set read gives no value", async () => {
  const { summaries, sets } = await history(5);
  const { sb } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets }, { pageCap: 6 });
  const r = await loadExerciseValues(sb, USER, "Push Up", { now: NOW, maxPages: 1 });
  assertEquals(r.valuesAvailable, false);
  assertEquals(r.truncated, false);
});

Deno.test("a failed summary read throws (the caller's failure path)", async () => {
  const { sb } = fakeSb({}, { failTables: ["workout_log_exercises"] });
  let threw = false;
  try {
    await loadExerciseValues(sb, USER, "Push Up", { now: NOW });
  } catch {
    threw = true;
  }
  assert(threw);
});

Deno.test("a row written before 2020-01-01 (never restored by the app) is not read", async () => {
  const { summaries, sets } = await history(1);
  const old = { ...summaries[0], id: "s-old", workout_log_id: await workoutLogIdForDate("2019-12-20"),
    completed_at: "2019-12-20T10:00:00+05:30", created_at: "2019-12-20T10:00:00+05:30", reps: 999, set_number: 1 };
  const { sb } = fakeSb({ workout_log_exercises: [...summaries, old], workout_log_sets: sets });
  const r = await loadExerciseValues(sb, USER, "Push Up", { now: NOW });
  assertEquals(r.logs.map((l) => l.day), ["2026-01-01"]);
  assertEquals(r.pr?.text, "10 reps");
});

Deno.test("the summary read selects plateau_scan's SUMMARY_COLUMNS plus the PR rule's four columns", async () => {
  const { SUMMARY_COLUMNS } = await import("./plateau_scan.ts");
  const src = await Deno.readTextFile(new URL("./pr_value.ts", import.meta.url));
  assert(src.includes(`"${SUMMARY_COLUMNS}, logging_type, duration_seconds, distance_km, is_pr"`));
});

Deno.test("B-pass A1: a workout_log_id held by two live summaries (Squat / squat) is read ONCE, and its km is not doubled", async () => {
  const summaries: Record<string, unknown>[] = [];
  const sets: Record<string, unknown>[] = [];
  for (let i = 0; i < 120; i++) {
    const day = istDatePlus("2026-01-01", i);
    const wl = await workoutLogIdForDate(day);
    const at = `${day}T10:00:00+05:30`;
    for (const [k, name] of [["a", "Rowing"], ["b", "rowing"]] as const) {
      // The second spelling only on the LAST day, so the shared id sits at the end of the id list.
      if (k === "b" && i !== 119) continue;
      summaries.push({
        id: `s${String(i).padStart(4, "0")}${k}`, user_id: USER, workout_log_id: wl, exercise_id: name,
        exercise_name: name, logging_type: "cardio", set_number: 2, reps: 0, is_pr: false,
        completed_at: at, created_at: k === "a" ? at : `${day}T09:00:00+05:30`, deleted_at: null,
      });
    }
    for (const n of [1, 2]) {
      sets.push({
        id: `t${String(i).padStart(4, "0")}${n}`, user_id: USER, workout_log_id: wl, exercise_id: "Rowing",
        set_number: n, reps: 0, duration_secs: 300, distance_km: 1.5, completed_at: at, created_at: at,
      });
    }
  }
  const { sb, calls } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets });
  const r = await loadExerciseValues(sb, USER, "Rowing", { now: NOW });
  assert(r.valuesAvailable);
  const ids = calls.filter((c) => c.table === "workout_log_sets")
    .flatMap((c) => c.filters.filter(([op, col]) => op === "in" && col === "workout_log_id"))
    .flatMap(([, , v]) => v as string[]);
  assertEquals(ids.length, new Set(ids).size, "every workout_log_id is requested once");
  assertEquals(ids.length, 120);
  const last = r.logs.find((l) => l.day === istDatePlus("2026-01-01", 119));
  assertEquals(last?.text, "3.0 km", "two sets of 1.5 km, never 6.0 km from a doubled join");
});

Deno.test("B-pass A2: a set row the app's restore never reads (completed_at before 2020 or null) is not joined", async () => {
  const { summaries: base, sets } = await history(1);
  // The summary says 4 sets but only 2 are in the read, so the rank cut would KEEP a stray row if it were joined.
  const summaries: Record<string, unknown>[] = [{ ...base[0], set_number: 4, reps: 20 }];
  const wl = summaries[0].workout_log_id;
  const stray = [
    { id: "t-old", user_id: USER, workout_log_id: wl, exercise_id: "Push Up", set_number: 3, reps: 500,
      completed_at: "2019-06-01T10:00:00+05:30", created_at: "2019-06-01T10:00:00+05:30" },
    { id: "t-null", user_id: USER, workout_log_id: wl, exercise_id: "Push Up", set_number: 4, reps: 400,
      completed_at: null, created_at: "2026-01-01T10:00:00+05:30" },
  ];
  const { sb } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: [...sets, ...stray] });
  const r = await loadExerciseValues(sb, USER, "Push Up", { now: NOW });
  assert(r.valuesAvailable);
  assertEquals(r.pr?.text, "10 reps", "the 500 / 400 rep set rows are outside the restore's read");
});

Deno.test("B-pass A5: an asked name with outer spaces reads the same rows", async () => {
  const { summaries, sets } = await history(2);
  const { sb } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets });
  const r = await loadExerciseValues(sb, USER, "  Push Up ", { now: NOW });
  assertEquals(r.logs.length, 2);
  assertEquals(r.pr?.text, "11 reps");
});

Deno.test("B-pass A6: after a set chunk throws, no further chunk is started", async () => {
  const { summaries, sets } = await history(450);
  const { sb, calls } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets });
  const failId = summaries[0].workout_log_id;
  // Chunk 0 (it holds the first day's id) fails at once; every other set read answers 20 ms later.
  const db = {
    from(t: string) {
      const b = sb.from(t);
      if (t !== "workout_log_sets") return b;
      const call = calls[calls.length - 1];
      const orig = b.then;
      b.then = (res: (r: unknown) => void, rej?: (e: unknown) => void) => {
        const ids = call.filters.find(([op]) => op === "in")?.[2] as string[] | undefined;
        if (ids?.includes(failId as string)) {
          return Promise.resolve({ data: null, error: { message: "injected" }, count: null }).then(res, rej);
        }
        return new Promise((r) => setTimeout(r, 20)).then(() => orig(res, rej));
      };
      return b;
    },
  };
  const r = await loadExerciseValues(db, USER, "Push Up", { now: NOW });
  assertEquals(r.valuesAvailable, false);
  await new Promise((r) => setTimeout(r, 60));
  // 5 chunks of ids, 4 in flight: once chunk 0 has failed, the fifth chunk is never sent.
  assertEquals(calls.filter((c) => c.table === "workout_log_sets").length, 4);
});
