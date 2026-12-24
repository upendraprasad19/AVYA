/**
 * progress-review: the written Progress Review of the Captain's Log programme (AS6c, OI-300).
 *
 * BUILT SWITCHED OFF: `PROGRESS_REVIEW_BUILT` is false, so every signed-in call answers `{status: "disabled"}`.
 *
 * Triggers: the app, when the user asks for a review (none yet: AS6e).
 * Input:  { contract_version, findings: [{code, values}], safety_flags: [] }   (contract.ts)
 * Output: { status: "ready", stored, review } | { status: "insufficient_data" } | { status: "disabled" }
 *     or: { error: <code>, request_id: <8-hex> }   (400 / 401 / 405 / 500 / 503)
 *
 * One review for life for a free user, one per IST month for a PRO user: UNIQUE (user_id, period_key) in
 * `progress_reviews`, one insert that does nothing on a conflict, then the stored row is what everybody gets.
 * A review that is reduced for safety, or that had to leave a finding out, is returned but not stored, so it uses
 * nothing up. The numbers are the app's; no AI model is called here (AS6d brings it, with the server's safety checks).
 *
 * Requires JWT auth (`verify_jwt = true`), checked again with getUser (contract e8a1c3).
 * Secrets: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY; `DISABLE_PROGRESS_REVIEW=true` turns it off after the switch-on.
 * Plan: docs/plans/athlete-state-as6c-progress-review-server.md
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import { istDateStr } from "../_shared/ist_date.ts";
import { readProState } from "../_shared/subscription.ts";
import { composeReview } from "./compose.ts";
import { type Finding, parseRequest } from "./contract.ts";

export const PROGRESS_REVIEW_BUILT = false;

const MAX_BODY_CHARS = 10_000;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

/** Whether the server's own data says that goal and weight talk is safe for this user. */
export type ServerSafety = (userId: string) => Promise<"clear" | "flagged" | "unknown">;

/** AS6d replaces this with the real checks. Until then no review can hold goal or weight talk, or be stored. */
export const serverSafety: ServerSafety = () => Promise.resolve("unknown");

// deno-lint-ignore no-explicit-any
type Client = any;

export interface Deps {
  client: Client;
  built?: boolean;
  safety?: ServerSafety;
  now?: () => Date;
  log?: (line: string) => void;
}

class StoreError extends Error {}

/** `free_lifetime`, or `pro_YYYY-MM` of the IST month. */
export function periodKeyOf(pro: boolean, istDay: string): string {
  return pro ? `pro_${istDay.slice(0, 7)}` : "free_lifetime";
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  const requestId = crypto.randomUUID().split("-")[0];
  const started = Date.now();
  const log = deps.log ?? ((line: string) => console.log(line));
  const facts: Record<string, unknown> = {};
  const answer = (status: number, body: Record<string, unknown>, outcome: string): Response => {
    // Codes and counts only: no user id, no value, no name.
    log(`[progress-review] ${JSON.stringify({ request_id: requestId, status, outcome, ...facts, ms: Date.now() - started })}`);
    return new Response(JSON.stringify(status === 200 ? body : { ...body, request_id: requestId }), {
      status,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  };

  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return answer(405, { error: "method_not_allowed" }, "method_not_allowed");

  try {
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
    const { data: auth, error: authError } = await deps.client.auth.getUser(token);
    if (authError || !auth?.user) return answer(401, { error: "unauthorized" }, "unauthorized");
    const userId: string = auth.user.id;

    const on = (deps.built ?? PROGRESS_REVIEW_BUILT) && Deno.env.get("DISABLE_PROGRESS_REVIEW") !== "true";
    if (!on) return answer(200, { status: "disabled" }, "disabled");

    // A body that says it is far too large is not read at all (4 bytes a character at most).
    const announced = Number(req.headers.get("Content-Length") ?? 0);
    const text = announced > MAX_BODY_CHARS * 4 ? null : await req.text();
    let body: unknown = null;
    if (text !== null && text.length <= MAX_BODY_CHARS) {
      try {
        body = JSON.parse(text);
      } catch (_) { /* refused below */ }
    }
    const now = (deps.now ?? (() => new Date()))();
    const today = istDateStr(now);
    const parsed = parseRequest(body, today);
    if (!parsed.ok) return answer(400, { error: parsed.error }, parsed.error);
    facts.codes = parsed.findings.map((f) => f.code);
    facts.dropped = parsed.dropped;

    // Safety comes before the stored review: a stored one can talk about goal, weight and food.
    let safe = parsed.flags.length === 0;
    if (safe) {
      try {
        safe = (await (deps.safety ?? serverSafety)(userId)) === "clear";
      } catch (_) {
        safe = false;
      }
    }
    facts.reduced = !safe;
    facts.flags = parsed.flags.length;
    if (!safe) return unstored(parsed.findings, true, answer);

    const state = await readProState(deps.client, userId, now);
    if (state === "unknown") return answer(503, { error: "try_later" }, "tier_unknown");
    const periodKey = periodKeyOf(state === "pro", today);
    facts.period = state;

    const stored = await readStored(deps.client, userId, periodKey);
    if (stored) return answer(200, { status: "ready", stored: true, review: stored }, "already_stored");

    if (Object.values(parsed.dropped).some((n) => n > 0)) return unstored(parsed.findings, false, answer);
    const review = composeReview(parsed.findings, { reduced: false });
    if (!review) return answer(200, { status: "insufficient_data" }, "insufficient_data");

    const { error: writeError } = await deps.client
      .from("progress_reviews")
      .upsert({ user_id: userId, period_key: periodKey, review }, {
        onConflict: "user_id,period_key",
        ignoreDuplicates: true,
      });
    if (writeError) throw new StoreError(`write ${writeError.code ?? "failed"}`);
    // Another request can have won: what is stored is the review, whoever wrote it.
    const saved = await readStored(deps.client, userId, periodKey);
    if (!saved) throw new StoreError("no row after the write");
    return answer(200, { status: "ready", stored: true, review: saved }, "stored");
  } catch (e) {
    // Only our own text: a network error's message can hold the request's address, with the user id in it.
    facts.error = e instanceof StoreError ? e.message : e instanceof Error ? e.name : "unknown";
    return answer(500, { error: "internal_error" }, "internal_error");
  }
}

function unstored(
  findings: Finding[],
  reduced: boolean,
  answer: (status: number, body: Record<string, unknown>, outcome: string) => Response,
): Response {
  const review = composeReview(findings, { reduced });
  return review
    ? answer(200, { status: "ready", stored: false, review }, "not_stored")
    : answer(200, { status: "insufficient_data" }, "insufficient_data");
}

async function readStored(client: Client, userId: string, periodKey: string): Promise<Record<string, unknown> | null> {
  const { data, error } = await client
    .from("progress_reviews")
    .select("id, period_key, review, created_at")
    .eq("user_id", userId)
    .eq("period_key", periodKey)
    .limit(1);
  if (error) throw new StoreError(`read ${error.code ?? "failed"}`);
  const row = data?.[0];
  return row ? { ...row.review, id: row.id, period_key: row.period_key, created_at: row.created_at } : null;
}

if (import.meta.main) {
  Deno.serve((req) =>
    handle(req, {
      client: createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
        auth: { persistSession: false },
      }),
    })
  );
}
