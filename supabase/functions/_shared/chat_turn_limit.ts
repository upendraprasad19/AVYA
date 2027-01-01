// supabase/functions/_shared/chat_turn_limit.ts
/**
 * Scale 2c (docs/plans/scale2c-coach-deadline.md): a coach turn has an end.
 *
 * Without it a turn can run 3 rounds x 2 passes x 2 models x 25 s, and the
 * platform kills it at 150 s: no answer, no refund, a row left `pending`, while
 * the phone gave up at 75 s. The deadline bounds MODEL AND TOOL time; the
 * queries before and after the loop have no limit of their own.
 */

/** A turn's normal limit, counted from the start of the request. */
export const CHAT_TURN_LIMIT_MS = 45_000;

/** What the model gets at least, however slow the queries before the loop were. */
export const CHAT_MIN_LOOP_MS = 20_000;

/** The latest end of the loop, so the turn ends before the phone's 75 s. */
export const CHAT_TURN_HARD_LIMIT_MS = 60_000;

/** With less time left than this no model call and no tool is worth starting. */
export const MIN_MODEL_CALL_MS = 3_000;

/** `alerts.source` of a turn that ended without any model attempt (not a Gemini outage). */
export const TURN_DEADLINE_ALERT_SOURCE = "ai_proxy_turn_deadline";

export function chatDeadlineAt(requestStartMs: number, nowMs: number): number {
  return Math.min(
    Math.max(requestStartMs + CHAT_TURN_LIMIT_MS, nowMs + CHAT_MIN_LOOP_MS),
    requestStartMs + CHAT_TURN_HARD_LIMIT_MS,
  );
}

/** Kill switch: secret `DISABLE_CHAT_TURN_LIMIT`, exactly "true". Read per request. */
export function isChatTurnLimitDisabled(): boolean {
  return Deno.env.get("DISABLE_CHAT_TURN_LIMIT") === "true";
}

/** Milliseconds left; no deadline = no limit. */
export function timeLeftMs(deadlineAtMs: number | undefined): number {
  return deadlineAtMs === undefined ? Infinity : deadlineAtMs - Date.now();
}

/**
 * Runs `work` for at most `limitMs`, then rejects with `tool_timeout`. No time:
 * `work` is not started. No limit (Infinity): `work` alone, no timer. A result
 * that comes too late is dropped, not cancelled.
 */
export async function withinTime<T>(limitMs: number, work: () => T | Promise<T>): Promise<T> {
  // setTimeout turns Infinity into 0, so "no limit" must not reach it.
  if (limitMs === Infinity) return await work();
  if (limitMs <= 0) throw new Error("tool_timeout");
  let handle: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race<T>([
      Promise.resolve(work()),
      new Promise<never>((_, reject) => {
        handle = setTimeout(() => reject(new Error("tool_timeout")), limitMs);
      }),
    ]);
  } finally {
    if (handle !== undefined) clearTimeout(handle);
  }
}
