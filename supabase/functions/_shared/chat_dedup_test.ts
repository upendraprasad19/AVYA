// Deno tests for _shared/chat_dedup.ts (Hermes 2026-09-26, L29-F3): a failed
// chat attempt inside the 30-second dedup window must replay its FAILURE —
// never the internal "[failed] runToolLoop threw" marker as a 200 reply, and
// never a fresh run that would spend another chat-cap unit.
//
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/chat_dedup_test.ts

import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  dedupDecision,
  FINISHED_REPLAY_WINDOW_MS,
  IN_PROGRESS_BODY,
  isPendingGuardDisabled,
  LOOP_THREW_RESPONSE_MARKER,
  PENDING_GUARD_WINDOW_MS,
  recentRowVerdict,
} from "./chat_dedup.ts";
import { CHAT_TURN_HARD_LIMIT_MS } from "./chat_turn_limit.ts";

const SENTINEL = "failed";

Deno.test("no recent row → process the message", () => {
  assertEquals(dedupDecision(null, SENTINEL), "process");
  assertEquals(dedupDecision(undefined, SENTINEL), "process");
});

Deno.test("a real reply is replayed", () => {
  assertEquals(
    dedupDecision({ ai_response: "Drink 3L today.", model_used: "Gemini 3.1 Flash Lite" }, SENTINEL),
    "replay_reply",
  );
});

Deno.test("the runToolLoop-threw row replays the failure, not its marker", () => {
  assertEquals(
    dedupDecision({ ai_response: "[failed] runToolLoop threw", model_used: SENTINEL }, SENTINEL),
    "replay_failure",
  );
});

Deno.test("a pending reservation that reaches the decision (the guard off, or a dead run) is processed", () => {
  assertEquals(dedupDecision({ ai_response: "", model_used: "pending" }, SENTINEL), "process");
});

// Wiring: ai-proxy must route the dedup row through dedupDecision with the
// real sentinel and return the failure BEFORE the reply branch can serve it.
Deno.test("ai-proxy consults dedupDecision with MODEL_USED_LOOP_THREW_SENTINEL before replaying", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  const code = src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/\/\/[^\n]*/g, "");
  const call = code.indexOf("dedupDecision(recentDup, MODEL_USED_LOOP_THREW_SENTINEL)");
  const failure = code.indexOf('if (dedup === "replay_failure")');
  const reply = code.indexOf('if (dedup === "replay_reply"');
  assert(call >= 0, "ai-proxy must call dedupDecision(recentDup, MODEL_USED_LOOP_THREW_SENTINEL)");
  assert(failure > call && reply > failure, "the failure branch must precede the reply branch");
  assert(
    !/if\s*\(\s*recentDup\?\.ai_response\s*\)/.test(code),
    "the old truthy-ai_response check would serve the failure marker as a reply",
  );
});

Deno.test("a sentinel row holding a delivered APOLOGY replays the flagged 200, not the 502 (a5c8e2)", () => {
  assertEquals(
    dedupDecision({ ai_response: "I had trouble reaching the model.", model_used: SENTINEL }, SENTINEL),
    "replay_hard_failure",
  );
});

Deno.test("a sentinel row with the threw marker, empty or non-string text replays the 502 (fail safe: never serve unknown text)", () => {
  assertEquals(dedupDecision({ ai_response: LOOP_THREW_RESPONSE_MARKER, model_used: SENTINEL }, SENTINEL), "replay_failure");
  assertEquals(dedupDecision({ ai_response: "", model_used: SENTINEL }, SENTINEL), "replay_failure");
  assertEquals(dedupDecision({ ai_response: null, model_used: SENTINEL }, SENTINEL), "replay_failure");
  assertEquals(dedupDecision({ model_used: SENTINEL }, SENTINEL), "replay_failure");
});

Deno.test("ai-proxy routes the hard-failure decision BEFORE the cached-reply branch", async () => {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  const code = src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/\/\/[^\n]*/g, "");
  const hard = code.indexOf('if (dedup === "replay_hard_failure"');
  const reply = code.indexOf('if (dedup === "replay_reply"');
  assert(hard > 0 && reply > hard, "replay_hard_failure branch must exist and precede replay_reply");
});

// ── Scale 2c (docs/plans/scale2c-coach-deadline.md 2.2): a message that is still
// being answered is not answered twice. ──

const NOW = 1_800_000_000_000;
const aged = (seconds: number, over: Record<string, unknown> = {}) => ({
  ai_response: "",
  model_used: "pending",
  created_at: new Date(NOW - seconds * 1000).toISOString(),
  ...over,
});

