import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { getExerciseHistoryTool } from "../progress/getExerciseHistory.ts";

Deno.test("getExerciseHistory — schema accepts valid args", () => {
  const result = getExerciseHistoryTool.schema.safeParse({
    exerciseId: "Bench Press",
    weeks: 4,
  });
  assertEquals(result.success, true);
});

Deno.test("getExerciseHistory — schema accepts max weeks (52)", () => {
  const result = getExerciseHistoryTool.schema.safeParse({
    exerciseId: "Squat",
    weeks: 52,
  });
  assertEquals(result.success, true);
});

Deno.test("getExerciseHistory — schema rejects weeks < 1", () => {
  const result = getExerciseHistoryTool.schema.safeParse({
    exerciseId: "Squat",
    weeks: 0,
  });
  assertEquals(result.success, false);
});

Deno.test("getExerciseHistory — schema rejects weeks > 52", () => {
  const result = getExerciseHistoryTool.schema.safeParse({
    exerciseId: "Squat",
    weeks: 53,
  });
  assertEquals(result.success, false);
});

Deno.test("getExerciseHistory — schema rejects non-integer weeks", () => {
  const result = getExerciseHistoryTool.schema.safeParse({
    exerciseId: "Squat",
    weeks: 4.5,
  });
  assertEquals(result.success, false);
});

Deno.test("getExerciseHistory — schema rejects empty exerciseId", () => {
  const result = getExerciseHistoryTool.schema.safeParse({
    exerciseId: "",
    weeks: 4,
  });
  assertEquals(result.success, false);
});

Deno.test("getExerciseHistory — schema requires both fields", () => {
  const noWeeks = getExerciseHistoryTool.schema.safeParse({
    exerciseId: "Bench Press",
  });
  assertEquals(noWeeks.success, false);
  const noId = getExerciseHistoryTool.schema.safeParse({ weeks: 4 });
  assertEquals(noId.success, false);
});

Deno.test("getExerciseHistory — metadata", () => {
  assertEquals(getExerciseHistoryTool.tier, "free"); // founder decision 1 (OI-538 Landing 4e-iii)
  assertEquals(getExerciseHistoryTool.kind, "read");
  assertEquals(getExerciseHistoryTool.family, "progress");
  assertEquals(getExerciseHistoryTool.maxLatencyMs, 4000);
});

// NOTE: handler() integration tests against real Supabase require a seeded
// test DB and are deferred. The shape tests above + manual prod verification
// in D.8 cover the handler.

// ── L1b behavioural tests ────────────────────────────────────────────────────
import { fakeSb } from "./fake_sb.ts";
import { workoutLogIdForDate } from "../../uuid_v5.ts";
import { istDatesEnding } from "../../exercise_day.ts";

// deno-lint-ignore no-explicit-any
const mkCtx = (sb: any) => ({ userId: "u1", isPro: true, sb, requestId: "t" });
import { prDayLabel } from "../../pr_journey.ts";
const W = istDatesEnding(28);
const row = async (date: string, over: Record<string, unknown> = {}) => ({
  id: Math.floor(Math.random() * 1e9),
  user_id: "u1",
  workout_log_id: await workoutLogIdForDate(date),
  exercise_id: "Bench Press",
  exercise_name: "Bench Press",
  set_number: 3,
  is_pr: false,
  completed_at: `${date}T05:00:00Z`,
  created_at: `${date}T05:00:00Z`,
  deleted_at: null,
  weight_kg: 60,
  reps: 30,
  ...over,
});

// OI-538 4e-ii-a1: no set rows -> the summary row's weight x total reps (not x sets), marked estimated.
Deno.test("getExerciseHistory — no set rows: volume is weight × TOTAL reps, estimated, and the field is total_reps", async () => {
  const { sb } = fakeSb({ workout_log_exercises: [await row(W[27], { id: 1 })] });
  const r = await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "bench press", weeks: 4 });
  assertEquals(r.history[0].total_reps, 30);
  assertEquals(r.history[0].total_volume_kg, 1800);
  assertEquals(r.history[0].volume_estimated, true);
  assertEquals("reps" in r.history[0], false);
});

