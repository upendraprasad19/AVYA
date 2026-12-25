// supabase/functions/_shared/gemini_chat_block_seen_test.ts
//
// Part B (gemini3-limits-caching): the NON-tool `geminiChat` path (food text, scan meal,
// cart auditor) must carry a STICKY `blockSeen`, so a content block on ONE attempt is
// never laundered into a refund by a transport failure on the other attempt. Driven
// end to end through the real geminiChat with a mocked fetch, then judged by the same
// `refundableGeminiChatFailure` ai-proxy calls.
//
// Run: deno test --no-check --allow-env --node-modules-dir=none
//      supabase/functions/_shared/gemini_chat_block_seen_test.ts

import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");

const { geminiChat } = await import("./gemini.ts");
const { refundableGeminiChatFailure } = await import("./quota_refund.ts");

function httpError(status: number): Response {
  return { ok: false, status, text: () => Promise.resolve("err"), json: () => Promise.resolve({}) } as unknown as Response;
}
function json200(body: unknown): Response {
  return { ok: true, status: 200, text: () => Promise.resolve(""), json: () => Promise.resolve(body) } as unknown as Response;
}

const SAFETY = { candidates: [{ finishReason: "SAFETY" }], usageMetadata: { totalTokenCount: 1 } };
const SAFETY_EMPTY_PARTS = {
  candidates: [{ finishReason: "SAFETY", content: { parts: [{ text: "" }] } }],
  usageMetadata: { totalTokenCount: 1 },
};
const PROMPT_BLOCKED = { promptFeedback: { blockReason: "OTHER" }, usageMetadata: { totalTokenCount: 1 } };

async function run(...steps: Array<() => Response>) {
  return (await runCounted(0, ...steps)).r;
}

async function runCounted(retries: number, ...steps: Array<() => Response>) {
  const original = globalThis.fetch;
  let i = 0;
  globalThis.fetch = ((_i: unknown, _o?: unknown) =>
    Promise.resolve(steps[Math.min(i++, steps.length - 1)]())) as typeof fetch;
  try {
    const r = await geminiChat({
      model: "gemini-3.1-flash-lite",
      systemPrompt: "s",
      userPrompt: "u",
      maxTokens: 64,
      timeoutMs: 2000,
      retries,
    });
    return { r, calls: i };
  } finally {
    globalThis.fetch = original;
  }
}

Deno.test("geminiChat: SAFETY on the primary then a 503 on the fallback -> blockSeen, NOT refundable", async () => {
  const r = await run(() => json200(SAFETY), () => httpError(503));
  assertEquals(r.content, null);
  assertEquals(r.blockSeen, true);
  assertEquals(refundableGeminiChatFailure(r), false);
});

Deno.test("geminiChat: a 503 on the primary then SAFETY on the fallback -> NOT refundable", async () => {
  const r = await run(() => httpError(503), () => json200(SAFETY));
  assertEquals(r.blockSeen, true);
  assertEquals(refundableGeminiChatFailure(r), false);
});

Deno.test("geminiChat: SAFETY with empty text -> blocked (the empty-text branch carries the finishReason)", async () => {
  const r = await run(() => json200(SAFETY_EMPTY_PARTS));
  assertEquals(r.blockSeen, true);
  assertEquals(refundableGeminiChatFailure(r), false);
});

Deno.test("geminiChat: promptFeedback.blockReason (HTTP 200, no candidates) -> NOT refundable", async () => {
  const r = await run(() => json200(PROMPT_BLOCKED));
  assertEquals(r.blockSeen, true);
  assertEquals(refundableGeminiChatFailure(r), false);
});

Deno.test("geminiChat: 503 on both attempts stays refundable (control: the sticky flag is not always on)", async () => {
  const r = await run(() => httpError(503));
  assertEquals(r.content, null);
  assertEquals(r.blockSeen, false);
  assertEquals(refundableGeminiChatFailure(r), true);
});

// ── OI-747: refusedByAll, for a caller that gives something up on a refusal ──

const finish = (finishReason: string) => () => json200({ candidates: [{ finishReason }] });
const busy = () => httpError(429);

Deno.test("refusedByAll: every model refused what was sent, by any of the refusals", async () => {
  for (const fr of ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST", "SPII"]) {
    assertEquals([fr, (await run(finish(fr), finish(fr))).refusedByAll], [fr, true]);
  }
  for (const blockReason of ["SAFETY", "PROHIBITED_CONTENT", "BLOCKLIST"]) {
    const block = () => json200({ promptFeedback: { blockReason } });
    assertEquals([blockReason, (await run(block, finish("SAFETY"))).refusedByAll], [blockReason, true]);
    assertEquals([blockReason, (await run(finish("SAFETY"), block)).refusedByAll], [blockReason, true]);
  }
  assertEquals((await run(() => json200(SAFETY_EMPTY_PARTS))).refusedByAll, true);
});

Deno.test("refusedByAll: one model that was busy, gone or gave an empty answer, in either order, makes it no refusal", async () => {
  const refuses = finish("SAFETY");
  for (const other of [busy, () => httpError(503), () => httpError(404), () => json200({}), finish("STOP"), finish("OTHER")]) {
    for (const steps of [[other, refuses], [refuses, other]]) {
      assertEquals((await run(...steps)).refusedByAll, false, String(other));
    }
  }
  // What the last attempt alone says is not enough: this is the case it gets wrong.
  assertEquals((await run(busy, refuses)).deterministicFailure, true);
});

Deno.test("refusedByAll: not for an answer that was too close to a source, too long or in the wrong language", async () => {
  for (const fr of ["RECITATION", "MAX_TOKENS", "LANGUAGE"]) {
    assertEquals([fr, (await run(finish(fr), finish(fr))).refusedByAll], [fr, false]);
  }
});

Deno.test("refusedByAll: a block for no named reason is none, though nobody asks again for it", async () => {
  const other = () => json200(PROMPT_BLOCKED);
  for (const steps of [[other], [other, finish("SAFETY")], [finish("SAFETY"), other]]) {
    const { r, calls } = await runCounted(1, ...steps);
    assertEquals([r.refusedByAll, r.blockSeen, r.deterministicFailure, calls], [false, true, true, 2]);
  }
});

Deno.test("refusedByAll: with a second pass the last one decides, and a refusal by all asks no second time", async () => {
  const refuses = finish("PROHIBITED_CONTENT");
  const all = await runCounted(1, refuses, refuses, busy);
  assertEquals([all.r.refusedByAll, all.calls], [true, 2]);
  const later = await runCounted(1, busy, refuses, refuses, refuses);
  assertEquals([later.r.refusedByAll, later.calls], [true, 4]);
  const never = await runCounted(1, refuses, busy, busy, refuses);
  assertEquals([never.r.refusedByAll, never.calls], [false, 4]);
});
