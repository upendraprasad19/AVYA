// OI-538 Landing 3d-iv: a `null` the declaration allows is not refused.
//
// zodToGemini declares every `.optional()` field `nullable: true`, but
// `.optional()` refuses `null`, so the model's `null` for "not sent" came back
// `invalid_args`. `nullAsAbsent` (called by runToolLoop right before safeParse)
// leaves such a key out. Diagnose c8e1f4.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none
//      supabase/functions/_shared/tools/__tests__/null_as_absent_test.ts

import {
  assert,
  assertEquals,
  assertStrictEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { z } from "npm:zod@3.25.76";

// gemini.ts reads GEMINI_API_KEY at eval time — set it before tool-loop.ts.
Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { runToolLoop, invalidArgsDetails } = await import("../../tool-loop.ts");
const { nullAsAbsent } = await import("../null_as_absent.ts");
const { createCustomTemplateTool } = await import(
  "../plan/createCustomTemplate.ts"
);
const { getNutritionHistoryTool } = await import(
  "../nutrition/getNutritionHistory.ts"
);
const { logMealByTextTool } = await import("../nutrition/logMealByText.ts");

function template(rest: unknown): Record<string, unknown> {
  return {
    name: "Push Split",
    days: [{
      dayName: "Push Day",
      exercises: [{
        exerciseId: "Bench Press",
        exerciseName: "Bench Press",
        sets: 3,
        reps: "8-12",
        restSeconds: rest,
      }],
    }],
  };
}

Deno.test("a null optional field is left out, not set to undefined", () => {
  const args = { description: "dal chawal 2 katoris", mealType: null };
  const out = nullAsAbsent(logMealByTextTool.schema, args) as Record<
    string,
    unknown
  >;
  assert(!("mealType" in out), "mealType must be omitted");
  assertEquals(out, { description: "dal chawal 2 katoris" });
  const parsed = logMealByTextTool.schema.safeParse(out);
  assert(parsed.success);
  // Before 3d-iv the same args were refused.
  assert(!logMealByTextTool.schema.safeParse(args).success);
});

Deno.test("a null on a .nullish() field is kept as null", () => {
  const args = { description: "dal chawal 2 katoris", date: null };
  const out = nullAsAbsent(logMealByTextTool.schema, args) as Record<
    string,
    unknown
  >;
  assert("date" in out, "a nullable field keeps its key");
  const parsed = logMealByTextTool.schema.safeParse(out);
  assert(parsed.success);
  assertStrictEquals(parsed.data.date, null);
});

Deno.test("a null on a defaulted field gives the default", () => {
  const args = {
    date_from: "2026-11-01",
    date_to: "2026-11-07",
    aggregation: null,
  };
  const out = nullAsAbsent(getNutritionHistoryTool.schema, args) as Record<
    string,
    unknown
  >;
  assert(!("aggregation" in out));
  const parsed = getNutritionHistoryTool.schema.safeParse(out);
  assert(parsed.success);
  assertEquals(parsed.data.aggregation, "per_day");
});

Deno.test("a null on a required field is still refused, with the same text", () => {
  const args = { ...template(60), name: null };
  const out = nullAsAbsent(createCustomTemplateTool.schema, args) as Record<
    string,
    unknown
  >;
  assert("name" in out);
  const after = createCustomTemplateTool.schema.safeParse(out);
  const before = createCustomTemplateTool.schema.safeParse(args);
  assert(!after.success && !before.success);
  assertEquals(
    invalidArgsDetails(after.error.issues),
    invalidArgsDetails(before.error.issues),
  );
  assertEquals(invalidArgsDetails(after.error.issues)[0].path, "name");
});

Deno.test("a null inside an array of objects is left out (createCustomTemplate restSeconds)", () => {
  const args = template(null);
  const out = nullAsAbsent(createCustomTemplateTool.schema, args) as {
    days: { exercises: Record<string, unknown>[] }[];
  };
  const ex = out.days[0].exercises[0];
  assert(!("restSeconds" in ex), "restSeconds must be omitted");
  assertEquals(ex.exerciseName, "Bench Press");
  assert(createCustomTemplateTool.schema.safeParse(out).success);
  assert(!createCustomTemplateTool.schema.safeParse(args).success);
});

Deno.test("the input object is never changed", () => {
  const args = { ...template(null), description: null };
  const copy = structuredClone(args);
  nullAsAbsent(createCustomTemplateTool.schema, args);
  assertEquals(args, copy);
});

Deno.test("args that are not a plain object are returned as given", () => {
  const schema = createCustomTemplateTool.schema;
  const list = [1, 2];
  assertStrictEquals(nullAsAbsent(schema, list), list);
  assertStrictEquals(nullAsAbsent(schema, "x"), "x");
  assertStrictEquals(nullAsAbsent(schema, null), null);
  assertStrictEquals(nullAsAbsent(schema, undefined), undefined);
});

Deno.test("a schema whose refinement throws falls back to the args as given", () => {
  const schema = z.object({
    k: z.any().refine(() => {
      throw new Error("refinement blew up");
    }),
  });
  const args = { k: null };
  const warn = console.warn;
  const lines: string[] = [];
  console.warn = (m: string) => lines.push(m);
  try {
    assertStrictEquals(nullAsAbsent(schema, args), args);
  } finally {
    console.warn = warn;
  }
  assertEquals(lines.length, 1);
  assert(lines[0].startsWith("[null_as_absent] walk failed (Error)"));
});

// ── Loop level: runToolLoop reads the null as absent BEFORE safeParse ──

function fcResponse(name: string, args: Record<string, unknown>): Response {
  return {
    ok: true,
    status: 200,
    text: () => Promise.resolve(""),
    json: () =>
      Promise.resolve({
        candidates: [{ content: { parts: [{ functionCall: { name, args } }] } }],
        usageMetadata: { totalTokenCount: 11 },
      }),
  } as unknown as Response;
}

function textResponse(text: string): Response {
  return {
    ok: true,
    status: 200,
    text: () => Promise.resolve(""),
    json: () =>
      Promise.resolve({
        candidates: [{ content: { parts: [{ text }] } }],
        usageMetadata: { totalTokenCount: 5 },
      }),
  } as unknown as Response;
}

Deno.test("runToolLoop: createCustomTemplate with restSeconds null queues the card, key absent", async () => {
  const sent = template(null);
  const original = globalThis.fetch;
  let calls = 0;
  globalThis.fetch = (() => {
    calls++;
    return Promise.resolve(
      calls === 1
        ? fcResponse("createCustomTemplate", sent)
        : textResponse("done"),
    );
  }) as typeof fetch;
  try {
    const result = await runToolLoop({
      systemPrompt: "you are The Captain",
      userMessage: "make me a push day",
      ctx: {
        userId: "test-user",
        isPro: true, // createCustomTemplate is tier pro
        // deno-lint-ignore no-explicit-any
        sb: null as any,
        requestId: "test-req-null-as-absent",
      },
      model: "gemini-3.1-flash-lite",
    });
    const log = result.toolCallsLog.find((c) =>
      c.name === "createCustomTemplate"
    );
    assertEquals(log?.status, "queued");
    assertEquals(result.intents.length, 1);
    assertEquals(result.intents[0].type, "create_custom_template");
    const payload = result.intents[0].payload as {
      days: { exercises: Record<string, unknown>[] }[];
    };
    assert(!("restSeconds" in payload.days[0].exercises[0]));
    assertEquals(payload.days[0].exercises[0].exerciseName, "Bench Press");
    // The model's own args are not changed.
    assertStrictEquals(
      (sent.days as { exercises: Record<string, unknown>[] }[])[0].exercises[0]
        .restSeconds,
      null,
    );
  } finally {
    globalThis.fetch = original;
  }
});
