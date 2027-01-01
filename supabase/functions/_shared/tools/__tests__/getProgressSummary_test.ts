import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { getProgressSummaryTool } from "../progress/getProgressSummary.ts";

Deno.test("getProgressSummary — schema accepts valid period", () => {
  const result = getProgressSummaryTool.schema.safeParse({ periodDays: 30 });
  assertEquals(result.success, true);
});

Deno.test("getProgressSummary — schema rejects period <7", () => {
  const result = getProgressSummaryTool.schema.safeParse({ periodDays: 6 });
  assertEquals(result.success, false);
});

Deno.test("getProgressSummary — schema rejects period >365", () => {
  const result = getProgressSummaryTool.schema.safeParse({ periodDays: 366 });
  assertEquals(result.success, false);
});

Deno.test("getProgressSummary — schema rejects non-integer", () => {
  const result = getProgressSummaryTool.schema.safeParse({ periodDays: 30.5 });
  assertEquals(result.success, false);
});

Deno.test("getProgressSummary — metadata", () => {
  assertEquals(getProgressSummaryTool.tier, "free");
  assertEquals(getProgressSummaryTool.kind, "read");
  assertEquals(getProgressSummaryTool.maxLatencyMs, 6000);
});

// NOTE: handler() integration tests against real Supabase require a seeded
// test DB and are deferred. The shape tests above + manual prod verification
// in A.13 cover the handler.

// ── L1b behavioural tests (handler against a table-backed fake) ──────────────
import { type FakeRpc, fakeSb as baseFakeSb } from "./fake_sb.ts";

// OI-538 Landing 4e-ii-b: adherence reads the week rows through two RPCs; by default the user has none (planned 0).
const noScheduleRpc: FakeRpc = (name) =>
  name === "schedule_day_rows" || name === "schedule_day_bounds" ? { data: [], error: null } : {
    data: null,
    error: { message: `no rpc hook for ${name}` },
  };
const fakeSb = (tables: Parameters<typeof baseFakeSb>[0], opts: Parameters<typeof baseFakeSb>[1] = {}) =>
  baseFakeSb(tables, { rpc: noScheduleRpc, ...opts });
import { workoutLogIdForDate } from "../../uuid_v5.ts";
import { istDatesEnding } from "../../exercise_day.ts";
import { istDateStr } from "../../ist_date.ts";

// deno-lint-ignore no-explicit-any
const mkCtx = (sb: any) => ({ userId: "u1", isPro: false, sb, requestId: "t", readRetryDelayMs: 0 });
const D = istDatesEnding(7); // window of periodDays=7
const today = D[D.length - 1];
const wle = async (date: string, over: Record<string, unknown> = {}) => ({
  id: Math.floor(Math.random() * 1e9),
  user_id: "u1",
  workout_log_id: await workoutLogIdForDate(date),
  exercise_id: "bench",
  set_number: 3,
  is_pr: false,
  completed_at: `${date}T05:00:00Z`,
  deleted_at: null,
  weight_kg: 50,
  reps: 30,
  ...over,
  // OI-538 4e-ii-a1: rows carry `exercise_name` (default: the row's `exercise_id`), which the restore port keys a log by.
  exercise_name: over.exercise_name ?? over.exercise_id ?? "bench",
});

Deno.test("getProgressSummary — superseded summary rows are counted ONCE (volume, PR)", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, set_number: 3, is_pr: true, reps: 30 }),
      await wle(today, { id: 2, set_number: 4, is_pr: false, reps: 40 }),
    ],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 50 * 40); // winner only
  assertEquals(r.volume_estimated, true); // no set rows: the summary row's weight x total reps (4e-ii-a1)
  assertEquals(r.pr_count, 0); // stale PR on the superseded row is dropped
  assertEquals(r.workout_days_logged, 1);
});

