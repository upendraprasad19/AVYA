// OI-650 (docs/plans/coach-one-rule-batch5.md, PR 2): geminiChatWithTools can force ONE named function
// (mode ANY), and a forced attempt that answers HTTP 400 is re-sent once unforced.
// deno-lint-ignore-file no-explicit-any
import { assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { type FakeReply, httpError, installFakeFetch, okText } from "./gemini_fake_fetch.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { geminiChatWithTools, _resetForcedFunctionRefusedForTest, MODEL_FLASH, MODEL_FALLBACK } = await import("./gemini.ts");

const TOOL = { name: "suggestMeal", description: "d", parameters: { type: "object", properties: {} } } as any;
const USER = [{ role: "user", parts: [{ text: "what should I eat" }] }] as any;
// A model functionCall turn with NO thought signature: the only history the dummy-signature retry acts on.
const UNSIGNED = [
  ...USER,
  { role: "model", parts: [{ functionCall: { name: "logSet", args: {} } }] },
  { role: "user", parts: [{ functionResponse: { name: "logSet", response: { ok: true } } }] },
] as any;
const SIGNATURE_400 = httpError(400, "function call is missing a thought signature");

const mode = (c: { body: any }) => c.body.toolConfig?.functionCallingConfig;
const ANY = { mode: "ANY", allowedFunctionNames: ["suggestMeal"] };
const AUTO = { mode: "AUTO" };

async function call(script: FakeReply[], opts: Record<string, unknown> = {}) {
  const { calls, restore } = installFakeFetch(script);
  try {
    const result = await geminiChatWithTools({
      model: MODEL_FLASH,
      systemPrompt: "s",
      messages: USER,
      tools: [TOOL],
      forcedFunction: "suggestMeal",
      ...opts,
    } as any);
    return { calls, result };
  } finally {
    restore();
  }
}

/** Every test starts and ends with the isolate flag clear. */
function t(name: string, fn: () => Promise<void>) {
  Deno.test(name, async () => {
    _resetForcedFunctionRefusedForTest();
    try {
      await fn();
    } finally {
      _resetForcedFunctionRefusedForTest();
    }
  });
}

t("forced: the body is mode ANY with the one name; without the option it is AUTO (today's bytes)", async () => {
  const forced = await call([okText("hi")]);
  assertEquals(forced.calls.map(mode), [ANY]);
  assertEquals(forced.result.forcedApplied, true);
  const plain = await call([okText("hi")], { forcedFunction: undefined });
  assertEquals(plain.calls.map(mode), [AUTO]);
  assertEquals(plain.result.forcedApplied, false);
});

t("forced: with no tools nothing is forced and nothing is claimed", async () => {
  const { calls, result } = await call([okText("hi")], { tools: [] });
  assertEquals(calls[0].body.toolConfig, undefined);
  assertEquals(result.forcedApplied, false);
});

t("forced 400 then ok: the SAME model is re-sent unforced, the answer comes back, and the isolate stops forcing", async () => {
  const { calls, result } = await call([httpError(400), okText("answer")]);
  assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FLASH]);
  assertEquals(calls.map(mode), [ANY, AUTO]);
  assertEquals(result.text, "answer");
  assertEquals(result.forcedApplied, false);
  assertEquals(result.usedFallback, false);
  // the flag: the next forced call is sent AUTO at once
  const next = await call([okText("x")]);
  assertEquals(next.calls.map(mode), [AUTO]);
  assertEquals(next.result.forcedApplied, false);
  // and forces again after the reset
  _resetForcedFunctionRefusedForTest();
  const after = await call([okText("x")]);
  assertEquals(after.calls.map(mode), [ANY]);
});

t("forced 400, unforced 400 too: one extra request, today's error, and the isolate keeps forcing", async () => {
  const { calls, restore } = installFakeFetch([httpError(400), httpError(400), httpError(400)]);
  let err: any;
  try {
    err = await assertRejects(() =>
      geminiChatWithTools({ model: MODEL_FLASH, systemPrompt: "s", messages: USER, tools: [TOOL], forcedFunction: "suggestMeal" } as any)
    );
  } finally {
    restore();
  }
  assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FLASH, MODEL_FALLBACK]);
  assertEquals(calls.map(mode), [ANY, AUTO, AUTO]);
  assertEquals(err.attemptStatuses, [{ model: MODEL_FLASH, status: 400 }, { model: MODEL_FALLBACK, status: 400 }]);
  assertEquals(err.status, 400);
  // the flag was NOT set: the 400 was not caused by forcing
  const next = await call([okText("x")]);
  assertEquals(next.calls.map(mode), [ANY]);
});

