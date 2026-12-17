// OI-604 (rule 25): the bounds of one logged set are the app's. Fixture shared with
// test/contracts/log_set_bounds_parity_test.dart, which runs the same cases through the app's own
// `logSetBoundsError` (lib/features/train/services/log_exercise_logic.dart).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  LOG_REPS_MAX,
  LOG_REPS_MIN,
  LOG_SETS_MAX,
  LOG_SETS_MIN,
  LOG_WEIGHT_MAX_KG,
  logSetBoundsError,
  REPS_TOO_HIGH_MESSAGE,
} from "./log_set_bounds.ts";
import { LOG_SET_REPS_HINT, logSetTool } from "./tools/workout/logSet.ts";

interface Case {
  name: string;
  weightKg: number | null;
  reps: number | null;
  sets: number | null;
  loggingType: string | null;
  error: string | null;
}
const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/log_set_bounds_fixture.json", import.meta.url)),
) as { constants: Record<string, number>; cases: Case[] };

Deno.test("log set bounds: the port's numbers are the fixture's", () => {
  assertEquals(
    { repsMin: LOG_REPS_MIN, repsMax: LOG_REPS_MAX, weightMaxKg: LOG_WEIGHT_MAX_KG, setsMax: LOG_SETS_MAX, setsMin: LOG_SETS_MIN },
    fixture.constants,
  );
});

for (const c of fixture.cases) {
  Deno.test(`logSetBoundsError: ${c.name}`, () => {
    assertEquals(logSetBoundsError(c), c.error);
  });
}

// The tool never knows the logging type: every null-type case with all three numbers given runs
// through the real schema, and the model reads the app's own sentence.
const toolCases = fixture.cases.filter((c) =>
  c.loggingType === null && c.weightKg !== null && c.reps !== null && c.sets !== null
);
Deno.test("logSet schema: the fixture holds tool cases on both sides of every bound", () => {
  assertEquals(toolCases.length >= 8, true);
  assertEquals(toolCases.some((c) => c.error === null), true);
});
for (const c of toolCases) {
  Deno.test(`logSet schema: ${c.name}`, () => {
    const r = logSetTool.schema.safeParse({
      exerciseId: "Bench Press",
      weightKg: c.weightKg,
      reps: c.reps,
      sets: c.sets,
    });
    assertEquals(r.success, c.error === null);
    if (!r.success) {
      const messages = r.error.issues.map((i) => i.message);
      // A floor the schema itself keeps (reps 0, a negative weight) answers in zod's words first.
      const floor = (c.reps as number) < 1 || (c.weightKg as number) < 0 || (c.sets as number) < 1;
      // The model reads the app's sentence; a reps refusal also carries the tool's own hint.
      const hint = c.error === REPS_TOO_HIGH_MESSAGE ? LOG_SET_REPS_HINT : "";
      if (!floor) assertEquals(messages, [`${c.error}${hint}`]);
    }
  });
}

Deno.test("logSet schema: the port is the only upper bound (no field-level max)", async () => {
  const src = await Deno.readTextFile(new URL("./tools/workout/logSet.ts", import.meta.url));
  assertEquals(/\.max\(/.test(src), false);
  assertEquals(LOG_SET_REPS_HINT.includes("duration"), true);
  assertEquals(src.includes("logSetBoundsError({ weightKg: v.weightKg, reps: v.reps, sets: v.sets })"), true);
});