Deno.test("getExerciseHistory — chronological by resolved day even when row ids sort in reverse", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row(W[26], { id: 900, weight_kg: 60 }), // earlier day, larger id
      await row(W[27], { id: 5, weight_kg: 70 }), // later day, smaller id
    ],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.current_weight_kg, 70);
  assertEquals(r.weight_change_kg, 10);
});

async function getExerciseHistory(sb: unknown) {
  return await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "Bench Press", weeks: 4 });
}

Deno.test("getExerciseHistory — a superseded row is dropped and its PR is not counted", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row(W[27], { id: 1, set_number: 3, is_pr: true }),
      await row(W[27], { id: 2, set_number: 4, is_pr: false }),
    ],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.total_sessions, 1);
  assertEquals(r.pr_count, 0);
});

Deno.test("getExerciseHistory — an edited old log is attributed to its own day (outside window => excluded)", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2025-01-05", { id: 1, completed_at: `${W[27]}T04:00:00Z` }),
    ],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.total_sessions, 0);
});

Deno.test("getExerciseHistory — a 23:50-IST row stays on its IST day", async () => {
  // 23:50 IST on W[27] = 18:20Z same date
  const { sb } = fakeSb({
    workout_log_exercises: [await row(W[27], { id: 1, completed_at: `${W[27]}T18:20:00Z` })],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.history[0].date, W[27]);
});

Deno.test("getExerciseHistory — a missing-date-bucket row (selected with the window ids) is attributed by IST(completed_at) and DROPPED when outside the window", async () => {
  const { MISSING_DATE_BUCKET_ID_PROMISE } = await import("../../exercise_day.ts");
  const bucket = await MISSING_DATE_BUCKET_ID_PROMISE;
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row(W[27], { id: 1, workout_log_id: bucket, completed_at: "2025-01-05T05:00:00Z" }), // far outside
      await row(W[26], { id: 2, workout_log_id: bucket, completed_at: `${W[26]}T05:00:00Z` }), // inside
    ],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.total_sessions, 1);
  assertEquals(r.history[0].date, W[26]);
});

// OI-507: the model-supplied exercise id reaches an `ilike`; a wildcard must be escaped.
Deno.test("getExerciseHistory — % in the exercise id is escaped before the ilike (OI-507)", async () => {
  const { sb, calls } = fakeSb({ workout_log_exercises: [await row(W[27], { id: 1 })] });
  const r = await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "%", weeks: 4 });
  assertEquals(r.history.length, 0);
  const values = calls
    .filter((c) => c.table === "workout_log_exercises")
    .flatMap((c) => c.filters.filter(([op, col]) => op === "ilike" && col === "exercise_id").map(([, , v]) => v));
  assertEquals(values.length > 0, true, "no ilike on exercise_id was recorded");
  for (const v of values) assertEquals(v, "\\%");
});

// ── OI-538 Landing 4e-i-a: each session valued by the app's PR rule ───────────────────────────────────────────────

Deno.test("getExerciseHistory — a bodyweight session is valued in reps and the weight fields are null", async () => {
  const bw = { exercise_id: "Push Up", exercise_name: "Push Up", logging_type: "bodyweight_reps", weight_kg: 0 };
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row(W[20], { id: 1, ...bw, set_number: 1, reps: 15 }),
      await row(W[27], { id: 2, ...bw, set_number: 1, reps: 22, is_pr: true }),
    ],
  });
  const r = await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "Push Up", weeks: 4 });
  assertEquals(r.history.map((h) => h.text), ["15 reps", "22 reps"]);
  assertEquals([r.best_weight_kg, r.current_weight_kg, r.weight_change_kg], [null, null, null]);
  assertEquals([r.best_in_window_text, r.best_in_window_date], ["22 reps", W[27]]);
  // OI-603: the app's journey line (first log to the standing PR), not a first-vs-latest comparison of the window.
  assertEquals(r.notes.includes(`First log ${prDayLabel(W[20])}: 15 reps · now 22 reps`), true);
  assertEquals(r.notes.some((n) => n.startsWith("Progression:")), false);
});

