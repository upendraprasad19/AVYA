// OI-603 (rule 25): the coach's progression note is the app's journey line. The Dart test
// test/contracts/server_pr_journey_parity_test.dart runs the APP (`prJourneyLine`) against the same
// `testdata/pr_journey_fixture.json`, so the two cannot drift apart without one going red.
import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { buildDayMap } from "./exercise_day.ts";
import { workoutLogIdForDate } from "./uuid_v5.ts";
import { restoredExerciseLogs, type SummaryRow } from "./plateau_scan.ts";
import type { CloudSetRow } from "./set_rows.ts";
import { exercisePr, prNameKey, valueLogs } from "./pr_value.ts";
import { prDayLabel, prJourneyNote } from "./pr_journey.ts";

// deno-lint-ignore no-explicit-any
type Json = any;
const fixture: Json = JSON.parse(await Deno.readTextFile(new URL("./testdata/pr_journey_fixture.json", import.meta.url)));
const today: string = fixture.today;

async function cloudRows<T extends Record<string, unknown>>(rows: T[]): Promise<T[]> {
  return await Promise.all(rows.map(async (r) => {
    const v = r.workout_log_id;
    return typeof v === "string" && v.startsWith("wl:") ? { ...r, workout_log_id: await workoutLogIdForDate(v.slice(3)) } : r;
  }));
}

for (const c of fixture.cases as Json[]) {
  Deno.test(`prJourneyNote: ${c.name}`, async () => {
    const dayMap = await buildDayMap(new Date(`${today}T12:00:00+05:30`));
    const logs = valueLogs(restoredExerciseLogs(
      await cloudRows<SummaryRow & Record<string, unknown>>(c.summaries),
      await cloudRows<CloudSetRow & Record<string, unknown>>(c.sets),
      dayMap,
      today,
    ));
    const key = prNameKey(c.exercise);
    assertEquals(prJourneyNote(logs, key, exercisePr(logs, key)), c.expected_line);
  });
}

Deno.test("prDayLabel: day and month, no year; a non-date comes back as given", () => {
  assertEquals(prDayLabel("2026-11-01"), "1 Nov");
  assertEquals(prDayLabel("2026-01-31"), "31 Jan");
  assertEquals(prDayLabel("soon"), "soon");
});

Deno.test("prJourneyNote: no PR gives no line", () => {
  assertEquals(prJourneyNote([], "bench press", null), null);
});
