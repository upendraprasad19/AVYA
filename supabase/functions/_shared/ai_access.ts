/**
 * ai_access.ts: may this account use the AI now?
 *
 * PRO always. A free account until the date `public.free_ai_ends_at` answers (4 weeks from the Monday of its first
 * plan's first week); it answers null, nothing ends, while `free_ai_config.is_on` is off. Plan
 * docs/plans/2026-12-30-free-ai-end-date.md.
 *
 * "unknown" is a read that failed: each door says itself what it does then.
 */
import { readProState } from "./subscription.ts";

// deno-lint-ignore no-explicit-any
type SupabaseLike = any;

export type AiAccess = "pro" | "open" | "ended" | "unknown";

export async function aiAccessFor(
  client: SupabaseLike,
  userId: string,
  now: Date = new Date(),
): Promise<AiAccess> {
  const pro = await readProState(client, userId, now);
  if (pro !== "free") return pro;
  try {
    // oi79-ok: one value, not rows
    const { data: endsAt, error } = await client.rpc("free_ai_ends_at", { p_uid: userId });
    if (error) return failed(error);
    if (endsAt === null) return "open";
    if (typeof endsAt !== "string") return failed(null); // Date.parse(1) is a day in 2001: "ended"
    const end = Date.parse(endsAt);
    if (Number.isNaN(end)) return failed(null);
    return now.getTime() >= end ? "ended" : "open";
  } catch (err) {
    console.error("[ai_access] threw:", err instanceof Error ? err.name : "unknown");
    return "unknown";
  }
}

/** A failed read is not "ended": the daily caps still bound the cost, and a payer is never locked out by it. */
export async function freeAiEnded(client: SupabaseLike, userId: string, now: Date = new Date()): Promise<boolean> {
  return await aiAccessFor(client, userId, now) === "ended";
}

/** The code only: a message can hold the address of the request, with the user id in it. */
function failed(error: { code?: unknown } | null): AiAccess {
  console.error("[ai_access] read failed:", typeof error?.code === "string" && error.code !== "" ? error.code : "no_code");
  return "unknown";
}