Deno.test("getExerciseHistory — the best in the window counts every session; the PR is all-time", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2025-06-01", { id: 1, weight_kg: 120 }), // outside the window: the app's PR
      await row(W[10], { id: 2, weight_kg: 90, is_pr: false }), // the window's best, not flagged
      await row(W[27], { id: 3, weight_kg: 80, is_pr: true }),
    ],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.total_sessions, 2);
  assertEquals([r.best_in_window_value, r.best_in_window_date], [90, W[10]]);
  assertEquals([r.pr_text, r.pr_date], ["120 kg", "2025-06-01"]);
});

Deno.test("getExerciseHistory — a failed set read keeps the sessions, flags and counts, with no value", async () => {
  const { sb } = fakeSb(
    { workout_log_exercises: [await row(W[26], { id: 1, is_pr: true }), await row(W[27], { id: 2 })] },
    { failTables: ["workout_log_sets"] },
  );
  const r = await getExerciseHistory(sb);
  assertEquals(r.pr_values_unavailable, true);
  assertEquals(r.history.map((h) => [h.date, h.is_pr, h.value, h.text]), [[W[26], true, null, null], [W[27], false, null, null]]);
  assertEquals([r.total_sessions, r.pr_count, r.best_in_window_value, r.pr_value], [2, 1, null, null]);
  assertEquals(r.current_weight_kg, 60);
  // OI-538 4e-ii-a1: volume is not given either (never the summary fallback when the values could not be read).
  assertEquals(r.history.map((h) => h.total_volume_kg), [null, null]);
  assertEquals(r.best_volume_kg, null);
  assertEquals(r.history.some((h) => "volume_estimated" in h), false);
});

Deno.test("getExerciseHistory — an empty window still reports the app's PR", async () => {
  const { sb } = fakeSb({ workout_log_exercises: [await row("2025-06-01", { id: 1, weight_kg: 120 })] });
  const r = await getExerciseHistory(sb);
  assertEquals(r.total_sessions, 0);
  assertEquals([r.best_in_window_value, r.pr_text], [null, "120 kg"]);
});

Deno.test("getExerciseHistory — B-pass B4: a cut read with no session in the window never says there is none", async () => {
  const rows = [];
  for (let i = 1; i <= 10; i++) rows.push(await row(`2025-01-${String(i).padStart(2, "0")}`, { id: i }));
  rows.push(await row(W[27], { id: 11 })); // beyond the 10 one-row pages
  const { sb } = fakeSb({ workout_log_exercises: rows }, { pageCap: 1 });
  const r = await getExerciseHistory(sb);
  assertEquals([r.total_sessions, r.pr_values_unavailable], [0, true]);
  assertEquals(r.notes.length, 1);
  assertEquals(r.notes[0].startsWith('The read limit was reached before every log of "Bench Press" was read'), true);
  assertEquals(r.notes.some((x) => x.startsWith("No history")), false);
});

// ── OI-538 Landing 4e-ii-a1: the app's volume rule (the sum over the session's sets) ─────────────────────────────

const setOf = async (date: string, set_number: number, weight_kg: number, reps: number, exercise_id = "Bench Press") => ({
  id: `${date}-${set_number}`,
  user_id: "u1",
  workout_log_id: await workoutLogIdForDate(date),
  exercise_id,
  set_number,
  weight_kg,
  reps,
  completed_at: `${date}T05:00:00Z`,
});

