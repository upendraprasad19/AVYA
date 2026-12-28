import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { LOG_SET_BODY_WEIGHT_HINT, LOG_SET_REPS_HINT, logSetTool } from "../workout/logSet.ts";
import { nullAsAbsent } from "../null_as_absent.ts";
import type { ToolContext } from "../types.ts";

function ctx(): ToolContext {
  return { userId: "u1", isPro: false, sb: null as any, requestId: "test" };
}

Deno.test("logSet — schema accepts valid args", () => {
  const result = logSetTool.schema.safeParse({
    exerciseId: "ex_bench",
    weightKg: 80,
    reps: 10,
    sets: 4,
  });
  assertEquals(result.success, true);
});

Deno.test("logSet — schema accepts bodyweight (weightKg=0)", () => {
  const result = logSetTool.schema.safeParse({
    exerciseId: "ex_pushup",
    weightKg: 0,
    reps: 20,
    sets: 3,
  });
  assertEquals(result.success, true);
});

Deno.test("logSet — schema rejects negative weight", () => {
  const result = logSetTool.schema.safeParse({
    exerciseId: "ex_bench",
    weightKg: -10,
    reps: 10,
    sets: 4,
  });
  assertEquals(result.success, false);
});

Deno.test("logSet — schema rejects weight > 500", () => {
  const result = logSetTool.schema.safeParse({
    exerciseId: "ex_bench",
    weightKg: 501,
    reps: 10,
    sets: 4,
  });
  assertEquals(result.success, false);
});

Deno.test("logSet — a call with reps 0 and no duration or distance is refused", () => {
  const result = logSetTool.schema.safeParse({
    exerciseId: "ex_bench",
    weightKg: 80,
    reps: 0,
    sets: 4,
  });
  assertEquals(result.success, false);
});

Deno.test("logSet — schema rejects non-integer reps", () => {
  const result = logSetTool.schema.safeParse({
    exerciseId: "ex_bench",
    weightKg: 80,
    reps: 10.5,
    sets: 4,
  });
  assertEquals(result.success, false);
});

Deno.test("logSet — intentBuilder produces correct shape", async () => {
  const intent = await logSetTool.intentBuilder!({
    exerciseId: "ex_bench",
    weightKg: 80,
    reps: 10,
    sets: 4,
  }, ctx());
  assertEquals(intent.type, "log_set");
  assertEquals(intent.payload, {
    exerciseId: "ex_bench",
    weightKg: 80,
    reps: 10,
    sets: 4,
  });
  assertEquals(intent.confirmationClass, "trivial");
});

Deno.test("logSet — metadata", () => {
  assertEquals(logSetTool.tier, "free");
  assertEquals(logSetTool.kind, "write");
});

// ── OI-693: a duration and a distance ──────────────────────────────────────
const REPS_FLOOR = "Reps must be at least 1 per set.";
const messages = (args: unknown): string[] => {
  const r = logSetTool.schema.safeParse(args);
  return r.success ? [] : r.error.issues.map((i) => i.message);
};

Deno.test("logSet (OI-693): a walk is accepted and its payload carries the duration and the distance", async () => {
  const args = { exerciseId: "Walking", weightKg: 0, sets: 1, durationSeconds: 1800, distanceKm: 5 };
  const parsed = logSetTool.schema.parse(args);
  const intent = await logSetTool.intentBuilder!(parsed, ctx());
  assertEquals(intent.payload, { exerciseId: "Walking", weightKg: 0, reps: 0, sets: 1, durationSeconds: 1800, distanceKm: 5 });
  assertEquals(intent.previewSummary, "Log: Walking 30 min · 5 km × 1 set");
});

Deno.test("logSet (OI-693): a 0 or a null on an unused number is 'not given'", async () => {
  // A model fills an unused number with 0 more often than it omits it.
  const zero = logSetTool.schema.parse({ exerciseId: "Plank", weightKg: 0, reps: 0, sets: 3, durationSeconds: 45, distanceKm: 0 });
  const intent = await logSetTool.intentBuilder!(zero, ctx());
  assertEquals(intent.payload, { exerciseId: "Plank", weightKg: 0, reps: 0, sets: 3, durationSeconds: 45 });
  assertEquals(intent.previewSummary, "Log: Plank 45 s × 3 sets");
  // A null reaches the schema only through the tool loop's nullAsAbsent.
  const raw = { exerciseId: "Plank", weightKg: 0, reps: null, sets: 1, durationSeconds: 1800 };
  assertEquals(logSetTool.schema.safeParse(raw).success, false);
  assertEquals(logSetTool.schema.safeParse(nullAsAbsent(logSetTool.schema, raw)).success, true);
});