Deno.test("getProgressSummary — an edited OLD log (old id, recent completed_at) is outside the window", async () => {
  const old = D[0] > "2026-01-01" ? "2026-01-05" : "2025-01-05";
  const { sb } = fakeSb({
    workout_log_exercises: [await wle(old, { completed_at: `${today}T04:00:00Z` })],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.workout_days_logged, 0);
  assertEquals(r.total_volume_kg, 0);
});

Deno.test("getProgressSummary — a rescheduled-forward log (future id) is dropped", async () => {
  const future = istDatesEnding(1, new Date(Date.now() + 5 * 86400_000))[0];
  const { sb } = fakeSb({
    workout_log_exercises: [await wle(future, { completed_at: `${today}T04:00:00Z` })],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.workout_days_logged, 0);
});

Deno.test("getProgressSummary — more than 1,000 rows are all read (paging)", async () => {
  const rows = [];
  for (let i = 0; i < 1500; i++) {
    rows.push(await wle(today, { id: i + 1, exercise_id: `ex${i}`, weight_kg: 1, reps: 1 }));
  }
  const { sb } = fakeSb({ workout_log_exercises: rows });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 1500); // 1,500 different names: one log each (4e-ii-a1)
  assertEquals(r.volume_estimated, true);
});

Deno.test("getProgressSummary — issues exactly the four parallel reads' tables (no q5)", async () => {
  const { sb, calls, rpcCalls } = fakeSb({});
  await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  const tables = new Set(calls.map((c) => c.table));
  // OI-538 Landing 4c: + user_profile (the target history the app judges a day against), in the same Promise.all.
  // OI-538 4e-ii-a1: + workout_log_sets (the window days' set rows, in the same Promise.all).
  // OI-538 Landing 4e-ii-b: - scheduled_workouts (adherence reads the week rows through the two RPCs), + workout_logs
  // (the earliest log date, the anchor's log half). With no week rows only today is asked, so the cloud-status read of
  // scheduled_workouts still runs, for today alone.
  assertEquals([...tables].sort(), [
    "nutrition_logs", "scheduled_workouts", "user_profile", "weight_logs", "workout_log_exercises", "workout_log_sets",
    "workout_logs",
  ]);
  const sw = calls.filter((c) => c.table === "scheduled_workouts");
  assertEquals(sw.length, 1);
  assertEquals(sw[0].filters.find(([op, col]) => op === "in" && col === "scheduled_date")?.[2], [today]);
  assertEquals([...new Set(rpcCalls.map((c) => c.name))].sort(), ["schedule_day_bounds", "schedule_day_rows"]);
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const setCalls = calls.filter((c) => c.table === "workout_log_sets");
  assertEquals(setCalls.length > 0, true);
  for (const c of setCalls) {
    assertEquals(c.filters.some(([op, col, v]) => op === "eq" && col === "user_id" && v === "u1"), true);
    const ids = c.filters.find(([op, col]) => op === "in" && col === "workout_log_id")?.[2] as string[];
    assertEquals(ids.length, 7); // the 7 window days' v5 ids
    assertEquals(ids.includes(bucket), false); // never the missing-date bucket in the first step
  }
  const wleCalls = calls.filter((c) => c.table === "workout_log_exercises");
  // every wle read selects by id list and tombstone filter, never completed_at
  for (const c of wleCalls) {
    assertEquals(c.filters.some(([op, col]) => op === "in" && col === "workout_log_id"), true);
    assertEquals(c.filters.some(([op, col]) => op === "is" && col === "deleted_at"), true);
    assertEquals(c.filters.some(([, col]) => col === "completed_at"), false);
  }
});

Deno.test("getProgressSummary — a missing-date-bucket row whose IST(completed_at) is outside the window is not counted", async () => {
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, workout_log_id: bucket, completed_at: "2025-01-05T05:00:00Z", weight_kg: 10, reps: 10 }),
      await wle(today, { id: 2, exercise_id: "squat", weight_kg: 20, reps: 10 }),
    ],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 200);
  assertEquals(r.workout_days_logged, 1);
});

