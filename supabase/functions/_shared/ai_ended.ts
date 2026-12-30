/**
 * ai_ended.ts: what the server answers a free account whose AI has ended (`freeAiEnded`, ai_access.ts). Plan
 * docs/plans/2026-12-30-free-ai-doors.md. Pure, so the tests run what the handlers send.
 */
import { COACH_REPLIES } from "./coach_replies.ts";

export const FREE_AI_ENDED = "FREE_AI_ENDED";

/** Food text, meal scan, cart, prediction: 403 with this body, before a row, a unit or a model call. */
export const FREE_AI_ENDED_REFUSAL = { error: "Free AI has ended", code: FREE_AI_ENDED };

/**
 * Not a count and not the coach's own words: with these the app shows the answer, leaves the day's tally alone and
 * never sends it back to the model.
 */
const NOT_A_TURN = {
  model_used: "gated",
  tokens_used: 0,
  actions: [],
  refunded: true,
  had_hard_failure: true,
  code: FREE_AI_ENDED,
};

/** The chat's answer. `help`: the emergency or crisis lines this message needs, "" when none. */
export function endedChatBody(help: string): Record<string, unknown> {
  const line = COACH_REPLIES.freeAiEnded;
  return { reply: help === "" ? line : `${help}\n\n${line}`, ...NOT_A_TURN };
}

/** The photo's answer. `reply` already holds the help lines (`withHelp`). */
export function endedMediaBody(reply: string, storedUrl: string): Record<string, unknown> {
  return { reply, ...NOT_A_TURN, gated: true, gate_reason: FREE_AI_ENDED, stored_url: storedUrl };
}

/** The free body photo: after the end it counts as not asked for. */
export function useFreeAfterEnd(useFree: unknown, ended: boolean): unknown {
  return ended ? undefined : useFree;
}

/** The weekly report: PRO, or the one free report while the AI is open. */
export function weeklyReportDenied(hasPro: boolean, isFirstReport: boolean, ended: boolean): boolean {
  return !hasPro && (!isFirstReport || ended);
}
