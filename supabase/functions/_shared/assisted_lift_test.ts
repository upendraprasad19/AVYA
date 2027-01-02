import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { isAssistedLift } from "./assisted_lift.ts";
import { prValueOfRow } from "./pr_value.ts";
import { buildE1rmByDate } from "./plateau_scan.ts";

const names = JSON.parse(await Deno.readTextFile(new URL("./testdata/assisted_lift_names.json", import.meta.url)));

Deno.test("assisted by its name, as the app decides it", () => {
  for (const n of names.assisted) assertEquals(isAssistedLift(n), true, n);
  for (const n of names.not_assisted) assertEquals(isAssistedLift(n), false, n);
  assertEquals(isAssistedLift(null), false);
});

Deno.test("an assisted lift has no PR value; its reps-only sister keeps one", () => {
  const row = (exercise_name: string, logging_type: string | null) => ({
    exercise_name, logging_type, set_number: 1, reps_completed: 8, weight_kg: 40, sets: [{ weight_kg: 40, reps: 8 }],
  });
  const value = (n: string, t: string | null) => prValueOfRow(row(n, t), { cardioHasKm: false })?.value ?? null;
  assertEquals(value("Assisted Pull Up", "weight_reps"), null);
  assertEquals(value("Assisted Pull Up", null), null);
  assertEquals(value("Assisted Pull Up", "weighted_bodyweight"), null);
  assertEquals(value("Band Assisted Pull Up", "bodyweight_reps"), 8);
  assertEquals(value("Lat Pulldown", "weight_reps"), 40);
});

Deno.test("an assisted lift gives no estimated max, so no plateau and no strength trend", () => {
  const log = (exercise_name: string) => ({ exercise_name, date: "2026-12-01", sets: [{ weight_kg: 40, reps: 8 }] });
  // deno-lint-ignore no-explicit-any
  const out = buildE1rmByDate([log("Assisted Pull Up"), log("Lat Pulldown")] as any, "2026-11-01");
  assertEquals([...out.keys()], ["Lat Pulldown"]);
});
