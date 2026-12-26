// OI-538 Landing 4e-i-a (diagnose 4e1a7c): the server's PR value rule (`pr_value.ts`) against the hand-written
// expectations of `testdata/pr_value_fixture.json`. The Dart test `test/contracts/server_pr_value_parity_test.dart`
// runs the APP (its restore over the same rows, then `exercisePrValueOfRow`, `ExercisePR.formattedValue` and
// `loadAllExercisePRs`) against the same expectations, so the two cannot drift apart without one going red.

import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { buildDayMap } from "./exercise_day.ts";
import { workoutLogIdForDate } from "./uuid_v5.ts";
import { restoredExerciseLogs, type SummaryRow } from "./plateau_scan.ts";
import type { CloudSetRow } from "./set_rows.ts";
import {
  aggregateDistanceKm,
  bestOf,
  bestPerSetDuration,
  bestPerSetReps,
  bestPerSetWeight,
  cardioExercisesWithKm,
  exercisePr,
  formatDistance,
  formatPrValue,
  formatSetDuration,
  intOrNull,
  perSetList,
  prRowReplaces,
  prUnitOf,
  prValueOfRow,
  valueLogs,
} from "./pr_value.ts";

// deno-lint-ignore no-explicit-any
type Json = any;

const fixture: Json = JSON.parse(await Deno.readTextFile(new URL("./testdata/pr_value_fixture.json", import.meta.url)));
const today: string = fixture.today;

async function cloudRows<T extends Record<string, unknown>>(rows: T[]): Promise<T[]> {
  return await Promise.all(rows.map(async (r) => {
    const v = r.workout_log_id;
    return typeof v === "string" && v.startsWith("wl:") ? { ...r, workout_log_id: await workoutLogIdForDate(v.slice(3)) } : r;
  }));
}

for (const c of fixture.cases as Json[]) {
  Deno.test(`fixture case ${c.name}`, async () => {
    const dayMap = await buildDayMap(new Date(`${today}T12:00:00+05:30`));
    const restored = restoredExerciseLogs(
      await cloudRows<SummaryRow & Record<string, unknown>>(c.summaries),
      await cloudRows<CloudSetRow & Record<string, unknown>>(c.sets),
      dayMap,
      today,
    );
    const logs = valueLogs(restored);
    const got: Record<string, unknown> = {};
    for (const l of logs) {
      got[`${l.day}|${l.nameKey}`] = l.value === null ? null : { value: l.value.value, unit: l.value.unit, text: l.text };
    }
    assertEquals(got, c.expect.logs);
    // B-pass A3: the restored row's own fields (the readers sort by created_at and filter by is_pr).
    const meta: Record<string, unknown> = {};
    for (const l of logs) {
      meta[`${l.day}|${l.nameKey}`] = { is_pr: l.log.is_pr, created_at: l.log.created_at, set_number: l.log.set_number ?? null };
    }
    assertEquals(meta, c.expect.meta);
    for (const [key, want] of Object.entries(c.expect.pr as Record<string, Json>)) {
      const pr = exercisePr(logs, key);
      assertEquals(pr === null ? null : { value: pr.value, unit: pr.unit, text: pr.text, day: pr.day }, want, key);
    }
  });
}

Deno.test("intOrNull is Dart's (x as num?)?.toInt(): null when absent, truncated otherwise", () => {
  assertEquals(intOrNull(undefined), null);
  assertEquals(intOrNull(null), null);
  assertEquals(intOrNull("12"), null);
  assertEquals(intOrNull(Number.NaN), null);
  assertEquals(intOrNull(12.9), 12);
  // -0.5 truncates to -0: the `<= 0` / `> 0` tests treat it as 0.
  assert(Object.is(intOrNull(-0.5), -0));
  assertEquals(bestPerSetReps({ sets: [{ reps: -0.5 }], set_number: 1, reps_completed: 4 }), 4);
});

Deno.test("per-set duration reads duration_sec, then duration_seconds (a restored set carries only the second)", () => {
  assertEquals(bestPerSetDuration({ sets: [{ duration_seconds: 80 }], set_number: 1 }), 80);
  assertEquals(bestPerSetDuration({ sets: [{ duration_sec: 70, duration_seconds: 80 }], set_number: 1 }), 70);
  assertEquals(bestPerSetDuration({ sets: [{ duration_sec: 0, duration_seconds: 80 }], set_number: 1 }), 0);
});

Deno.test("the single-set gate: set_number ?? sets_completed ?? 1, null-coalescing (a 0 count passes)", () => {
  assertEquals(bestPerSetReps({ set_number: 0, sets_completed: 5, reps_completed: 9 }), 9);
  assertEquals(bestPerSetReps({ sets_completed: 2, reps_completed: 9 }), 0);
  assertEquals(bestPerSetReps({ reps_completed: 9 }), 9);
  assertEquals(bestPerSetDuration({ set_number: 2, duration_seconds: 9 }), 0);
});

