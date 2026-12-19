// supabase/functions/consume-day-swap/read_mode.ts
//
// READ mode of consume-day-swap (OI-287, diagnose 1e852c): the caller's swap
// counts, with NOTHING spent. It is how a second device, or one whose local
// copy a sign-out wiped, learns the account's count (the app reads it on
// every launch restore, sign-in restore and resume).
//
// Request `{ "mode": "read" }`, with NO `week_start` on purpose: a function
// deployed before this mode answers that 400 `missing_week_start` and spends
// nothing, so a new app against an old function is safe in every rollout
// order.
//
// Reply `{ limit, pro, weeks: { "<IST Monday YYYY-MM-DD>": used } }` for the
// current IST week and later. `pro` is the tier `limit` belongs to; the
// consume reply carries the same field ([replyWithTier]) so the app stamps
// one truth from both.
//
// Its own file, not logic.ts / index.ts: those two hold the tier -> limit
// rule under the line pins of test/contracts/server_constants_parity_test.dart
// and this mode adds no second copy of that rule (it calls `limitForTier`).

import { istDateStr, istWeekStartIso } from "../_shared/ist_date.ts";
import { isProUser } from "../_shared/subscription.ts";
import { DAY_SWAP_QUOTA_KEY, limitForTier } from "./logic.ts";

/** True only for a body whose `mode` is exactly the string "read". */
export function isReadRequest(body: unknown): boolean {
  return typeof body === "object" && body !== null && !Array.isArray(body) &&
    (body as { mode?: unknown }).mode === "read";
}

/**
 * The IST Monday 00:00 of the week containing `now`, as a UTC instant
 * ("...Z"): the lower bound of the read. UTC, not the `+05:30` form: this
 * value goes into a PostgREST FILTER (a query string), where a raw `+` can
 * decode to a space; the consume path sends its `+05:30` form in a JSON RPC
 * body, where it cannot.
 */
export function currentWeekWindowIso(now: Date): string {
  return new Date(Date.parse(istWeekStartIso(now))).toISOString();
}

export interface ReadReply {
  limit: number;
  pro: boolean;
  weeks: Record<string, number>;
}

/**
 * Ledger rows -> `{ "<IST Monday YYYY-MM-DD>": used }`.
 *
 * `used` is reported RAW, never capped: a read knows the true count, and
 * `isProUser` answers false on a read error, so a cap at that tier's number
 * would LOWER a PRO user's real count (the app's `left` already reads an
 * overage as 0). A row is dropped when its instant is unreadable, is not
 * exactly an IST Monday 00:00 (every `day_swap` window is one), or its
 * `used` is not a non-negative integer.
 */
export function mapReadRows(rows: unknown): Record<string, number> {
  const out: Record<string, number> = {};
  if (!Array.isArray(rows)) return out;
  for (const row of rows) {
    if (typeof row !== "object" || row === null) continue;
    const { window_start: ws, used } = row as {
      window_start?: unknown;
      used?: unknown;
    };
    if (typeof ws !== "string") continue;
    const ms = Date.parse(ws);
    if (Number.isNaN(ms)) continue;
    const instant = new Date(ms);
    if (Date.parse(istWeekStartIso(instant)) !== ms) continue;
    if (typeof used !== "number" || !Number.isInteger(used) || used < 0) continue;
    out[istDateStr(instant)] = used;
  }
  return out;
}

/** The whole read reply for a caller of tier `pro`. */
export function buildReadReply(rows: unknown, pro: boolean): ReadReply {
  return { limit: limitForTier(pro), pro, weeks: mapReadRows(rows) };
}

/**
 * A consume reply plus the tier its `limit` belongs to. The tier is read back
 * from the limit the handler already resolved (`limitForTier` is the one
 * rule; free and PRO numbers differ), so the handler's own tier lines stay
 * exactly as pinned.
 */
export function replyWithTier<T extends { limit: number }>(
  outcome: T,
): T & { pro: boolean } {
  return { ...outcome, pro: outcome.limit === limitForTier(true) };
}

/** The slice of the supabase-js query builder the read uses (a test fakes it). */
// deno-lint-ignore no-explicit-any
type Db = { from: (table: string) => any };

export type ReadOutcome =
  | { ok: true; reply: ReadReply }
  | { ok: false; message: string };

/**
 * Reads the caller's `day_swap` rows from the current IST week on. `db` is
 * the handler's service-role client (RLS bypassed), so the two `.eq` filters
 * ARE the scope: this caller's rows of this one quota key. Decides no quota
 * and writes nothing.
 */
export async function readAllowance(
  db: Db,
  userId: string,
  now: Date = new Date(),
): Promise<ReadOutcome> {
  const { data, error } = await db
    .from("usage_counters")
    .select("window_start, used")
    .eq("user_id", userId)
    .eq("quota_key", DAY_SWAP_QUOTA_KEY)
    .gte("window_start", currentWeekWindowIso(now))
    .order("window_start", { ascending: true })
    .limit(20);
  if (error) return { ok: false, message: String(error.message ?? "read failed") };
  const pro = await isProUser(db, userId);
  return { ok: true, reply: buildReadReply(data, pro) };
}