Deno.test("logSet (OI-693): a call with nothing to log reads the rule's reps sentence, alone and without the hint", () => {
  assertEquals(messages({ exerciseId: "Bench Press", weightKg: 80, reps: 0, sets: 4 }), [REPS_FLOOR]);
  assertEquals(messages({ exerciseId: "Bench Press", weightKg: 80, sets: 4 }), [REPS_FLOOR]);
  assertEquals(messages({ exerciseId: "Walking", weightKg: 0, reps: 0, sets: 1, durationSeconds: 0, distanceKm: 0 }), [REPS_FLOOR]);
});

Deno.test("logSet (OI-781): one set that is only a weight may be the user's own: the refusal says where a body weight goes", () => {
  for (const reps of [{}, { reps: 0 }]) assertEquals(messages({ exerciseId: "Body weight", weightKg: 75, ...reps, sets: 1 }), [`${REPS_FLOOR}${LOG_SET_BODY_WEIGHT_HINT}`]);
  assertEquals(
    LOG_SET_BODY_WEIGHT_HINT,
    " (A weight alone is no set. If the user told you what they weigh themselves, this is not a lift: do not ask for sets or reps, log it with the log_weight tag in your answer.)",
  );
  // Several sets are a lift, and without a weight there is none to log.
  assertEquals(messages({ exerciseId: "Bench Press", weightKg: 75, sets: 3 }), [REPS_FLOOR]);
  assertEquals(messages({ exerciseId: "Push Up", weightKg: 0, sets: 1 }), [REPS_FLOOR]);
  assertEquals(messages({ exerciseId: "Bench Press", weightKg: 750, sets: 1 }), ["Weight must be \u2264 500 kg per set. Typo?"]);
});

Deno.test("logSet (OI-693): the ceilings answer in the rule's sentences; reps above 60 keep the hint", () => {
  assertEquals(messages({ exerciseId: "Walking", weightKg: 0, sets: 1, durationSeconds: 21601 }), ["Up to 6 hours per set."]);
  assertEquals(messages({ exerciseId: "Walking", weightKg: 0, sets: 1, distanceKm: 300.1 }), ["Up to 300 km per set."]);
  assertEquals(messages({ exerciseId: "Bench Press", weightKg: 80, reps: 90, sets: 1 }), [`Reps must be \u2264 60 per set. Typo?${LOG_SET_REPS_HINT}`]);
  assertEquals(LOG_SET_REPS_HINT.includes("durationSeconds"), true);
});

Deno.test("logSet (OI-693): the old four-field call is byte-identical, weighted and bodyweight", async () => {
  for (const [weightKg, line] of [[80, "Log: ex_bench 80kg × 10 × 4 sets"], [0, "Log: ex_bench 0kg × 10 × 4 sets"]] as const) {
    const parsed = logSetTool.schema.parse({ exerciseId: "ex_bench", weightKg, reps: 10, sets: 4 });
    const intent = await logSetTool.intentBuilder!(parsed, ctx());
    assertEquals(intent.payload, { exerciseId: "ex_bench", weightKg, reps: 10, sets: 4 });
    assertEquals(Object.keys(intent.payload), ["exerciseId", "weightKg", "reps", "sets"]);
    assertEquals(intent.previewSummary, line);
  }
});

Deno.test("logSet (OI-693): a weight and reps beside a duration are all in the preview", async () => {
  const parsed = logSetTool.schema.parse({ exerciseId: "Farmers Carry", weightKg: 40, reps: 2, sets: 3, durationSeconds: 90, distanceKm: 0.1 });
  const intent = await logSetTool.intentBuilder!(parsed, ctx());
  assertEquals(intent.previewSummary, "Log: Farmers Carry 40kg · 2 reps · 90 s · 0.1 km × 3 sets");
});

// B-pass 66519a1c2 finding 4: a 0 beside reps is "not given" in the PAYLOAD too (an older app
// build, the action log and the tool card read it).
Deno.test("logSet (OI-693): reps with a 0 duration and a 0 distance build exactly the old four-key payload", async () => {
  const parsed = logSetTool.schema.parse({ exerciseId: "ex_bench", weightKg: 80, reps: 10, sets: 4, durationSeconds: 0, distanceKm: 0 });
  const intent = await logSetTool.intentBuilder!(parsed, ctx());
  assertEquals(intent.payload, { exerciseId: "ex_bench", weightKg: 80, reps: 10, sets: 4 });
  assertEquals(Object.keys(intent.payload), ["exerciseId", "weightKg", "reps", "sets"]);
  assertEquals(intent.previewSummary, "Log: ex_bench 80kg × 10 × 4 sets");
});