Deno.test("weight falls back to the top level; distance sums only positive per-set km", () => {
  assertEquals(bestPerSetWeight({ sets: [{ weight_kg: 0 }], weight_kg: 7 }), 7);
  assertEquals(aggregateDistanceKm({ sets: [{ distance_km: -2 }, { distance_km: 0.5 }] }), 0.5);
  assertEquals(aggregateDistanceKm({ sets: [{ distance_km: 0 }], distance_km: 1.2346 }), 1.235);
  // OI-538 4e-i-b2a-ii: the same answers the app's WorkoutReadService.aggregateDistanceKm gives (pinned there in
  // device_pr_rule_coach_readers_behavioral_test.dart): an overflow is Infinity, a non-finite value is none, no clamp.
  assertEquals(aggregateDistanceKm({ sets: [{ distance_km: 1e308 }] }), Infinity);
  assertEquals(aggregateDistanceKm({ sets: [{ distance_km: 1.5e308 }, { distance_km: 1.5e308 }] }), Infinity);
  assertEquals(aggregateDistanceKm({ sets: [{ distance_km: 1e19 }] }), 1e19);
  assertEquals(aggregateDistanceKm({ sets: [{ distance_km: Infinity }, { distance_km: 2.5 }] }), 2.5);
  assertEquals(aggregateDistanceKm({ sets: [], distance_km: Infinity }), 0);
  assertEquals(aggregateDistanceKm({ sets: [], distance_km: 1e300 }), 1e300);
  assertEquals(aggregateDistanceKm({ sets: [], distance_km: 1e306 }), Infinity);
  assertEquals(perSetList({ sets: [{}], sets_detail: [{}, {}] }).length, 2);
});

Deno.test("cardioExercisesWithKm: cardio rows only, name key trimmed and lower-cased, empty name skipped", () => {
  const s = cardioExercisesWithKm([
    { logging_type: "cardio", exercise_name: " Bike ", distance_km: 2 },
    { logging_type: "distance", exercise_name: "Sled", distance_km: 2 },
    { logging_type: "cardio", exercise_name: "", distance_km: 2 },
  ]);
  assertEquals([...s], ["bike"]);
});

Deno.test("prValueOfRow: the unit follows the type; a value not above 0 is null", () => {
  assertEquals(prValueOfRow({ logging_type: "cardio", sets: [{ duration_seconds: 600 }], set_number: 1 }, { cardioHasKm: false })?.unit, "sec");
  assertEquals(prValueOfRow({ logging_type: "cardio", sets: [{ duration_seconds: 600 }], set_number: 1 }, { cardioHasKm: true }), null);
  assertEquals(prValueOfRow({ logging_type: "bodyweight_reps", reps_completed: 0, set_number: 1 }, { cardioHasKm: false }), null);
  assertEquals(prValueOfRow({ logging_type: "distance", distance_km: 1 }, { cardioHasKm: false })?.statedUnit, "km");
  assertEquals(prValueOfRow({ logging_type: "timed", duration_seconds: 30, set_number: 1 }, { cardioHasKm: false })?.statedUnit, null);
});

Deno.test("formatting boundaries", () => {
  assertEquals(formatSetDuration(59), "59s");
  assertEquals(formatSetDuration(60), "1 min");
  assertEquals(formatSetDuration(90), "1.5 min");
  assertEquals(formatDistance(0.9996), "1.0 km");
  assertEquals(formatDistance(0.999), "999 m");
  assertEquals(formatPrValue({ value: 61, loggingType: "timed", unit: "sec" }), "1m 1s");
  assertEquals(formatPrValue({ value: 12.9, loggingType: "bodyweight_reps", unit: "reps" }), "12 reps");
  assertEquals(formatPrValue({ value: 82.25, loggingType: "weight_reps", unit: "kg" }), "82.3 kg");
});

Deno.test("prRowReplaces: strictly greater; on a tie a resolved day beats none and the earlier day wins", () => {
  assert(prRowReplaces({ value: 2, day: null }, { value: 1, day: "2026-01-01" }));
  assert(!prRowReplaces({ value: 1, day: "2026-01-01" }, { value: 2, day: null }));
  assert(prRowReplaces({ value: 1, day: "2026-01-01" }, { value: 1, day: null }));
  assert(!prRowReplaces({ value: 1, day: null }, { value: 1, day: "2026-01-01" }));
  assert(prRowReplaces({ value: 1, day: "2026-01-01" }, { value: 1, day: "2026-01-02" }));
  assert(!prRowReplaces({ value: 1, day: "2026-01-02" }, { value: 1, day: "2026-01-01" }));
  assertEquals(bestOf([]), null);
});

Deno.test("prUnitOf: the latest day decides; the order of the rows never does; undated rows only without a dated one", () => {
  const row = (unit: string, day: string | null) => ({ value: { value: 1, unit, loggingType: "x", statedUnit: null }, day });
  assertEquals(prUnitOf([]), null);
  const rows = [row("reps", "2026-01-02"), row("kg", "2026-01-09"), row("sec", null)];
  assertEquals(prUnitOf(rows), "kg");
  assertEquals(prUnitOf([...rows].reverse()), "kg");
  // Two units on the latest day, and only undated rows: the first by name.
  for (const day of ["2026-01-09", null]) {
    assertEquals(prUnitOf([row("reps", day), row("kg", day)]), "kg");
    assertEquals(prUnitOf([row("kg", day), row("reps", day)]), "kg");
  }
});
