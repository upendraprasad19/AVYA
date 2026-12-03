// OI-538 Landing 4e-ii-a1: the server half of the ONE volume rule (`volumeOfSets`, `volumeOfLog`), held to the
// answers the app's `volumeOfSetMaps` gives over the same fixture (test/contracts/exercise_volume_rule_parity_test.dart).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { appSetOf, type CloudSetRow, volumeOfLog, volumeOfSets } from "./set_rows.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/volume_fixture.json", import.meta.url)),
) as { cases: Array<{ name: string; sets: CloudSetRow[]; expected_kg: number }> };

Deno.test("volume fixture: volumeOfSets over appSetOf equals the app's answer for every case", () => {
  assertEquals(fixture.cases.length >= 7, true);
  for (const c of fixture.cases) {
    assertEquals(volumeOfSets(c.sets.map(appSetOf)), c.expected_kg, c.name);
  }
});

Deno.test("volumeOfLog: with sets = the per-set sum, not estimated (a pyramid is 1100, not max x total reps)", () => {
  const sets = [{ set_number: 1, weight_kg: 100, reps: 5 }, { set_number: 2, weight_kg: 60, reps: 10 }];
  assertEquals(volumeOfLog({ sets, weight_kg: 100, reps_completed: 15 }), { kg: 1100, estimated: false });
});

Deno.test("volumeOfLog: all-zero sets are still sets (0, not the summary fallback, not estimated)", () => {
  const sets = [{ set_number: 1, weight_kg: 0, reps: 0 }];
  assertEquals(volumeOfLog({ sets, weight_kg: 100, reps_completed: 15 }), { kg: 0, estimated: false });
});

Deno.test("volumeOfLog: no sets (undefined or []) = weight x total reps, estimated", () => {
  assertEquals(volumeOfLog({ weight_kg: 50, reps_completed: 30 }), { kg: 1500, estimated: true });
  assertEquals(volumeOfLog({ sets: [], weight_kg: 50, reps_completed: 30 }), { kg: 1500, estimated: true });
  assertEquals(volumeOfLog({ sets: [], weight_kg: 50, reps_completed: 30.9 }), { kg: 1500, estimated: true });
});

Deno.test("volumeOfLog: no sets and a missing, zero or non-number weight or reps = an exact 0, not estimated (B-pass A-F4)", () => {
  assertEquals(volumeOfLog({}), { kg: 0, estimated: false });
  assertEquals(volumeOfLog({ weight_kg: 0, reps_completed: 30 }), { kg: 0, estimated: false });
  assertEquals(volumeOfLog({ weight_kg: 50, reps_completed: 0 }), { kg: 0, estimated: false });
  assertEquals(volumeOfLog({ weight_kg: "50", reps_completed: 30 }), { kg: 0, estimated: false });
  assertEquals(volumeOfLog({ weight_kg: -5, reps_completed: 30 }), { kg: 0, estimated: false });
});
