import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { getPRTimelineTool } from "../progress/getPRTimeline.ts";
import { fakeSb } from "./fake_sb.ts";
import { istDateStr } from "../../ist_date.ts";
import { workoutLogIdForDate } from "../../uuid_v5.ts";

// deno-lint-ignore no-explicit-any
const mkCtx = (sb: any) => ({ userId: "u1", isPro: false, sb, requestId: "t" });
let n = 1;
const row = async (date: string, over: Record<string, unknown> = {}) => ({
  id: n++,
  user_id: "u1",
  workout_log_id: await workoutLogIdForDate(date),
  exercise_id: "Deadlift",
  exercise_name: "Deadlift",
  set_number: 3,
  is_pr: true,
  completed_at: `${date}T05:00:00Z`,
  created_at: `${date}T05:00:00Z`,
  deleted_at: null,
  weight_kg: 100,
  reps: 15,
  logging_type: "weight_reps",
  duration_seconds: null,
  distance_km: null,
  ...over,
});

Deno.test("getPRTimeline — a stale PR on a superseded row is not listed (dedupe BEFORE is_pr filter)", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2026-09-01", { set_number: 3, is_pr: true }),
      await row("2026-09-01", { set_number: 4, is_pr: false }),
    ],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "deadlift" });
  assertEquals(r.pr_count, 0);
});

Deno.test("getPRTimeline — an edited-old-log PR is dated to its OWN day, even with a past `to`", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2026-03-10", { completed_at: "2026-10-05T04:00:00Z" }),
    ],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift", to: "2026-03-31" });
  assertEquals(r.pr_count, 1);
  assertEquals(r.prs[0].date, "2026-03-10");
  const r2 = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift", from: "2026-04-01" });
  assertEquals(r2.pr_count, 0);
});

Deno.test("getPRTimeline — sorted by resolved day desc BEFORE the cap; edited old row is not 'latest'", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2026-01-05", { completed_at: "2026-10-06T04:00:00Z", weight_kg: 80 }),
      await row("2026-09-05", { weight_kg: 120 }),
    ],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.latest_pr_date, "2026-09-05");
  assertEquals(r.first_pr_date, "2026-01-05");
  assertEquals(r.prs[0].value, 120);
  assertEquals(r.prs[0].text, "120 kg");
});

Deno.test("getPRTimeline — more than 50 PRs: 50 most recent returned, truncated, pr_count over all", async () => {
  const rows = [];
  for (let i = 0; i < 60; i++) {
    const d = istDateStr(new Date(Date.UTC(2026, 0, 1 + i)));
    rows.push(await row(d, { weight_kg: 50 + i }));
  }
  const { sb } = fakeSb({ workout_log_exercises: rows });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.prs.length, 50);
  assertEquals(r.pr_count, 60);
  assertEquals(r.truncated, true);
  assertEquals(r.first_pr_date, "2026-01-01");
  assertEquals(r.prs[0].date, "2026-03-01");
});

Deno.test("getPRTimeline — rows over the 1,000-row page cap are all read (1,100 distinct days)", async () => {
  const rows = [];
  for (let i = 0; i < 1100; i++) {
    const d = istDateStr(new Date(Date.UTC(2023, 0, 1 + i)));
    rows.push(await row(d, { weight_kg: 1 }));
  }
  const { sb } = fakeSb({ workout_log_exercises: rows });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.pr_count, 1100);
  assertEquals(r.first_pr_date, "2023-01-01");
});

Deno.test("getPRTimeline — each event is the app's value and text (sets win over the summary); no weight fields", async () => {
  const d = "2026-09-01";
  const wl = await workoutLogIdForDate(d);
  const { sb } = fakeSb({
    workout_log_exercises: [await row(d, { weight_kg: 90 })],
    workout_log_sets: [
      { id: 1, user_id: "u1", workout_log_id: wl, exercise_id: "Deadlift", set_number: 1, weight_kg: 140, reps: 3, completed_at: `${d}T05:00:00Z`, created_at: `${d}T05:00:00Z` },
      { id: 2, user_id: "u1", workout_log_id: wl, exercise_id: "Deadlift", set_number: 2, weight_kg: 120, reps: 5, completed_at: `${d}T05:00:00Z`, created_at: `${d}T05:00:00Z` },
    ],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.prs[0], { date: d, value: 140, unit: "kg", text: "140 kg", sets: 3 });
  for (const k of ["weight_kg", "total_reps", "logging_type", "duration_seconds", "distance_km"]) {
    assertEquals(k in r.prs[0], false, k);
  }
  assertEquals("best_weight_kg" in r, false);
});

Deno.test("getPRTimeline — a bodyweight PR is reps, a timed PR is time (never a weight of 0)", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2026-09-01", { exercise_id: "Push Up", exercise_name: "Push Up", logging_type: "bodyweight_reps", set_number: 1, reps: 20, weight_kg: 0 }),
      await row("2026-09-02", { exercise_id: "Plank", exercise_name: "Plank", logging_type: "timed", set_number: 1, reps: 0, weight_kg: 0, duration_seconds: 90 }),
    ],
  });
  const p = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Push Up" });
  assertEquals(p.prs[0].text, "20 reps");
  assertEquals(p.pr_text, "20 reps");
  const t = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Plank" });
  assertEquals(t.prs[0].text, "1m 30s");
});