Deno.test("getExerciseHistory — 4e-ii-a1: a pyramid session's volume is the sum over its sets, exact; best_volume_kg the max", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row(W[26], { id: 1, set_number: 2, weight_kg: 100, reps: 15 }),
      await row(W[27], { id: 2, set_number: 1, weight_kg: 80, reps: 10 }),
    ],
    workout_log_sets: [await setOf(W[26], 1, 100, 5), await setOf(W[26], 2, 60, 10), await setOf(W[27], 1, 80, 10)],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.history.map((h) => h.total_volume_kg), [1100, 800]); // the old rule gave 100 x 15 = 1500
  assertEquals(r.history.some((h) => "volume_estimated" in h), false);
  assertEquals(r.best_volume_kg, 1100);
});

Deno.test("getExerciseHistory — 4e-ii-a1: a cut summary read gives no volume (all null, best null)", async () => {
  const rows = [];
  for (let i = 1; i <= 10; i++) rows.push(await row(W[i], { id: i }));
  rows.push(await row(W[27], { id: 11 }));
  const { sb } = fakeSb({ workout_log_exercises: rows }, { pageCap: 1 });
  const r = await getExerciseHistory(sb);
  assertEquals(r.pr_values_unavailable, true);
  assertEquals(r.history.length > 0, true);
  assertEquals(r.history.every((h) => h.total_volume_kg === null), true);
  assertEquals(r.best_volume_kg, null);
});

Deno.test("getExerciseHistory — OI-603: the journey line covers ALL history: a first log before the window, a dip inside it", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2025-06-01", { id: 1, weight_kg: 60 }), // before the window: the first log
      await row(W[5], { id: 2, weight_kg: 100 }), // the standing PR
      await row(W[20], { id: 3, weight_kg: 80 }), // a lighter last day
    ],
  });
  const r = await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "Bench Press", weeks: 4 });
  assertEquals(r.total_sessions, 2);
  assertEquals(r.notes.includes("First log 1 Jun: 60 kg · now 100 kg"), true);
});

Deno.test("getExerciseHistory — OI-603: an empty window still gets the journey line", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2025-06-01", { id: 1, weight_kg: 60 }),
      await row("2025-06-08", { id: 2, weight_kg: 70 }),
    ],
  });
  const r = await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "Bench Press", weeks: 4 });
  assertEquals(r.total_sessions, 0);
  assertEquals(r.notes.includes("First log 1 Jun: 60 kg · now 70 kg"), true);
  // B-pass F5: with a journey the exercise has history, so no "check the spelling" advice beside it
  assertEquals(r.notes.some((n) => n.includes("Check the spelling")), false);
  assertEquals(r.notes.some((n) => n.includes("it was logged before that")), true);
});

Deno.test("getExerciseHistory — an exercise never logged keeps the spelling advice and gets no journey line", async () => {
  const { sb } = fakeSb({ workout_log_exercises: [] });
  const r = await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "Bench Press", weeks: 4 });
  assertEquals(r.notes.some((n) => n.includes("Check the spelling")), true);
  assertEquals(r.notes.some((n) => n.startsWith("First log")), false);
});

