// supabase/functions/_shared/request_replay_db.ts
//
// OI-428 (plan docs/plans/ai-gateway-retry-no-double-spend.md 3.3, diagnose 5b1e0a).
// The database half of the replay: the ONE query that reads the rows stored for a
// `client_request_id`, the two error classifiers the reservation INSERT needs, and
// the two answers. The decision itself is the pure resolver in `request_replay.ts`.
//
// These helpers name the columns added by migration 204 (`client_request_id`,
// `replay_body`), which is why they live apart from the resolver.
//
// The reservation INSERT that carries the id MUST stay a plain INSERT, never an
// upsert / ON CONFLICT DO NOTHING / ignore-duplicates: the BEFORE INSERT quota
// trigger spends the unit before the conflict is looked at, and only a raised 23505
// rolls it back (test/sql/ai_request_replay_local.sh C5, C5d vs C14). A source pin
// (test/contracts/ai_request_replay_wiring_test.dart) keeps it so.

import { REPLAY_CONFLICT, type ReplayRow, type ReplayVerdict } from "./request_replay.ts";

/** ENABLING secret (CLAUDE.md 4.6 ship dark): exactly "true", default OFF, read once per request. */
export function isRequestReplayEnabled(): boolean {
  return Deno.env.get("ENABLE_REQUEST_REPLAY") === "true";
}

// deno-lint-ignore no-explicit-any
type Db = { from: (table: string) => any };

/**
 * The rows this user stored for `requestId` on `channel`, newest first (at most 5).
 * Never throws: `failed: true` means the answer is unknown, and the caller then
 * behaves as if the request carried no id (today's path).
 */
export async function lookupRequestRows(
  db: Db,
  userId: string,
  channel: string,
  requestId: string,
): Promise<{ rows: ReplayRow[] | null; failed: boolean }> {
  try {
    const { data, error } = await db
      .from("ai_coach_interactions")
      .select("user_id, channel, model_used, replay_body, created_at")
      .eq("user_id", userId)
      .eq("channel", channel)
      .eq("client_request_id", requestId)
      .order("created_at", { ascending: false })
      .limit(5);
    if (error) {
      // A fixed string only (an error can echo row data).
      console.warn("[ai-proxy.replay] lookup failed; behaving as no id");
      return { rows: null, failed: true };
    }
    return { rows: Array.isArray(data) ? (data as ReplayRow[]) : [], failed: false };
  } catch (_) {
    console.warn("[ai-proxy.replay] lookup threw; behaving as no id");
    return { rows: null, failed: true };
  }
}

type PgErr = { code?: string; message?: string; details?: string } | null | undefined;

/**
 * A second INSERT of one (user, channel, id): THE replay index refused it. A 23505 from any
 * other constraint is not a replay (it keeps its old 500): the message names the index, or
 * the details name the key columns (`Key (user_id, channel, client_request_id)=...`).
 */
export function isDuplicateRequestError(e: PgErr): boolean {
  if (!e) return false;
  const msg = String(e.message ?? "");
  if (msg.includes("uq_ai_coach_interactions_user_channel_request")) return true;
  return e.code === "23505" && String(e.details ?? "").includes("client_request_id");
}

/**
 * The column is not there (an app deployed before the migration, or a rollback):
 * PostgREST answers PGRST204 for a write, 42703 for a filter. Matched on the column
 * name too, so an unrelated schema error is never swallowed.
 */
export function isRequestIdColumnMissing(e: PgErr): boolean {
  if (!e) return false;
  const msg = String(e.message ?? "");
  return (e.code === "PGRST204" || e.code === "42703") && msg.includes("client_request_id");
}

/** The stored first result, byte for byte. */
export function replayResponse(body: string, headers: Record<string, string>): Response {
  return new Response(body, {
    status: 200,
    headers: { ...headers, "Content-Type": "application/json", "X-Request-Replay": "1" },
  });
}

/** 409 so no screen counts it as an outage and the client never re-sends it. */
export function conflictResponse(
  kind: "in_progress" | "refused",
  headers: Record<string, string>,
): Response {
  return new Response(JSON.stringify(REPLAY_CONFLICT[kind]), {
    status: 409,
    headers: { ...headers, "Content-Type": "application/json" },
  });
}

/** What the handler does with a verdict that is NOT `fresh` (and, for food, not `in_progress`). */
export function answerFor(
  v: ReplayVerdict,
  headers: Record<string, string>,
): Response | null {
  if (v.kind === "replay") return replayResponse(v.body, headers);
  if (v.kind === "refused") return conflictResponse("refused", headers);
  if (v.kind === "in_progress") return conflictResponse("in_progress", headers);
  return null;
}