Deno.test("getPRTimeline — a flagged seconds-only cardio day of a km exercise has no value (the app's km rule)", async () => {
  const cardio = { exercise_id: "Treadmill", exercise_name: "Treadmill", logging_type: "cardio", set_number: 1, reps: 0, weight_kg: 0 };
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2026-09-01", { ...cardio, distance_km: 5, duration_seconds: 1800, is_pr: false }),
      await row("2026-09-02", { ...cardio, duration_seconds: 1500, is_pr: true }),
    ],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Treadmill" });
  assertEquals(r.prs.length, 1);
  assertEquals(r.prs[0].value, null);
  assertEquals(r.prs[0].text, null);
  assertEquals(r.best_in_range_text, null);
  // The app's all-time PR counts every log, flagged or not: the 5 km day.
  assertEquals([r.pr_text, r.pr_date], ["5.0 km", "2026-09-01"]);
});

Deno.test("getPRTimeline — best_in_range covers every PR in range, not only the 50 listed; ties keep the earlier day", async () => {
  const rows = [];
  for (let i = 0; i < 60; i++) {
    const d = istDateStr(new Date(Date.UTC(2026, 0, 1 + i)));
    rows.push(await row(d, { weight_kg: i < 2 ? 200 : 100 }));
  }
  const { sb } = fakeSb({ workout_log_exercises: rows });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.prs.length, 50);
  assertEquals([r.best_in_range_text, r.best_in_range_date], ["200 kg", "2026-01-01"]);
});

Deno.test("getPRTimeline — a failed set read lists the PR dates with no value and says so", async () => {
  const { sb } = fakeSb(
    { workout_log_exercises: [await row("2026-09-01"), await row("2026-09-08", { weight_kg: 110 })] },
    { failTables: ["workout_log_sets"] },
  );
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.pr_values_unavailable, true);
  assertEquals(r.pr_count, 2);
  assertEquals(r.prs.map((p) => [p.date, p.value, p.text]), [["2026-09-08", null, null], ["2026-09-01", null, null]]);
  assertEquals([r.pr_value, r.best_in_range_value], [null, null]);
  assertEquals(r.notes.some((n) => n.includes("could not be read")), true);
});

Deno.test("getPRTimeline — OI-603: the trend note is the app's journey line, first log to the standing PR", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [await row("2026-09-01", { weight_kg: 100 }), await row("2026-09-08", { weight_kg: 110 })],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.notes.includes("First log 1 Sep: 100 kg · now 110 kg"), true);
  assertEquals(r.notes.some((n) => n.startsWith("Progression:")), false);
});

Deno.test("getPRTimeline — OI-603: the journey line covers ALL history, never the asked range (a dip in range is not 'down')", async () => {
  const rows = [
    await row("2026-02-01", { weight_kg: 90 }),
    await row("2026-03-05", { weight_kg: 120 }),
    await row("2026-03-20", { weight_kg: 100 }),
  ];
  const inRange = await getPRTimelineTool.handler!(mkCtx(fakeSb({ workout_log_exercises: rows }).sb), {
    exerciseId: "Deadlift",
    from: "2026-03-01",
    to: "2026-03-31",
  });
  assertEquals(inRange.notes.includes("First log 1 Feb: 90 kg · now 120 kg"), true);
  // An empty range still gets the line (the app shows it whatever range is picked).
  const empty = await getPRTimelineTool.handler!(mkCtx(fakeSb({ workout_log_exercises: rows }).sb), {
    exerciseId: "Deadlift",
    from: "2026-06-01",
    to: "2026-06-30",
  });
  assertEquals(empty.pr_count, 0);
  assertEquals(empty.notes.includes("First log 1 Feb: 90 kg · now 120 kg"), true);
  // B-pass F5: with a journey the exercise has history, so no "check the exercise name" advice beside it
  assertEquals(empty.notes.some((n) => n.includes("Check the exercise name")), false);
  assertEquals(empty.notes.some((n) => n.includes("has logged history")), true);
});

Deno.test("getPRTimeline — OI-603: one PR on record says so without denying a trend the journey line then gives", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [await row("2026-09-01", { weight_kg: 100 }), await row("2026-09-08", { weight_kg: 90, is_pr: false })],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.pr_count, 1);
  assertEquals(r.notes.includes('Only one PR on record for "Deadlift".'), true);
  assertEquals(r.notes.some((n) => n.includes("Not enough data")), false);
  assertEquals(r.notes.includes("First log 1 Sep: 100 kg · now 100 kg"), true);
});