Deno.test("getProgressSummary — truncated flag is false on a normal read, true when a read hits its page budget", async () => {
  const { sb } = fakeSb({ workout_log_exercises: [await wle(today)] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.truncated, false);
});

Deno.test("getProgressSummary — a read that exhausts its page budget sets truncated:true", async () => {
  const rows = Array.from({ length: 6 }, (_, i) => ({ id: i + 1, user_id: "u1", date: today, weight_kg: 70 + i }));
  const { sb } = fakeSb({ weight_logs: rows }, { pageCap: 1 }); // 1 row per page, budget 5 pages
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.truncated, true);
});

// ── OI-538 Landing 4c (founder decision 3): calories averaged over COMPLETE days, as Nutrition History judges them ──

const slot = (id: string, date: string, meal_type: string, kcal: number, protein: number) => ({
  id, user_id: "u1", date, rev: 1, meal_type, entries: null,
  total_calories: kcal, total_protein: protein, total_carbs: 100, total_fat: 40, total_fiber: 5,
});
const T2000 = [{ from: "2025-01-01", calories: 2000, protein: 150, carbs: 200, fat: 60, strategy: "balanced", at_ms: 1 }];

Deno.test("4c: avg_daily_calories is over complete days only; partial and today-in-progress days are left out", async () => {
  const { sb } = fakeSb({
    user_profile: [{ user_id: "u1", target_history: T2000 }],
    nutrition_logs: [
      slot("a", D[0], "lunch", 2000, 150), // on target
      slot("b", D[1], "lunch", 2400, 150), // over: complete
      slot("c", D[2], "lunch", 300, 20), // partial (< 25 % of 2000)
      slot("d", today, "lunch", 500, 30), // today: in progress
    ],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.avg_daily_calories, 2200); // (2000 + 2400) / 2; the old rule gave (2000+2400+300+500)/4 = 1300
  assertEquals(r.complete_nutrition_days, 2);
  assertEquals(r.nutrition_log_days, 4);
  assertEquals(r.targets_unavailable, undefined);
});

Deno.test("4c: no complete day -> avg_daily_calories null, not 0", async () => {
  const { sb } = fakeSb({
    user_profile: [{ user_id: "u1", target_history: T2000 }],
    nutrition_logs: [slot("c", D[2], "lunch", 300, 20)],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.avg_daily_calories, null);
  assertEquals(r.complete_nutrition_days, 0);
  assertEquals(r.nutrition_log_days, 1);
});

Deno.test("4c: no target set -> a full day still counts (status logged; the 300 kcal floor)", async () => {
  const { sb } = fakeSb({
    user_profile: [{ user_id: "u1", target_history: null }],
    nutrition_logs: [slot("a", D[0], "lunch", 1800, 90), slot("c", D[1], "lunch", 250, 10)],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.avg_daily_calories, 1800);
  assertEquals(r.complete_nutrition_days, 1);
});

Deno.test("4c: a failed target-history read judges nothing and does not fail the tool", async () => {
  const { sb } = fakeSb({
    user_profile: [{ user_id: "u1", target_history: T2000 }],
    nutrition_logs: [slot("a", D[0], "lunch", 2000, 150)],
    workout_log_exercises: [await wle(today)],
  }, { failTables: ["user_profile"] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.avg_daily_calories, null);
  assertEquals(r.complete_nutrition_days, null);
  assertEquals(r.targets_unavailable, true);
  assertEquals(r.nutrition_log_days, 1);
  assertEquals(r.workout_days_logged, 1); // the rest of the summary stands
  assertEquals(r.adherence_unavailable, true); // 4e-ii-b: the onboarding stamp is the anchor's profile half
  assertEquals(r.workouts_planned, null);
  assertEquals(r.adherence_pct, null);
});

Deno.test("4c staged review F1: a cut nutrition read judges nothing (no complete days, no average)", async () => {
  const slots = ["breakfast", "lunch", "dinner", "snacks"];
  const rows = Array.from({ length: 12 }, (_, i) => slot(`n${i}`, D[i % D.length], slots[i % 4], 2000, 150)); // > 10 pages of 1
  const { sb } = fakeSb({ user_profile: [{ user_id: "u1", target_history: T2000 }], nutrition_logs: rows }, { pageCap: 1 });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.truncated, true);
  assertEquals([r.avg_daily_calories, r.complete_nutrition_days], [null, null]);
  assertEquals(r.targets_unavailable, undefined);
});

// ── OI-538 Landing 4e-ii-a1: volume as the app computes it (the restore port + the per-set sum) ──

const setRow = async (
  date: string,
  exercise_id: string,
  set_number: number,
  weight_kg: unknown,
  reps: unknown,
  wlid?: string,
) => ({
  id: `${date}-${exercise_id}-${set_number}-${Math.random()}`,
  user_id: "u1",
  workout_log_id: wlid ?? await workoutLogIdForDate(date),
  exercise_id,
  set_number,
  weight_kg,
  reps,
});

Deno.test("4e-ii-a1: a pyramid is the sum over its sets (1100), not the row max x total reps (1500)", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [await wle(today, { id: 1, set_number: 2, weight_kg: 100, reps: 15 })],
    workout_log_sets: [await setRow(today, "bench", 1, 100, 5), await setRow(today, "bench", 2, 60, 10)],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 1100);
  assertEquals(r.volume_estimated, undefined);
  assertEquals(r.volume_unavailable, undefined);
});

Deno.test("4e-ii-a1: stale set rows are cut to the summary's set count (3 of 5), as the restore does", async () => {
  const sets = [];
  for (let n = 1; n <= 5; n++) sets.push(await setRow(today, "bench", n, 10, 10));
  const { sb } = fakeSb({ workout_log_exercises: [await wle(today, { id: 1, set_number: 3 })], workout_log_sets: sets });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 300);
});