Deno.test("guard: a pending row up to 75 s old is in_progress, an older one is a dead run", () => {
  for (const [age, want] of [[-2, "in_progress"], [10, "in_progress"], [40, "in_progress"], [75, "in_progress"], [75.001, "ignore"], [140, "ignore"]] as const) {
    assertEquals(recentRowVerdict(aged(age), NOW), want, String(age));
  }
});

Deno.test("guard: a finished, failed or apology row counts for 30 s only, as before", () => {
  const rows = [
    { ai_response: "Drink 3L.", model_used: "Gemini" },
    { ai_response: LOOP_THREW_RESPONSE_MARKER, model_used: SENTINEL },
    { ai_response: "I had trouble reaching the model.", model_used: SENTINEL },
  ];
  for (const row of rows) {
    assertEquals(recentRowVerdict(aged(29, row), NOW), "use");
    assertEquals(recentRowVerdict(aged(30, row), NOW), "use");
    assertEquals(recentRowVerdict(aged(30.001, row), NOW), "ignore");
    assertEquals(recentRowVerdict(aged(74, row), NOW), "ignore");
  }
});

Deno.test("guard: no row, or a row without a readable time, is no row", () => {
  assertEquals(recentRowVerdict(null, NOW), "ignore");
  assertEquals(recentRowVerdict(undefined, NOW), "ignore");
  for (const created_at of [undefined, null, 5, "x"]) {
    assertEquals(recentRowVerdict(aged(1, { created_at }), NOW), "ignore", String(created_at));
  }
});

Deno.test("guard: the window covers the longest run, and the body is the keyed Retry's", () => {
  assert(PENDING_GUARD_WINDOW_MS > CHAT_TURN_HARD_LIMIT_MS);
  assert(FINISHED_REPLAY_WINDOW_MS === 30_000);
  assertEquals(IN_PROGRESS_BODY, { error: "in_progress", deduplicated: true });
});

Deno.test("guard: the kill switch is exactly \"true\"", () => {
  const NAME = "DISABLE_CHAT_PENDING_GUARD";
  try {
    for (const [v, off] of [[null, false], ["1", false], ["True", false], ["true", true]] as const) {
      if (v === null) Deno.env.delete(NAME);
      else Deno.env.set(NAME, v);
      assertEquals(isPendingGuardDisabled(), off, String(v));
    }
  } finally {
    Deno.env.delete(NAME);
  }
});

// ai-proxy calls serve() at module scope and cannot be imported: its wiring is
// pinned as presence and order, the behaviour above and by the live smoke.
async function proxyCode(): Promise<string> {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  return src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/\/\/[^\n]*/g, "").replace(/\s+/g, " ");
}

Deno.test("wiring: the guard judges the query's own row, before the keyed row replaces it and before the reservation", async () => {
  const code = await proxyCode();
  const query = code.indexOf("let { data: recentDup } = await supabaseClient");
  const verdict = code.indexOf("recentRowVerdict(recentDup, Date.now())");
  const busy = code.indexOf('if (verdict === "in_progress" && keyed.kind !== "replay") {');
  const drop = code.indexOf('if (verdict === "ignore") recentDup = null;');
  const keyed = code.indexOf('if (keyed.kind === "replay") recentDup = keyed.row');
  const reserve = code.indexOf("const chatReservation = await supabaseClient");
  assert(query > 0 && verdict > query && busy > verdict && drop > busy && keyed > drop && reserve > keyed,
    JSON.stringify({ query, verdict, busy, drop, keyed, reserve }));
  assert(code.slice(query, verdict).includes('.select("id, ai_response, model_used, tokens_used, created_at")'));
  assert(code.slice(busy, drop).includes("JSON.stringify(IN_PROGRESS_BODY), { status: IN_PROGRESS_STATUS,"));
});

Deno.test("wiring: the kill switch restores the 30 s window and skips the guard", async () => {
  const code = await proxyCode();
  assert(code.includes("const pendingGuardOff = isPendingGuardDisabled();"));
  assert(code.includes("(pendingGuardOff ? FINISHED_REPLAY_WINDOW_MS : PENDING_GUARD_WINDOW_MS)"));
  assert(code.includes("if (!pendingGuardOff) { const verdict = recentRowVerdict("));
});

Deno.test("wiring: the turn's limit counts from the handler's first line and reaches the loop", async () => {
  const code = await proxyCode();
  assert(code.includes("serve(async (req: Request) => { const requestStartMs = Date.now(); if (req.method"));
  const loop = code.indexOf("loop = await runToolLoop({");
  assert(loop > 0);
  assert(
    code.slice(loop, code.indexOf("} catch (loopErr)", loop)).includes(
      "deadlineAtMs: isChatTurnLimitDisabled() ? undefined : chatDeadlineAt(requestStartMs, Date.now()),",
    ),
  );
});