Deno.test("getPRTimeline — `to` and `from` bound the RESOLVED day: a later PR and an earlier PR are excluded", async () => {
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2026-02-01", { weight_kg: 90 }),
      await row("2026-03-10", { weight_kg: 100 }),
      await row("2026-05-01", { weight_kg: 110 }),
    ],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift", from: "2026-03-01", to: "2026-03-31" });
  assertEquals(r.pr_count, 1);
  assertEquals(r.prs[0].value, 100);
});

Deno.test("getPRTimeline — `to` defaults to today: a rescheduled-forward PR (future day) is not listed", async () => {
  const future = istDateStr(new Date(Date.now() + 5 * 86400_000));
  const { sb } = fakeSb({
    workout_log_exercises: [await row("2026-09-01"), await row(future, { weight_kg: 200 })],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.pr_count, 1);
  assertEquals(r.latest_pr_date, "2026-09-01");
});

// OI-507: the model-supplied name reaches an `ilike`, so a wildcard must be escaped (own-data scope, but
// `%` would otherwise list the caller's PRs on EVERY exercise).
Deno.test("getPRTimeline — % and _ in the exercise name are escaped before the ilike (OI-507)", async () => {
  const { sb, calls } = fakeSb({
    workout_log_exercises: [await row("2026-09-01", { exercise_id: "Deadlift" })],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "%" });
  assertEquals(r.pr_count, 0);
  const values = calls
    .filter((c) => c.table === "workout_log_exercises")
    .flatMap((c) => c.filters.filter(([op, col]) => op === "ilike" && col === "exercise_id").map(([, , v]) => v));
  assertEquals(values.length > 0, true, "no ilike on exercise_id was recorded");
  for (const v of values) assertEquals(v, "\\%");
});

Deno.test("getPRTimeline — B-pass B4: a cut read with no PR in what it read never says there are none", async () => {
  const rows = [];
  for (let i = 1; i <= 10; i++) rows.push(await row(`2025-01-${String(i).padStart(2, "0")}`, { id: i, is_pr: false }));
  rows.push(await row("2026-09-01", { id: 11, is_pr: true })); // beyond the 10 one-row pages
  const { sb } = fakeSb({ workout_log_exercises: rows }, { pageCap: 1 });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals([r.pr_count, r.truncated, r.pr_values_unavailable], [0, true, true]);
  assertEquals(r.notes.length, 1);
  assertEquals(r.notes[0].startsWith('The read limit was reached before every log of "Deadlift" was read'), true);
  assertEquals(r.notes.some((x) => x.startsWith("No PR records")), false);
});

// OI-761: the marks of the older unit stay, each with its own value; the best is in the latest unit of the range.
Deno.test("getPRTimeline — PRs in reps and in kilos: each its own value, the best in the latest unit, and a note", async () => {
  const reps = { logging_type: "bodyweight_reps", weight_kg: 0, set_number: 1, reps: 30 };
  const { sb } = fakeSb({
    workout_log_exercises: [
      await row("2026-09-01", { ...reps }),
      await row("2026-09-05", { logging_type: "weight_reps", set_number: 1, reps: 8, weight_kg: 20 }),
    ],
  });
  const r = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift" });
  assertEquals(r.prs.map((p) => p.text), ["20 kg", "30 reps"]);
  assertEquals([r.best_in_range_text, r.pr_text], ["20 kg", "20 kg"]);
  assertEquals(r.notes.filter((n) => n.includes("different units (kg, reps)")).length, 1);

  const early = await getPRTimelineTool.handler!(mkCtx(sb), { exerciseId: "Deadlift", to: "2026-09-02" });
  assertEquals([early.best_in_range_text, early.pr_text], ["30 reps", "20 kg"]);
  assertEquals(early.notes.some((n) => n.includes("different units")), false);

  // The latest session is lighter and no PR: the app's PR is in kilos, the best of the listed ones in reps, and the
  // note speaks of the listed ones only.
  const later = fakeSb({
    workout_log_exercises: [
      await row("2026-09-01", { logging_type: "weight_reps", set_number: 1, reps: 8, weight_kg: 20 }),
      await row("2026-09-05", { ...reps }),
      await row("2026-09-09", { logging_type: "weight_reps", set_number: 1, reps: 8, weight_kg: 15, is_pr: false }),
    ],
  });
  const l = await getPRTimelineTool.handler!(mkCtx(later.sb), { exerciseId: "Deadlift" });
  assertEquals([l.pr_text, l.best_in_range_text], ["20 kg", "30 reps"]);
  assertEquals(l.notes.filter((n) => n.includes("The best of these is given in the latest one, reps")).length, 1);
});
