// OI-538 Landing 4e-i-a (diagnose 4e1a7c): pr-detection values each celebratable PR as the app does and plans the
// push from the VALUED rows only. Behavioural, over a fake loader and the real `loadExerciseValues` on the fake client.

import { assert, assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { buildDayMap } from "../_shared/exercise_day.ts";
import { workoutLogIdForDate } from "../_shared/uuid_v5.ts";
import { type ExerciseValues, loadExerciseValues } from "../_shared/pr_value.ts";
import { fakeSb } from "../_shared/tools/__tests__/fake_sb.ts";
import { composeMessage } from "./message.ts";
import {
  type CelebratableRow,
  cronStatusOf,
  planUserPushes,
  readLabelsLine,
  unvaluedTotal,
  valueCelebratable,
  valuingFailed,
} from "./pr_values.ts";

const NOW = new Date("2026-12-02T12:00:00+05:30");
const DAY = "2026-12-02";

async function celebratable(userId: string, name: string, over: Partial<CelebratableRow> = {}): Promise<CelebratableRow> {
  return {
    user_id: userId,
    exercise_id: name,
    exercise_name: name,
    workout_log_id: await workoutLogIdForDate(DAY),
    completed_at: `${DAY}T10:00:00+05:30`,
    ...over,
  };
}

function summary(userId: string, name: string, type: string, over: Record<string, unknown> = {}) {
  return async () => ({
    id: `${userId}-${name}-${over.day ?? DAY}`,
    user_id: userId,
    workout_log_id: await workoutLogIdForDate(String(over.day ?? DAY)),
    exercise_id: name,
    exercise_name: name,
    logging_type: type,
    set_number: 1,
    reps: 0,
    weight_kg: 0,
    duration_seconds: null,
    distance_km: null,
    is_pr: true,
    completed_at: `${over.day ?? DAY}T10:00:00+05:30`,
    created_at: `${over.day ?? DAY}T10:00:00+05:30`,
    deleted_at: null,
    ...Object.fromEntries(Object.entries(over).filter(([k]) => k !== "day")),
  });
}

Deno.test("each type is stated by the app's text: kg, reps, time, km", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: await Promise.all([
      summary("u1", "Bench Press", "weight_reps", { weight_kg: 82.5 })(),
      summary("u1", "Push Up", "bodyweight_reps", { reps: 20 })(),
      summary("u2", "Plank", "timed", { duration_seconds: 90 })(),
      summary("u2", "Treadmill", "cardio", { distance_km: 5, duration_seconds: 1800 })(),
    ]),
  });
  const rows = [
    await celebratable("u1", "Bench Press"),
    await celebratable("u1", "Push Up"),
    await celebratable("u2", "Plank"),
    await celebratable("u2", "Treadmill"),
  ];
  const r = await valueCelebratable(rows, await buildDayMap(NOW), (u, n) => loadExerciseValues(sb, u, n, { now: NOW }));
  assertEquals(r.valued.map((v) => `${v.exercise_id} ${v.text}`), [
    "Bench Press 82.5 kg", "Push Up 20 reps", "Plank 1m 30s", "Treadmill 5.0 km",
  ]);
  assertEquals(unvaluedTotal(r.unvalued), 0);
});

Deno.test("a flagged seconds-only cardio day of a km exercise is unvalued (no_value): the app shows no value for it", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: await Promise.all([
      summary("u1", "Treadmill", "cardio", { day: "2026-11-20", distance_km: 5, duration_seconds: 1800, is_pr: false })(),
      summary("u1", "Treadmill", "cardio", { duration_seconds: 1500 })(),
    ]),
  });
  const r = await valueCelebratable([await celebratable("u1", "Treadmill")], await buildDayMap(NOW),
    (u, n) => loadExerciseValues(sb, u, n, { now: NOW }));
  assertEquals(r.valued, []);
  assertEquals(r.unvalued, { failed: 0, unavailable: 0, no_log: 0, no_value: 1 });
});