for (const status of [503, 429]) {
  t(`forced ${status} then ok on the fallback model: the fallback is still forced, no unforced re-send`, async () => {
    const { calls, result } = await call([httpError(status), okText("answer")]);
    assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FALLBACK]);
    assertEquals(calls.map(mode), [ANY, ANY]);
    assertEquals(result.forcedApplied, true);
    assertEquals(result.usedFallback, true);
    const next = await call([okText("x")]);
    assertEquals(next.calls.map(mode), [ANY]);
  });
}

t("a thought-signature 400 keeps today's dummy retry, still forced, with no unforced re-send", async () => {
  const { calls, result } = await call([SIGNATURE_400, okText("answer")], { messages: UNSIGNED });
  assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FLASH]);
  assertEquals(calls.map(mode), [ANY, ANY]);
  assertEquals(result.forcedApplied, true);
});

t("a thought-signature 400, then a plain 400 on the dummy retry, then ok: the third request is unforced", async () => {
  const { calls, result } = await call([SIGNATURE_400, httpError(400), okText("answer")], { messages: UNSIGNED });
  assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FLASH, MODEL_FLASH]);
  assertEquals(calls.map(mode), [ANY, ANY, AUTO]);
  assertEquals(result.forcedApplied, false);
  assertEquals(result.text, "answer");
  // B-pass finding 2: the unforced re-send carries the dummy-signed history (the raw one would 400 again)
  assertEquals(calls[2].body.contents, calls[1].body.contents);
  assertEquals(JSON.stringify(calls[1].body.contents) === JSON.stringify(calls[0].body.contents), false);
  assertEquals(JSON.stringify(calls[2].body.contents).includes("thoughtSignature"), true);
});

// ---------- B-pass finding 1: a forced attempt with no reply ----------

const noCandidate = (finishReason?: string): FakeReply => ({
  status: 200,
  json: { candidates: finishReason ? [{ finishReason }] : [], usageMetadata: { totalTokenCount: 0 } },
});

for (const reason of [undefined, "MALFORMED_FUNCTION_CALL"]) {
  t(`forced, no reply (${reason ?? "empty candidates"}), then ok: the SAME model is re-sent unforced and answers; the isolate keeps forcing`, async () => {
    const { calls, result } = await call([noCandidate(reason), okText("answer")]);
    assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FLASH]);
    assertEquals(calls.map(mode), [ANY, AUTO]);
    assertEquals(result.text, "answer");
    assertEquals(result.forcedApplied, false);
    assertEquals(result.usedFallback, false);
    const next = await call([okText("x")]);
    assertEquals(next.calls.map(mode), [ANY]);
  });
}

t("unforced, no reply: today's path, no extra request on the same model", async () => {
  const { calls, result } = await call([noCandidate(), okText("answer")], { forcedFunction: undefined });
  assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FALLBACK]);
  assertEquals(calls.map(mode), [AUTO, AUTO]);
  assertEquals(result.usedFallback, true);
});

t("forced, a content block: NOT re-sent unforced (it would repeat)", async () => {
  const blocked: FakeReply = { status: 200, json: { candidates: [], promptFeedback: { blockReason: "SAFETY" } } };
  const { calls, restore } = installFakeFetch([blocked]);
  try {
    await assertRejects(() =>
      geminiChatWithTools({ model: MODEL_FLASH, systemPrompt: "s", messages: USER, tools: [TOOL], forcedFunction: "suggestMeal" } as any)
    );
  } finally {
    restore();
  }
  assertEquals(calls.every((c) => JSON.stringify(mode(c)) === JSON.stringify(ANY)), true, JSON.stringify(calls.map(mode)));
});

t("a thought-signature 400 the dummy fill cannot change is NOT re-sent unforced: the fallback model is tried, still forced", async () => {
  // USER holds no model turn, so there is nothing to fill and no dummy retry: the 400 stands as a signature 400.
  const { calls, result } = await call([SIGNATURE_400, okText("answer")]);
  assertEquals(calls.map((c) => c.model), [MODEL_FLASH, MODEL_FALLBACK]);
  assertEquals(calls.map(mode), [ANY, ANY]);
  assertEquals(result.forcedApplied, true);
});