Deno.test("4e-ii-a1: twin rows of one exercise on one day (exercise_id spellings differ) count once, the restore's winner", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(today, {
        id: 1, exercise_id: "bench", exercise_name: "Bench Press", set_number: 1, completed_at: `${today}T04:00:00Z`,
      }),
      await wle(today, {
        id: 2, exercise_id: "Bench", exercise_name: "bench press ", set_number: 1, completed_at: `${today}T06:00:00Z`,
      }),
    ],
    workout_log_sets: [await setRow(today, "bench", 1, 40, 10), await setRow(today, "Bench", 1, 70, 10)],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 700); // the later completed_at wins the (day, name) key; 400 + 700 would be twice
  assertEquals(r.workout_days_logged, 1);
});

Deno.test("4e-ii-a1: a missing-date-bucket row reads its set rows in a second step, keyed by its exercise_id", async () => {
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb, calls } = fakeSb({
    workout_log_exercises: [await wle(today, { id: 1, workout_log_id: bucket, exercise_id: "squat", set_number: 2 })],
    workout_log_sets: [
      await setRow(today, "squat", 1, 40, 10, bucket),
      await setRow(today, "squat", 2, 40, 8, bucket),
      await setRow(today, "deadlift", 1, 100, 5, bucket), // another exercise in the bucket: not asked for
    ],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 720);
  assertEquals(r.volume_estimated, undefined);
  const bucketCalls = calls.filter((c) =>
    c.table === "workout_log_sets" &&
    c.filters.some(([op, col, v]) => op === "eq" && col === "workout_log_id" && v === bucket)
  );
  assertEquals(bucketCalls.length > 0, true);
  for (const c of bucketCalls) {
    assertEquals(c.filters.find(([op, col]) => op === "in" && col === "exercise_id")?.[2], ["squat"]);
  }
});