Deno.test("a load that throws is retried once; a second throw is `failed` with the read's label", async () => {
  let calls = 0;
  const flaky = (_u: string, _n: string): Promise<ExerciseValues> => {
    calls++;
    if (calls === 1) return Promise.reject(new Error("boom"));
    return Promise.resolve({ logs: [{ day: DAY, nameKey: "squat", isPr: true, setCount: 1, createdAt: "", log: {} as never, value: { value: 100, unit: "kg", loggingType: "weight_reps", statedUnit: null }, text: "100 kg" }], pr: null, valuesAvailable: true, truncated: false });
  };
  const ok = await valueCelebratable([await celebratable("u1", "Squat")], await buildDayMap(NOW), flaky, { retryDelayMs: 1 });
  assertEquals(calls, 2);
  assertEquals(ok.valued.map((v) => v.text), ["100 kg"]);

  const dead = () => Promise.reject(new Error("paged_fetch_bounded[pr_value:summaries]: query failed on page 0"));
  const bad = await valueCelebratable([await celebratable("u1", "Squat")], await buildDayMap(NOW), dead, { retryDelayMs: 1 });
  assertEquals(bad.unvalued.failed, 1);
  assertEquals(bad.failedReads, ["pr_value:summaries"]);
});

Deno.test("unavailable values and a missing log are counted by cause; one load per (user, exercise)", async () => {
  let loads = 0;
  const unavailable = (): Promise<ExerciseValues> => {
    loads++;
    return Promise.resolve({ logs: [], pr: null, valuesAvailable: false, truncated: true });
  };
  const rows = [await celebratable("u1", "Squat"), await celebratable("u1", "squat ")];
  const r = await valueCelebratable(rows, await buildDayMap(NOW), unavailable, { retryDelayMs: 1 });
  assertEquals(loads, 1);
  assertEquals(r.unvalued.unavailable, 2);

  const empty = () => Promise.resolve({ logs: [], pr: null, valuesAvailable: true, truncated: false });
  const r2 = await valueCelebratable([await celebratable("u1", "Squat")], await buildDayMap(NOW), empty);
  assertEquals(r2.unvalued.no_log, 1);
});

Deno.test("planUserPushes: the title and message follow the VALUED rows; a user with none has no push", () => {
  const plan = planUserPushes([
    { user_id: "u1", exercise_id: "Bench Press", text: "82.5 kg" },
    { user_id: "u2", exercise_id: "Squat", text: "110 kg" },
    { user_id: "u2", exercise_id: "Plank", text: "2m" },
    { user_id: "u2", exercise_id: "Treadmill", text: "5.0 km" },
  ]);
  assertEquals(plan.get("u1")?.title, "New PR! 🏆");
  assertEquals(plan.get("u2")?.title, "3 new PRs! 🏆");
  assertEquals(composeMessage("Ana", plan.get("u2")!.prs), "Ana — new PRs: Squat 110 kg, Plank 2m +1 more. Strong session.");
  assert(!plan.has("u3"));
  assertEquals(planUserPushes([]).size, 0);
});

Deno.test("B-pass B5: a run ends failed only when nothing was valued and a load failed twice", () => {
  const u = (o: Partial<Record<"failed" | "unavailable" | "no_log" | "no_value", number>>) =>
    ({ failed: 0, unavailable: 0, no_log: 0, no_value: 0, ...o });
  const v = [{ user_id: "u1", exercise_id: "Squat", text: "120 kg" }];
  assertEquals(valuingFailed({ valued: [], unvalued: u({ failed: 1 }) }), true);
  assertEquals(valuingFailed({ valued: v, unvalued: u({ failed: 3 }) }), false);
  assertEquals(valuingFailed({ valued: [], unvalued: u({ no_value: 2 }) }), false);
  assertEquals(valuingFailed({ valued: [], unvalued: u({}) }), false);
});

Deno.test("B-pass B8: at most 10 read labels in a log line", () => {
  assertEquals(readLabelsLine([]), "none");
  assertEquals(readLabelsLine(["a", "b"]), "a,b");
  const many = Array.from({ length: 13 }, (_, i) => `l${i}`);
  assertEquals(readLabelsLine(many), "l0,l1,l2,l3,l4,l5,l6,l7,l8,l9,+3 more");
});

Deno.test("B-pass C2: the real run's cron status is failed exactly when nothing was valued and a load failed twice", () => {
  const u = (failed: number) => ({ failed, unavailable: 0, no_log: 0, no_value: 0 });
  assertEquals(cronStatusOf({ valued: [], unvalued: u(2) }), "failed");
  assertEquals(cronStatusOf({ valued: [], unvalued: u(0) }), "success");
  assertEquals(cronStatusOf({ valued: [{ user_id: "u", exercise_id: "x", text: "1 kg" }], unvalued: u(2) }), "success");
});
