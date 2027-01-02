// Deno tests: geminiChatWithTools with a deadline (scale 2c,
// docs/plans/scale2c-coach-deadline.md 2.1). Fake clock, fake model, no waiting.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/gemini_deadline_test.ts

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { FakeTime } from "https://deno.land/std@0.224.0/testing/time.ts";
import { type Behaviour, drive, fakeModel, textReply } from "./deadline_test_kit.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { _resetForcedFunctionRefusedForTest, geminiChatWithTools, MODEL_FLASH, refundableFailure } =
  await import("./gemini.ts");

const T0 = 1_800_000_000_000;
const TOOL = { name: "suggestMeal", description: "d", parameters: { type: "object", properties: {} } };

interface Outcome {
  // deno-lint-ignore no-explicit-any
  value?: any;
  // deno-lint-ignore no-explicit-any
  error?: any;
  endMs: number;
  calls: ReturnType<typeof fakeModel>["calls"];
}

async function run(plan: Behaviour[], leftMs: number | undefined, over: Record<string, unknown> = {}): Promise<Outcome> {
  using time = new FakeTime(T0);
  _resetForcedFunctionRefusedForTest();
  const model = fakeModel(plan);
  const out: Outcome = { endMs: 0, calls: model.calls };
  try {
    out.value = await drive(
      time,
      geminiChatWithTools({
        model: MODEL_FLASH,
        systemPrompt: "you are a coach",
        messages: [{ role: "user", parts: [{ text: "hi" }] }],
        tools: [],
        deadlineAtMs: leftMs === undefined ? undefined : T0 + leftMs,
        ...over,
      } as never),
    );
  } catch (e) {
    out.error = e;
  } finally {
    model.restore();
  }
  out.endMs = Date.now() - T0;
  return out;
}

const refundable = (e: Outcome["error"]) =>
  refundableFailure({
    status: e.status,
    message: e.geminiMessage,
    deterministicFailure: e.deterministicFailure,
    blockSeen: e.blockSeen,
  });

Deno.test("a call gets at most the time left, and the next one is not started under 3 s", async () => {
  const r = await run(["hang"], 10_000);
  assertEquals(r.calls.map((c) => c.cutAfterMs), [10_000]);
  assertEquals(r.endMs, 10_000);
  assertEquals(r.error.deadlineHit, true);
  assertEquals(r.error.status, null);
  assert(refundable(r.error));
  assertEquals(r.error.attemptStatuses.length, 1);
});

Deno.test("the normal 25 s limit still holds when more time is left", async () => {
  const r = await run(["hang"], 40_000);
  assertEquals(r.calls.map((c) => c.cutAfterMs), [25_000, 15_000]);
  assertEquals(r.endMs, 40_000);
});

Deno.test("no deadline: two calls of 25 s, as before", async () => {
  const r = await run(["hang"], undefined);
  assertEquals(r.calls.map((c) => c.cutAfterMs), [25_000, 25_000]);
  assertEquals(r.error.deadlineHit, false);
});

Deno.test("exactly 3 s is enough for a call, one ms less is not", async () => {
  assertEquals((await run([{ after: 10, body: textReply("ok") }], 3_000)).value.text, "ok");
  const r = await run([{ after: 10, body: textReply("ok") }], 2_999);
  assertEquals(r.calls.length, 0);
  assertEquals(r.error.attemptStatuses, []);
  assertEquals(r.error.geminiMessage, "turn time limit reached before a model call");
  assertEquals(r.error.status, null);
  assert(refundable(r.error));
});

Deno.test("a body that stalls after the headers is cut (with a deadline)", async () => {
  const r = await run(["stall_body", { after: 10, body: textReply("ok") }], 40_000);
  assertEquals(r.calls[0].cutAfterMs, 25_000);
  assertEquals(r.value.text, "ok");
});

Deno.test("an answer in time leaves no timer behind that could cut a later call", async () => {
  const r = await run([{ after: 10, status: 503 }, { after: 24_000, body: textReply("ok") }], 44_000);
  assertEquals(r.value.text, "ok");
  assertEquals(r.calls.map((c) => c.cutAfterMs), [null, null]);
});

Deno.test("another pass only when the pause and a call still fit", async () => {
  // Two quick 503s take 2 x 1 s; the pass needs 700 ms + 3 s.
  const fits = await run([{ after: 1_000, status: 503 }], 5_700);
  assertEquals(fits.calls.length, 3);
  const not = await run([{ after: 1_000, status: 503 }], 5_699);
  assertEquals(not.calls.length, 2);
  assertEquals(not.endMs, 2_000, "no pointless pause");
  assertEquals(not.error.status, 503);
});

Deno.test("a refused request stays not refundable when the clock then runs out", async () => {
  const r = await run([{ after: 8_000, status: 400 }], 10_000);
  assertEquals(r.calls.length, 1);
  assertEquals(r.error.status, 400);
  assertEquals(r.error.deadlineHit, true);
  assertEquals(refundable(r.error), false);
});

Deno.test("a content block stays not refundable when the clock then runs out", async () => {
  const r = await run([{ after: 8_000, body: { candidates: [{ finishReason: "SAFETY" }] } }], 10_000);
  assertEquals(r.calls.length, 1);
  assertEquals(r.error.blockSeen, true);
  assertEquals(refundable(r.error), false);
});

const SIGNED = [
  { role: "user", parts: [{ text: "hi" }] },
  { role: "model", parts: [{ functionCall: { name: "x", args: {} } }] },
  { role: "user", parts: [{ functionResponse: { name: "x", response: {} } }] },
];

Deno.test("re-send for a missing signature: made in time, skipped without time (the 400 stays)", async () => {
  const bad: Behaviour = { after: 8_000, status: 400, text: "missing thought_signature" };
  const made = await run([bad, { after: 10, body: textReply("ok") }], 20_000, { messages: SIGNED });
  assertEquals(made.calls.length, 2);
  assertEquals(made.value.text, "ok");
  const skipped = await run([bad, { after: 10, body: textReply("ok") }], 10_000, { messages: SIGNED });
  assertEquals(skipped.calls.length, 1);
  assertEquals(skipped.error.status, 400);
  assertEquals(refundable(skipped.error), false);
});

Deno.test("re-send of a refused forced function: made in time, skipped without time (the 400 stays)", async () => {
  const over = { tools: [TOOL], forcedFunction: "suggestMeal" };
  const made = await run([{ after: 8_000, status: 400 }, { after: 10, body: textReply("ok") }], 20_000, over);
  assertEquals(made.calls.map((c) => c.forced), [true, false]);
  assertEquals(made.value.text, "ok");
  const skipped = await run([{ after: 8_000, status: 400 }, { after: 10, body: textReply("ok") }], 10_000, over);
  assertEquals(skipped.calls.length, 1);
  assertEquals(skipped.error.status, 400);
});

Deno.test("re-send of an empty forced reply: made in time, skipped without time (no extra pass)", async () => {
  const over = { tools: [TOOL], forcedFunction: "suggestMeal" };
  const empty: Behaviour = { after: 8_000, body: { candidates: [{}] } };
  const made = await run([empty, { after: 10, body: textReply("ok") }], 20_000, over);
  assertEquals(made.calls.map((c) => c.forced), [true, false]);
  const skipped = await run([empty, { after: 10, body: textReply("ok") }], 10_000, over);
  assertEquals(skipped.calls.length, 1);
  assertEquals(skipped.endMs, 8_000);
  assert(refundable(skipped.error));
});