Deno.test("4e-ii-a1: no in-window bucket row -> no bucket read", async () => {
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb, calls } = fakeSb({ workout_log_exercises: [await wle(today, { id: 1 })] });
  await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(
    calls.some((c) => c.table === "workout_log_sets" && c.filters.some(([op, , v]) => op === "eq" && v === bucket)),
    false,
  );
});

Deno.test("4e-ii-a1: a bucket row with no set rows is weight x total reps, estimated", async () => {
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, workout_log_id: bucket, exercise_id: "squat", weight_kg: 20, reps: 10 }),
    ],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 200);
  assertEquals(r.volume_estimated, true);
});

Deno.test("4e-ii-a1: bucket rows of one exercise on two days collapse to ONE log (as on the device), two workout days", async () => {
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(D[4], { id: 1, workout_log_id: bucket, exercise_id: "squat", set_number: 1 }),
      await wle(today, { id: 2, workout_log_id: bucket, exercise_id: "squat", set_number: 2 }),
    ],
    workout_log_sets: [
      await setRow(D[4], "squat", 1, 30, 10, bucket),
      await setRow(today, "squat", 1, 50, 10, bucket),
      await setRow(today, "squat", 2, 50, 10, bucket),
    ],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  // The restore keys bucket summaries by `bucket|squat` (one winner: today's, 2 sets) and joins the group's sets from
  // both days, cut to 2 by set_number: the two set-1 rows, 300 + 500.
  assertEquals(r.total_volume_kg, 800);
  assertEquals(r.workout_days_logged, 2);
});

Deno.test("4e-ii-a1: a failed first-step set read -> total_volume_kg null + volume_unavailable; every other number stands", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [await wle(today, { id: 1, is_pr: true })],
    workout_log_sets: [await setRow(today, "bench", 1, 100, 5)],
  }, {
    failIf: (c) =>
      c.table === "workout_log_sets" && c.filters.some(([op, col]) => op === "in" && col === "workout_log_id"),
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, null);
  assertEquals(r.volume_unavailable, true);
  assertEquals(r.volume_estimated, undefined);
  assertEquals(r.workout_days_logged, 1);
  assertEquals(r.pr_count, 1);
  assertEquals(r.truncated, false);
});

Deno.test("4e-ii-a1: a failed bucket-step set read -> total_volume_kg null + volume_unavailable", async () => {
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, workout_log_id: bucket, exercise_id: "squat" }),
      await wle(today, { id: 2, exercise_id: "bench" }),
    ],
  }, {
    failIf: (c) =>
      c.table === "workout_log_sets" &&
      c.filters.some(([op, col, v]) => op === "eq" && col === "workout_log_id" && v === bucket),
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, null);
  assertEquals(r.volume_unavailable, true);
  assertEquals(r.workout_days_logged, 1);
});

Deno.test("4e-ii-a1: a set read cut at its page budget -> volume unavailable (never a lower bound), truncated unchanged", async () => {
  const sets = [];
  for (let n = 1; n <= 11; n++) sets.push(await setRow(today, "bench", n, 10, 10));
  const { sb } = fakeSb(
    { workout_log_exercises: [await wle(today, { id: 1, set_number: 11 })], workout_log_sets: sets },
    { pageCap: 1 },
  );
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, null);
  assertEquals(r.volume_unavailable, true);
  assertEquals(r.truncated, false);
});

Deno.test("4e-ii-a1: a 365-day period with daily training (25 sets a day) reads every set inside the budget", async () => {
  const days = istDatesEnding(365);
  const summaries = [];
  const sets = [];
  for (const d of days) {
    const wlid = await workoutLogIdForDate(d);
    summaries.push(await wle(d, { id: `${d}-s`, set_number: 25, weight_kg: 10, reps: 250 }));
    for (let n = 1; n <= 25; n++) sets.push(await setRow(d, "bench", n, 10, 10, wlid));
  }
  const { sb, calls } = fakeSb({ workout_log_exercises: summaries, workout_log_sets: sets });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 365 });
  assertEquals(r.total_volume_kg, 365 * 25 * 100);
  assertEquals(r.volume_unavailable, undefined);
  assertEquals(r.volume_estimated, undefined);
  const setCalls = calls.filter((c) => c.table === "workout_log_sets").length;
  console.log(`[4e-ii-a1] 365-day set read: ${setCalls} calls`);
  assertEquals(setCalls <= 4 * 10, true); // 4 day-id chunks, 10 pages each at most
});

