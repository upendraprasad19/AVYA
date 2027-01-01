// What an ended free account is answered (docs/plans/2026-12-30-free-ai-doors.md), and where the three handlers no test
// can call ask for it.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { endedChatBody, endedMediaBody, useFreeAfterEnd, weeklyReportDenied } from "./ai_ended.ts";
import { COACH_REPLIES } from "./coach_replies.ts";
import { refusalBeforeScan } from "../assess-body-composition/scan_gate.ts";

const LINE = "The AI coach is part of PRO now. Your logs, workouts and history stay free.";
// What keeps the app from counting the turn and from sending it to the model later.
const NOT_A_TURN = {
  model_used: "gated",
  tokens_used: 0,
  actions: [],
  refunded: true,
  had_hard_failure: true,
  code: "FREE_AI_ENDED",
};

Deno.test("the chat's answer: the line, after the help lines when the message needs them", () => {
  assertEquals(COACH_REPLIES.freeAiEnded, LINE);
  assertEquals(endedChatBody(""), { reply: LINE, ...NOT_A_TURN });
  assertEquals(endedChatBody("Call 112."), { reply: `Call 112.\n\n${LINE}`, ...NOT_A_TURN });
});

Deno.test("the photo's answer: also the fields of its other refusals", () => {
  assertEquals(endedMediaBody("x", "https://a/b.jpg"), {
    reply: "x",
    ...NOT_A_TURN,
    gated: true,
    gate_reason: "FREE_AI_ENDED",
    stored_url: "https://a/b.jpg",
  });
});

Deno.test("the free body photo: after the end the PRO answer, before anything about age", () => {
  const ask = (ended: boolean) => refusalBeforeScan(false, useFreeAfterEnd(true, ended), null, "a");
  assertEquals(ask(true)?.body.code, "pro_required");
  assertEquals(ask(false)?.body.code, "not_available");
  assertEquals(refusalBeforeScan(false, useFreeAfterEnd(true, false), 30, "a"), null);
});

Deno.test("the weekly report: PRO always, free once and only while the AI is open", () => {
  for (
    const [pro, first, ended, denied] of [
      [true, false, false, false],
      [true, true, false, false],
      [false, true, false, false],
      [false, true, true, true],
      [false, false, false, true],
    ]
  ) assertEquals(weeklyReportDenied(pro, first, ended), denied, `${pro} ${first} ${ended}`);
});

const source = (fn: string) =>
  Deno.readTextFileSync(new URL(`../${fn}/index.ts`, import.meta.url)).replace(/^\s*\/\/.*$/gm, "");

/** Each piece is there, in this order. */
function inOrder(src: string, ...pieces: string[]) {
  let from = 0;
  for (const p of pieces) {
    const i = src.indexOf(p, from);
    assert(i >= 0, `not found after the one before it: ${p}`);
    from = i + p.length;
  }
}

Deno.test("every ask is awaited: a promise is always true and would refuse everybody (source)", () => {
  for (
    const [fn, asks] of [
      ["ai-proxy", 4],
      ["ai-media-proxy", 1],
      ["assess-body-composition", 1],
      ["weekly-report", 1],
    ] as const
  ) {
    const src = source(fn);
    assertEquals(src.split("freeAiEnded(").length - 1, asks, fn);
    assertEquals(src.split("await freeAiEnded(").length - 1, asks, fn);
  }
});

Deno.test("ai-proxy: after the replay, before the row that costs a unit (source)", () => {
  const src = source("ai-proxy");
  const door = "if (await freeAiEnded(supabaseClient, userId)) return aiEnded();";
  const food = src.slice(src.indexOf('type === "food_text_analysis" && text'));
  inOrder(food, "resolveRequestReplay(", door, "existingPending", "model_used: \"pending\"");
  const vision = src.slice(src.indexOf('if (type === "scan_meal" || type === "cart_auditor")'));
  inOrder(vision, "resolveRequestReplay(", door, "const insertVision");
  inOrder(src, 'if (type === "prediction") {\n', door, "handlePrediction(");
  inOrder(
    src,
    'if (dedup === "replay_reply" && recentDup)',
    "if (!isProUser && await freeAiEnded(supabaseClient, userId)) {",
    "endedChatBody(help)",
    "const chatReservation = await",
  );
});

Deno.test("ai-proxy: the chat answers 200 with words, the food doors 403 with the code (source)", () => {
  const src = source("ai-proxy");
  inOrder(src, "return new Response(JSON.stringify(endedChatBody(help)), {\n        status: 200,\n", "const chatReservation");
  assert(src.includes("const aiEnded = () => err(403, FREE_AI_ENDED_REFUSAL.error, { code: FREE_AI_ENDED_REFUSAL.code });"));
});

Deno.test("the body photo and the weekly report: only a free ask is looked at, before the first cost (source)", () => {
  inOrder(
    source("assess-body-composition"),
    "const ended = !isPro && use_free === true && await freeAiEnded(supabase, userId);",
    "const useFree = useFreeAfterEnd(use_free, ended);",
    "if (!isPro && useFree === true) {",
    "refusalBeforeScan(isPro, useFree,",
    "runReserved<",
  );
  inOrder(
    source("weekly-report"),
    "const ended = !hasPro && isFirstReport && await freeAiEnded(supabase, targetUserId);",
    "if (weeklyReportDenied(Boolean(hasPro), isFirstReport, ended)) {",
    'code: "NOT_PRO"',
    "weekReads(now)",
  );
});
