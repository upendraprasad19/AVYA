// supabase/functions/_shared/tool-loop_intent_id_record_test.ts
//
// OI-663 (plan docs/plan-reviews/oi663-coach-card-outcome.md, 3a). The queued
// log record of an APPLY card carries the card's identity (`intent_id`,
// `intent_type`), so the client can record the card's outcome on that element
// of `ai_coach_interactions.tool_calls` and a restore can read it back.
// Driven through the REAL runToolLoop and registry with the scripted fake
// Gemini:
//   (i)   a queued tool: the record's id and type are the returned intent's;
//   (ii)  two queued tools in one turn: each record names its own intent;
//   (iii) the tile record (`tile_requested`) and a refused call carry neither;
//   (iv)  a row holding such a record is still never replayed to a Retry;
//   (v)   the legacy tag marker ai-proxy appends has no id (source).

import {
  assert,
  assertEquals,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  type FakeReply,
  installFakeFetch,
  okText,
  okToolCall,
  okToolCalls,
} from "./gemini_fake_fetch.ts";

Deno.env.set("GEMINI_API_KEY", "test-key-not-a-real-secret");
const { runToolLoop } = await import("./tool-loop.ts");
const { keyedReplayVerdict } = await import("./chat_dedup.ts");
import type { ToolCallRecord, ToolContext } from "./tools/types.ts";

const LOG = {
  name: "logSet",
  args: { exerciseId: "bench_press", weightKg: 60, reps: 8, sets: 3 },
};
const LOG2 = {
  name: "logSet",
  args: { exerciseId: "squat", weightKg: 80, reps: 5, sets: 3 },
};
const TILE = { name: "requestCompletionTile", args: { trigger: "user_says_done" } };
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

function ctx(): ToolContext {
  // deno-lint-ignore no-explicit-any
  return { userId: "u", isPro: false, sb: null as any, requestId: "r" };
}

async function run(script: FakeReply[]) {
  const { restore } = installFakeFetch(script);
  try {
    return await runToolLoop({
      systemPrompt: "you are The Captain",
      userMessage: "log it",
      ctx: ctx(),
      model: "gemini-3.1-flash-lite",
      capabilities: new Set(["request_completion_tile"]),
    });
  } finally {
    restore();
  }
}

function queued(log: ToolCallRecord[]): ToolCallRecord[] {
  return log.filter((r) => r.status === "queued");
}

Deno.test("OI-663 (i): a queued record carries its intent's id and type", async () => {
  const result = await run([
    okToolCall(LOG.name, LOG.args),
    okText("Queued. Tap APPLY to log it."),
  ]);
  assertEquals(result.intents.length, 1);
  const q = queued(result.toolCallsLog);
  assertEquals(q.length, 1);
  assertEquals(q[0].intent_id, result.intents[0].id);
  assertEquals(q[0].intent_type, result.intents[0].type);
  assertEquals(q[0].intent_type, "log_set");
  // The RPC parameter is a uuid and the client records only a UUID-shaped id.
  assert(UUID_RE.test(q[0].intent_id!), `not a lower-case uuid: ${q[0].intent_id}`);
});

Deno.test("OI-663 (ii): two queued cards, each record names its own intent", async () => {
  const result = await run([
    okToolCalls([LOG, LOG2]),
    okText("Queued. Tap APPLY on each card."),
  ]);
  assertEquals(result.intents.length, 2);
  const q = queued(result.toolCallsLog);
  assertEquals(q.map((r) => r.intent_id), result.intents.map((i) => i.id));
  assert(q[0].intent_id !== q[1].intent_id);
});

Deno.test("OI-663 (iii): the tile record and a refused call carry no id", async () => {
  const result = await run([
    okToolCalls([TILE, { name: "noSuchTool", args: {} }]),
    okText("Done."),
  ]);
  assert(result.toolCallsLog.length >= 2);
  for (const r of result.toolCallsLog) {
    assertEquals(r.intent_id, undefined, `${r.name} (${r.status}) has an id`);
    assertEquals(r.intent_type, undefined);
  }
  assert(result.toolCallsLog.some((r) => r.status === "tile_requested"));
  assert(result.toolCallsLog.some((r) => r.status === "unknown"));
});

Deno.test("OI-663 (iv): a row holding such a record is not replayed to a Retry", async () => {
  const result = await run([
    okToolCall(LOG.name, LOG.args),
    okText("Queued. Tap APPLY to log it."),
  ]);
  const now = Date.now();
  const row = {
    id: "row-1",
    user_message: "log it",
    ai_response: "Queued. Tap APPLY to log it.",
    model_used: "gemini-3.1-flash-lite",
    tokens_used: 10,
    tool_calls: result.toolCallsLog,
    created_at: new Date(now - 1000).toISOString(),
  };
  const verdict = keyedReplayVerdict([row], {
    message: "log it",
    loopThrewSentinel: "loop-threw",
    nowMs: now,
  });
  assert(verdict.kind !== "replay_reply", "a card reply was replayed");
});

Deno.test("OI-663 (v): the legacy tag marker in ai-proxy has no intent id", async () => {
  const src = await Deno.readTextFile(
    new URL("../ai-proxy/index.ts", import.meta.url),
  );
  const at = src.indexOf("name: LEGACY_LOG_ACTIONS_MARKER,");
  assert(at > 0, "marker record not found");
  const block = src.slice(at, src.indexOf("}", at));
  assert(block.includes('status: "queued"'));
  assert(!block.includes("intent_id"), "the legacy marker must not name a card");
});