Deno.test("4e-ii-a1 B-pass A-F1: a bucket row with an unreadable completed_at is valued from its set rows", async () => {
  // The restore places it on today; resolveDay leaves it out of the live rows, so the bucket keys must come from
  // every summary row, else its set rows are never read and the row is valued weight x total reps (estimated).
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, workout_log_id: bucket, exercise_id: "squat", set_number: 2, completed_at: "garbage" }),
    ],
    workout_log_sets: [await setRow(today, "squat", 1, 40, 10, bucket), await setRow(today, "squat", 2, 40, 8, bucket)],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, 720);
  assertEquals(r.volume_estimated, undefined);
});

Deno.test("4e-ii-a1 B-pass A-F2: a throw inside the volume fold is volume unavailable, never the whole tool", async () => {
  const bad = await setRow(today, "bench", 1, 10, 10);
  Object.defineProperty(bad, "weight_kg", {
    enumerable: true,
    get() {
      throw new Error("boom");
    },
  });
  const { sb } = fakeSb({
    workout_log_exercises: [await wle(today, { id: 1, set_number: 1 })],
    workout_log_sets: [bad],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.total_volume_kg, null);
  assertEquals(r.volume_unavailable, true);
  assertEquals(r.workout_days_logged, 1);
});

// ── OI-538 Landing 4e-ii-a2-i: weight change by the app's rule (Nutrition History `weightChangeOver`) ──

const daysBefore = (day: string, n: number) => {
  const t = Date.UTC(+day.slice(0, 4), +day.slice(5, 7) - 1, +day.slice(8, 10)) - n * 86400000;
  return istDateStr(new Date(t)); // 00:00 UTC of a day is 05:30 IST of the same day
};
const wlog = (id: number, date: string, weight_kg: unknown, user_id = "u1") => ({ id, user_id, date, weight_kg });

Deno.test("4e-ii-a2-i: the change is measured from the last weigh-in BEFORE the period (any age), named by its day", async () => {
  const anchorDay = daysBefore(D[0], 40);
  const { sb } = fakeSb({
    weight_logs: [wlog(1, daysBefore(D[0], 90), 90), wlog(2, anchorDay, 80), wlog(3, D[2], 79.2), wlog(4, today, 78.6)],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.weight_change_kg, -1.4); // 78.6 - 80, one decimal
  assertEquals(r.weight_change_text, "−1.4 kg");
  assertEquals(r.weight_change_since, anchorDay);
  assertEquals(r.weight_logs_count, 2); // the anchor is never counted
});

Deno.test("4e-ii-a2-i: no earlier weigh-in: first to last inside, no since day", async () => {
  const { sb } = fakeSb({ weight_logs: [wlog(1, D[1], 80), wlog(2, today, 79.75)] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.weight_change_kg, -0.3); // -0.25 rounds away from zero, as the app does
  assertEquals(r.weight_change_text, "−0.3 kg");
  assertEquals(r.weight_change_since, undefined);
});

Deno.test("4e-ii-a2-i: one weigh-in and none earlier: no change can be stated (null, a dash)", async () => {
  const { sb } = fakeSb({ weight_logs: [wlog(1, today, 79)] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.weight_change_kg, null);
  assertEquals(r.weight_change_text, "—");
  assertEquals(r.weight_logs_count, 1);
});

Deno.test("4e-ii-a2-i: an exact 0 is 0 and 0.0 kg (never -0)", async () => {
  const { sb } = fakeSb({ weight_logs: [wlog(1, daysBefore(D[0], 3), 80), wlog(2, today, 79.96)] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.weight_change_kg, 0);
  assertEquals(Object.is(r.weight_change_kg, -0), false);
  assertEquals(r.weight_change_text, "0.0 kg");
});

Deno.test("4e-ii-a2-i: same-day rows count as one weigh-in day", async () => {
  const { sb } = fakeSb({ weight_logs: [wlog(1, D[1], 80), wlog(2, D[1], 79.5), wlog(3, today, 79)] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.weight_logs_count, 2);
});

Deno.test("4e-ii-a2-i: a non-positive earlier row is never the anchor; the next valid one is", async () => {
  const good = daysBefore(D[0], 20);
  const { sb } = fakeSb({ weight_logs: [wlog(1, good, 81), wlog(2, daysBefore(D[0], 2), 0), wlog(3, today, 80)] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.weight_change_since, good);
  assertEquals(r.weight_change_kg, -1);
});

Deno.test("4e-ii-a2-i: another user's earlier weigh-in is never the anchor", async () => {
  const { sb } = fakeSb({ weight_logs: [wlog(1, daysBefore(D[0], 1), 95, "u2"), wlog(2, today, 80)] });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.weight_change_kg, null);
  assertEquals(r.weight_change_since, undefined);
});

Deno.test("4e-ii-a2-i: a failed anchor read throws (Unit C), never a change measured without it", async () => {
  const { sb } = fakeSb(
    { weight_logs: [wlog(1, D[1], 80), wlog(2, today, 79)] },
    { failIf: (c) => c.table === "weight_logs" && c.filters.some(([op]) => op === "lt") },
  );
  let threw = false;
  try {
    await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  } catch (e) {
    threw = e instanceof Error && e.message.includes("weight anchor query failed");
  }
  assertEquals(threw, true);
});

Deno.test("4e-ii-a2-i: a window read cut by its page budget states no change", async () => {
  const rows = Array.from({ length: 6 }, (_, i) => wlog(i + 1, D[i], 70 + i));
  const { sb } = fakeSb({ weight_logs: rows }, { pageCap: 1 });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.truncated, true);
  assertEquals(r.weight_change_kg, null);
  assertEquals(r.weight_change_text, "—");
});

Deno.test("OI-602: pr_count counts PRs as the app does, one per exercise per day (two exercises on one day = 2)", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, exercise_id: "bench", is_pr: true }),
      await wle(today, { id: 2, exercise_id: "squat", is_pr: true }),
      await wle(today, { id: 3, exercise_id: "row", is_pr: false }),
    ],
  });
  const r = await getProgressSummaryTool.handler!(mkCtx(sb), { periodDays: 7 });
  assertEquals(r.workout_days_logged, 1);
  assertEquals(r.pr_count, 2);
});

Deno.test("OI-602 (B-pass F2): the PR is keyed by the exercise NAME, and only a true flag counts", async () => {
  // two summary rows of one exercise name under different ids on one day: the app keys a PR by name, so one PR
  const sameName = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, exercise_id: "bench-a", exercise_name: "Bench Press", is_pr: true }),
      await wle(today, { id: 2, exercise_id: "bench-b", exercise_name: "bench press ", is_pr: true }),
    ],
  });
  assertEquals((await getProgressSummaryTool.handler!(mkCtx(sameName.sb), { periodDays: 7 })).pr_count, 1);
  // a null flag is not a PR (only `true` is)
  const nullFlag = fakeSb({
    workout_log_exercises: [
      await wle(today, { id: 1, exercise_id: "bench", is_pr: null }),
      await wle(today, { id: 2, exercise_id: "squat", is_pr: true }),
    ],
  });
  assertEquals((await getProgressSummaryTool.handler!(mkCtx(nullFlag.sb), { periodDays: 7 })).pr_count, 1);
});
