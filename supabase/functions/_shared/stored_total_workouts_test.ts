// OI-605 (rule 25): the workout count the rank rule states is the stored `total_workouts_done`, read the way the
// app reads it. The Dart test test/contracts/server_stored_total_workouts_parity_test.dart runs the APP's
// `RankService.totalWorkoutsDone()` against the same `testdata/stored_total_workouts_fixture.json`.
import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { GATES, storedTotalWorkouts } from "./rank_engine.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/stored_total_workouts_fixture.json", import.meta.url)),
) as { cases: Array<{ name: string; stored?: unknown; absent?: boolean; expected: number }> };

for (const c of fixture.cases) {
  Deno.test(`storedTotalWorkouts: ${c.name}`, () => {
    const row: Record<string, unknown> = c.absent ? {} : { total_workouts_done: c.stored };
    const got = storedTotalWorkouts(row.total_workouts_done);
    assertEquals(got, c.expected);
    assert(!Object.is(got, -0), "never minus zero");
  });
}

Deno.test("storedTotalWorkouts: a non-finite number is 0", () => {
  assertEquals(storedTotalWorkouts(Number.NaN), 0);
  assertEquals(storedTotalWorkouts(Number.POSITIVE_INFINITY), 0);
});

// The count is stated only (the promotion row, the ceremony text). If a gate ever reads it, the stored number
// becomes a promotion input: this test makes that arrive as a decision, not unnoticed.
Deno.test("no rank gate reads the workout count today", () => {
  for (const [code, gate] of Object.entries(GATES)) {
    assertEquals(gate.totalWorkoutsAtLeast, undefined, `gate ${code} sets totalWorkoutsAtLeast`);
  }
});
