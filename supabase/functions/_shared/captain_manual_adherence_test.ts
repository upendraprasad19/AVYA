// OI-613 (rule 25, coach and app use one rule): the captain manual (supabase/functions/_shared/captain_manual.ts)
// tells the coach to read ADHERENCE from the app's own count, never from a cadence of logged workouts.
//
// The app's adherence is `WorkoutRepository.getWorkoutAdherence` (planned training days, completed, floor rate).
// The snapshot sends it as `workout_adherence_4w` on every turn (28 days) and as `workout_adherence` on a progress
// question (90 days); `getProgressSummary.adherence_pct` is the server port of the same rule. `snapshot.cadence` is
// workouts LOGGED per week: a user who logs extra sessions on rest days, or whose plan has 3 days, reads wrong on it.
import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { captainManual, PARITY_MANUAL_NEW, withParityManualOff } from "./captain_manual.ts";
import { PARITY_MANUAL_OLD } from "./parity_text_legacy.ts";

const MANUAL_PATH = "supabase/functions/_shared/captain_manual.ts";
const count = (hay: string, needle: string) => hay.split(needle).length - 1;

Deno.test("OI-613: the manual reads adherence from the app's own count (workout_adherence_4w, the 90-day key, the tool)", () => {
  const on = captainManual();
  assertEquals(count(on, PARITY_MANUAL_NEW.adherenceSignal), 1, MANUAL_PATH);
  const line = PARITY_MANUAL_NEW.adherenceSignal;
  assert(line.startsWith("- adherence dropping ("));
  for (const must of ["snapshot.workout_adherence_4w", "snapshot.workout_adherence,", "getProgressSummary", "adherence_pct"]) {
    assert(line.includes(must), must);
  }
  // the order of trust: the 28-day key first, the tool only when no key is present
  assert(line.indexOf("snapshot.workout_adherence_4w") < line.indexOf("getProgressSummary"));
});

Deno.test("OI-613: the manual never tells the coach to see adherence in the cadence or the log count", () => {
  const on = captainManual();
  assertEquals(on.includes("you can see it in snapshot.cadence"), false);
  assertEquals(count(on, PARITY_MANUAL_OLD.adherenceSignal), 0);
  const line = PARITY_MANUAL_NEW.adherenceSignal;
  const never = line.slice(line.indexOf("never work adherence out"));
  assert(never.includes("snapshot.cadence") && never.includes("workout_logs_count"), never);
  // every mention of the cadence and of the log count sits in the "never" clause
  assertEquals(count(line, "snapshot.cadence"), count(never, "snapshot.cadence"));
  assertEquals(count(line, "workout_logs_count"), count(never, "workout_logs_count"));
});

Deno.test("OI-613: the infer-from list names the adherence key beside the raw cadence", () => {
  assert(PARITY_MANUAL_NEW.inferFrom.includes("cadence, workout_adherence_4w,"));
  assertEquals(PARITY_MANUAL_OLD.inferFrom.includes("workout_adherence_4w"), false);
});

Deno.test("OI-613: the switch restores the old line, byte for byte, and removes the new one", () => {
  const off = withParityManualOff(captainManual());
  assertEquals(count(off, "- adherence dropping (you can see it in snapshot.cadence + workout_logs_count)\n- asks about giving up"), 1);
  assertEquals(off.includes("workout_adherence_4w"), false);
});