// OI-731: the kilos of an assisted machine are its help.
Deno.test("getExerciseHistory: an assisted lift has no best and no change, and says what its kilos are", async () => {
  const over = { exercise_id: "Assisted Pull Up", exercise_name: "Assisted Pull Up", logging_type: "weight_reps" };
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row(W[13], { id: 5, weight_kg: 45, ...over }),
      await row(W[20], { id: 1, weight_kg: 50, ...over }),
      await row(W[27], { id: 2, weight_kg: 60, ...over }),
    ],
    // The summary row holds the most help of the day, here the warm-up; the hardest set is the least above 0.
    workout_log_sets: [
      await setOf(W[20], 1, 50, 10, "Assisted Pull Up"),
      await setOf(W[20], 2, 45, 8, "Assisted Pull Up"),
      await setOf(W[27], 1, 60, 12, "Assisted Pull Up"),
      await setOf(W[27], 2, 40, 8, "Assisted Pull Up"),
      await setOf(W[27], 3, 0, 5, "Assisted Pull Up"),
    ],
  });
  const r = await getExerciseHistoryTool.handler!(mkCtx(sb), { exerciseId: "Assisted Pull Up", weeks: 4 });
  assertEquals([r.total_sessions, r.current_weight_kg, r.best_weight_kg, r.weight_change_kg], [3, 40, null, null]);
  // A day whose sets are not known says nothing, never the most help.
  assertEquals(r.history.map((h) => h.weight_kg), [null, 45, 40]);
  assertEquals([r.pr_value, r.best_in_window_value], [null, null]);
  assertEquals(r.notes.filter((n) => n.includes("less help is harder")).length, 1);

  // Logged by its reps alone, as the library's band-assisted lifts: a normal lift.
  const byReps = { exercise_id: "Band Assisted Dip", exercise_name: "Band Assisted Dip", logging_type: "bodyweight_reps" };
  const reps = fakeSb({ workout_log_exercises: [await row(W[27], { id: 4, weight_kg: null, ...byReps })] });
  const r2 = await getExerciseHistoryTool.handler!(mkCtx(reps.sb), { exerciseId: "Band Assisted Dip", weeks: 4 });
  assertEquals(r2.total_sessions, 1);
  assertEquals(r2.notes.filter((n) => n.includes("less help")).length, 0);

  const plain = fakeSb({ workout_log_exercises: [await row(W[27], { id: 3, logging_type: "weight_reps" })] });
  const p = await getExerciseHistory(plain.sb);
  assertEquals(p.best_weight_kg, 60);
  assertEquals(p.notes.filter((n) => n.includes("less help")).length, 0);
});

// OI-761: an own exercise whose type was changed. Kilos are never compared with reps.
Deno.test("getExerciseHistory — reps first, kilos later: no rise from 0 kg, the best in the latest unit, and a note", async () => {
  // A stray load on a reps row is no weight lifted.
  const reps = { logging_type: "bodyweight_reps", weight_kg: 90, set_number: 1, reps: 30 };
  const kilos = { logging_type: "weight_reps", set_number: 1, reps: 8 };
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row(W[18], { id: 1, ...reps, is_pr: true }),
      await row(W[22], { id: 2, ...kilos, weight_kg: 20 }),
      await row(W[27], { id: 3, ...kilos, weight_kg: 22.5 }),
    ],
  });
  const r = await getExerciseHistory(sb);
  assertEquals(r.weight_change_kg, 2.5);
  assertEquals(r.best_weight_kg, 22.5);
  assertEquals([r.best_in_window_text, r.pr_text], ["22.5 kg", "22.5 kg"]);
  assertEquals(r.history.map((h) => h.text), ["30 reps", "20 kg", "22.5 kg"]);
  assertEquals(r.notes.filter((n) => n.includes("different units (kg, reps)") && n.includes("in the latest one, kg")).length, 1);

  // Kilos first, reps last: no load to speak of now, and the best is in reps.
  const back = fakeSb({
    workout_log_exercises: [await row(W[18], { id: 1, ...kilos, weight_kg: 40 }), await row(W[27], { id: 2, ...reps })],
  });
  const b = await getExerciseHistory(back.sb);
  assertEquals([b.weight_change_kg, b.best_weight_kg, b.current_weight_kg], [null, null, null]);
  assertEquals(b.best_in_window_text, "30 reps");
});

Deno.test("getExerciseHistory — one unit in the window: no note about units, whatever came before it", async () => {
  const { sb } = fakeSb({ workout_log_exercises: [await row("2025-01-05", { id: 9, logging_type: "bodyweight_reps", set_number: 1, reps: 30 }), await row(W[20], { id: 1 }), await row(W[27], { id: 2, weight_kg: 65 })] });
  const r = await getExerciseHistory(sb);
  assertEquals(r.weight_change_kg, 5);
  assertEquals(r.notes.some((n) => n.includes("different units")), false);
});
