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
  recentRowOfMessage,
  recentRowVerdict,
} from "./chat_dedup.ts";
import { PRO_CHAT_DAILY_CAP, PRO_IMAGE_DAILY_CAP, PRO_VIDEO_DAILY_CAP, REFUND_DAILY_BUDGET } from "./ai_limits.ts";
import { CHAT_TURN_HARD_LIMIT_MS } from "./chat_turn_limit.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { FAKE_ORIGIN, FakeServer, type Row } from "./postgrest_fake_fetch.ts";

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

// ── The same-words look-up itself (OI-757) ──────────────────────────────────
// The real supabase-js client over the fetch-level fake, so the request it sends is the recorded one.

const USER = "11111111-1111-4111-8111-111111111111";
const SINCE = "2036-03-04T10:00:00.000Z";
const at = (s: number) => new Date(Date.parse(SINCE) + s * 1000).toISOString();
const chatRow = (id: string, over: Row = {}): Row => ({
  id,
  user_id: USER,
  channel: "app",
  user_message: "hello",
  ai_response: "Hi.",
  model_used: "Gemini",
  tokens_used: 3,
  created_at: at(10),
  ...over,
});

async function lookup(rows: Row[], message: string, intercept?: () => Response) {
  const server = new FakeServer({ tables: { ai_coach_interactions: rows }, intercept });
  server.install();
  const warned: string[] = [];
  const warn = console.warn;
  console.warn = (...a: unknown[]) => void warned.push(a.join(" "));
  try {
    const db = createClient(FAKE_ORIGIN, "service-role", {
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    });
    const row = await recentRowOfMessage(db, { userId: USER, message, sinceIso: SINCE });
    return { row, warned, requests: server.requests };
  } finally {
    console.warn = warn;
    server.restore();
  }
}

Deno.test("same words: 5,000 Hindi letters are found, and the request does not carry them", async () => {
  const long = "\u0915".repeat(5000);
  const { row, requests } = await lookup([chatRow("a", { user_message: long })], long);
  assertEquals(row?.id, "a");
  assertEquals(requests.length, 1);
  assert(JSON.stringify(requests[0].query).length < 400, JSON.stringify(requests[0].query));
});

Deno.test("same words: the newest one with exactly these words, not a newer one with others", async () => {
  const { row } = await lookup([
    chatRow("old", { created_at: at(5) }),
    chatRow("new", { created_at: at(20), model_used: "pending", ai_response: "" }),
    // A blank more, a shorter one, other capitals: other words.
    chatRow("other", { created_at: at(30), user_message: "hello " }),
    chatRow("shorter", { created_at: at(31), user_message: "hell" }),
    chatRow("capitals", { created_at: at(32), user_message: "Hello" }),
  ], "hello");
  assertEquals(row?.id, "new");
  assertEquals([row?.model_used, row?.ai_response, row?.tokens_used, row?.created_at], ["pending", "", 3, at(20)]);
});

Deno.test("same words: another user's row, another channel's and one from before the window do not count", async () => {
  for (const over of [{ user_id: "22222222-2222-4222-8222-222222222222" }, { channel: "food_text_analysis" }, { channel: "proactive" }, { created_at: at(-1) }, { user_message: null }]) {
    assertEquals((await lookup([chatRow("x", over)], "hello")).row, null, JSON.stringify(over));
  }
  assertEquals((await lookup([chatRow("x", { created_at: at(0) })], "hello")).row?.id, "x", "the first instant of the window");
});

Deno.test("same words: a day's messages of the highest tier fit into the one read", async () => {
  const day = PRO_CHAT_DAILY_CAP + REFUND_DAILY_BUDGET + PRO_IMAGE_DAILY_CAP + PRO_VIDEO_DAILY_CAP;
  const others = Array.from({ length: day }, (_, i) => chatRow(`o${i}`, { created_at: at(20 + i), user_message: `m${i}` }));
  const { row, requests } = await lookup([chatRow("mine"), ...others], "hello");
  assertEquals(row?.id, "mine");
  assertEquals(requests[0].query.find(([k]) => k === "limit")?.[1], "50");
});

Deno.test("same words: a refused read counts as no row, and the log says so without the words", async () => {
  const refused = () => new Response(JSON.stringify({ code: "PGRST100", message: "hello there" }), { status: 400, headers: { "Content-Type": "application/json" } });
  const { row, warned } = await lookup([chatRow("a")], "hello", refused);
  assertEquals(row, null);
  assertEquals(warned, ["[chat_dedup] same-words lookup failed (PGRST100); the message counts as new"]);
  // As the client reports a request that never arrived: a code that is there and empty.
  const empty = () => new Response(JSON.stringify({ code: "", message: "hello there" }), { status: 400, headers: { "Content-Type": "application/json" } });
  assertEquals((await lookup([chatRow("a")], "hello", empty)).warned, ["[chat_dedup] same-words lookup failed (no code); the message counts as new"]);
  const bare = () => new Response(JSON.stringify({ message: "hello there" }), { status: 400, headers: { "Content-Type": "application/json" } });
  assertEquals((await lookup([chatRow("a")], "hello", bare)).warned, ["[chat_dedup] same-words lookup failed (no code); the message counts as new"]);
});

// ai-proxy calls serve() at module scope and cannot be imported: its wiring is
// pinned as presence and order, the behaviour above and by the live smoke.
async function proxyCode(): Promise<string> {
  const src = await Deno.readTextFile(new URL("../ai-proxy/index.ts", import.meta.url));
  return src.replace(/\/\*[\s\S]*?\*\//g, "").replace(/\/\/[^\n]*/g, "").replace(/\s+/g, " ");
}

Deno.test("wiring: the guard judges the query's own row, before the keyed row replaces it and before the reservation", async () => {
  const code = await proxyCode();
  const query = code.indexOf("let recentDup = await recentRowOfMessage(supabaseClient, { userId, message, sinceIso: dedupCutoff, });");
  const verdict = code.indexOf("recentRowVerdict(recentDup, Date.now())");
  const busy = code.indexOf('if (verdict === "in_progress" && keyed.kind !== "replay") {');
  const drop = code.indexOf('if (verdict === "ignore") recentDup = null;');
  const keyed = code.indexOf('if (keyed.kind === "replay") recentDup = keyed.row');
  const reserve = code.indexOf("const chatReservation = await supabaseClient");
  assert(query > 0 && verdict > query && busy > verdict && drop > busy && keyed > drop && reserve > keyed,
    JSON.stringify({ query, verdict, busy, drop, keyed, reserve }));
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
