/**
 * progress-review: the written Progress Review of the Captain's Log programme (AS6c, OI-300).
 *
 * Triggers: the app, when the user opens the review's screen or asks for a review, or when Home asks whether one can
 * be written (at most once for each start of the app and day, and only when the phone finds enough parts; AS6e).
 * Input:  { contract_version, ask, for_user, findings: [{code, values}], safety_flags: [] }   (contract.ts)
 *         and `sections: [{code, values}]` from an app that knows the six sections (sections.ts, OI-793)
 * Output: { status: "ready", stored, review } | { status: "insufficient_data", reduced? } | { status: "disabled" }
 *     or, asked for the `status`: { status: "state", reduced: true } |
 *         { status: "state", reduced: false, period: "free_lifetime" | "pro_YYYY-MM", done, review }: `review` = the
 *         stored one of this period (`done`), else the newest one or null
 *         `several: true` beside it, and beside a review that was just written, when the user has more than one
 *     or, asked for the `list`: { status: "list", reviews } (the stored ones, the newest first, 24 at most) |
 *         { status: "state", reduced: true }
 *     or, asked for a `review` that would be a free user's one: { status: "confirm_free" }, nothing stored
 *     or: { error: <code>, request_id: <8-hex> }   (400 / 401 / 405 / 409 / 500 / 503)
 *
 * One review for life for a free user, one per IST month for a PRO user: UNIQUE (user_id, period_key) in
 * `progress_reviews`, one insert that does nothing on a conflict, then the stored row is what everybody gets.
 * A review that is reduced for safety, or that had to leave a finding out, is returned but not stored, so it uses
 * nothing up. The numbers are the app's; no AI model is called here. Whether goal, weight and food talk is safe is
 * checked here too, over the server's own copy of the profile and the weigh-ins (AS6d-1, `_shared/review_safety.ts`);
 * a check that cannot be made is `try_later`.
 *
 * Requires JWT auth (`verify_jwt = true`), checked again with getUser (contract e8a1c3).
 * Secrets: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY; `DISABLE_PROGRESS_REVIEW=true` turns it off:
 * every signed-in call then answers `{status: "disabled"}`, and nothing is read or written.
 * `DISABLE_REVIEW_COMPARISON=true` turns off what AS6e-2a added alone: no `since`, no other words, no `several`, and
 * `disabled` for the `list`.
 * Plans: docs/plans/athlete-state-as6c-progress-review-server.md, athlete-state-as6d-review-safety.md,
 * athlete-state-as6e2a-review-comparison.md
 */
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
import { istDateStr } from "../_shared/ist_date.ts";
import { goalChangeDay, reviewSafetyFlags } from "../_shared/review_safety.ts";
import { addDaysToKey } from "../_shared/schedule_rows.ts";
import { readProState } from "../_shared/subscription.ts";
import { weighIns } from "../_shared/weight_change.ts";
import { TREND_WINDOW_DAYS } from "../_shared/weight_trend.ts";
import { composeReview } from "./compose.ts";
import { type Finding, onlyLooks, parseRequest } from "./contract.ts";
import { parseSections, type SectionLine, withSections } from "./sections.ts";
import { sinceOf, type StoredReview } from "./since.ts";

const MAX_BODY_CHARS = 20_000;

/** A comparison with an earlier review, every second review in other words, and the list of the stored ones (AS6e-2a). */
const besideEarlierOn = () => Deno.env.get("DISABLE_REVIEW_COMPARISON") !== "true";

/** The six sections under a review (OI-793). Off: none is written, and none of a stored one is sent. */
const sectionsOn = () => Deno.env.get("DISABLE_REVIEW_SECTIONS") !== "true";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

// deno-lint-ignore no-explicit-any
type Client = any;

/** Whether the server's own data says that goal and weight talk is safe for this user. */
export type ServerSafety = (userId: string, client: Client, today: string) => Promise<"clear" | "flagged" | "unknown">;

/**
 * The app's safety rule over the server's copy of the profile and of the last 28 days of weigh-ins (AS6d-1): a flag that
 * a faulty or old app version forgets is found here. `unknown` = there is no profile. A read that fails throws.
 */
export const serverSafety: ServerSafety = async (userId, client, today) => {
  const from = addDaysToKey(today, 1 - TREND_WINDOW_DAYS);
  const [profiles, weights] = await Promise.all([
    client.from("user_profile").select("date_of_birth, height_cm, current_weight_kg, target_weight_kg, primary_goal, goal_changed_at")
      .eq("user_id", userId).limit(1),
    // One a day (unique index), so 28 at most.
    client.from("weight_logs").select("date, weight_kg").eq("user_id", userId).gte("date", from).lte("date", today).limit(100),
  ]);
  if (profiles.error || weights.error) {
    throw new StoreError(`safety read ${(profiles.error ?? weights.error).code || "failed"}`);
  }
  const profile = profiles.data?.[0];
  if (!profile) return "unknown";
  return reviewSafetyFlags(profile, weighIns(weights.data ?? []), today, goalChangeDay(profile.goal_changed_at)).length === 0 ? "clear" : "flagged";
};

export interface Deps {
  client: Client;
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
    // Counts and outcomes only: no user id, no value, no name, and not what the findings say (one can be about weight).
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

    if (Deno.env.get("DISABLE_PROGRESS_REVIEW") === "true") return answer(200, { status: "disabled" }, "disabled");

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
    // The app's token is the one of the moment it sends: after a change of account the logs are somebody else's.
    if (parsed.forUser !== userId) return answer(409, { error: "other_user" }, "other_user");
    facts.ask = parsed.ask;
    facts.findings = parsed.findings.length;
    facts.dropped = parsed.dropped;
    // Its own count: one of `dropped` keeps a review from being stored, a lost line of a section does not.
    const sent = onlyLooks(parsed.ask) || !sectionsOn()
      ? { lines: null, dropped: 0 }
      : parseSections((body as Record<string, unknown>).sections, today);
    facts.section_lines = sent.lines?.length ?? null;
    facts.dropped_sections = sent.dropped;

    // Safety comes before the stored review: a stored one can talk about goal, weight and food.
    let safe = parsed.flags.length === 0;
    if (safe) {
      try {
        // Which flag it was stands nowhere, not in the log either.
        facts.server_safety = await (deps.safety ?? serverSafety)(userId, deps.client, today);
      } catch (e) {
        facts.error = e instanceof StoreError ? e.message : "safety read failed";
        return answer(503, { error: "try_later" }, "safety_read_failed");
      }
      safe = facts.server_safety === "clear";
    }
    facts.reduced = !safe;
    facts.flags = parsed.flags.length;
    if (!safe) {
      return onlyLooks(parsed.ask)
        ? answer(200, { status: "state", reduced: true }, "state")
        : unstored(parsed.findings, sent.lines, true, answer);
    }

    if (parsed.ask === "list") {
      if (!besideEarlierOn()) return answer(200, { status: "disabled" }, "disabled");
      const reviews = (await readNewest(deps.client, userId)).map(asSent);
      facts.reviews = reviews.length;
      return answer(200, { status: "list", reviews }, "list");
    }

    const state = await readProState(deps.client, userId, now);
    if (state === "unknown") return answer(503, { error: "try_later" }, "tier_unknown");
    const periodKey = periodKeyOf(state === "pro", today);
    facts.period = state;

    if (parsed.ask === "status") {
      const [own, several] = await Promise.all([
        readStored(deps.client, userId, periodKey),
        besideEarlierOn() && hasSeveral(deps.client, userId, facts),
      ]);
      facts.done = own !== null;
      const review = own ?? await readStored(deps.client, userId);
      return answer(200, {
        status: "state", reduced: false, period: periodKey, done: own !== null, review, ...(several ? { several } : {}),
      }, "state");
    }

    const stored = await readStored(deps.client, userId, periodKey);
    if (stored) {
      const more = besideEarlierOn() && await hasSeveral(deps.client, userId, facts);
      return answer(200, { status: "ready", stored: true, review: stored, ...(more ? { several: true } : {}) }, "already_stored");
    }

    if (Object.values(parsed.dropped).some((n) => n > 0)) return unstored(parsed.findings, sent.lines, false, answer);
    let review = composeReview(parsed.findings, { reduced: false });
    if (!review) return answer(200, { status: "insufficient_data" }, "insufficient_data");
    // The one review for life is spent only with a yes, whatever the phone believed the user's plan to be.
    if (state === "free" && parsed.ask !== "free_review") return answer(200, { status: "confirm_free" }, "confirm_free");
    // The one review for life is not spent on one that lost all its sections, to the switch or because not one line
    // could be read: shown, and not stored.
    if (state === "free" && !sent.lines && Object.hasOwn(body as Record<string, unknown>, "sections")) {
      return unstored(parsed.findings, null, false, answer);
    }

    let several = false;
    if (besideEarlierOn()) {
      // A failed read is an error here and not a review without its comparison: nothing is spent yet, and what is
      // stored stays so for good. A row of this period is another request's that was quicker: ours is not stored then.
      const earlier = (await readNewest(deps.client, userId)).filter((r) => r.period_key !== periodKey);
      const wording = earlier.length > 0 && earlier[0].review?.wording !== "other" ? "other" : undefined;
      review = composeReview(parsed.findings, { reduced: false, wording })!;
      const since = sinceOf(review.findings, earlier, today);
      if (since) review = { ...review, since };
      several = earlier.length > 0;
      facts.since = since?.lines.length ?? 0;
    }

    review = withSections(review, sent.lines);
    if (sent.lines && !review.sections) facts.sections_too_large = true;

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
    return answer(200, { status: "ready", stored: true, review: saved, ...(several ? { several } : {}) }, "stored");
  } catch (e) {
    // Only our own text: a network error's message can hold the request's address, with the user id in it.
    facts.error = e instanceof StoreError ? e.message : e instanceof Error ? e.name : "unknown";
    return answer(500, { error: "internal_error" }, "internal_error");
  }
}

function unstored(
  findings: Finding[],
  sections: SectionLine[] | null,
  reduced: boolean,
  answer: (status: number, body: Record<string, unknown>, outcome: string) => Response,
): Response {
  const review = composeReview(findings, { reduced });
  return review
    ? answer(200, { status: "ready", stored: false, review: withSections(review, sections) }, "not_stored")
    : answer(200, { status: "insufficient_data", ...(reduced ? { reduced: true } : {}) }, "insufficient_data");
}

type Row = StoredReview & { id: string; period_key: string };

/** With the comparison or the sections switched off the stored ones are not sent either: nobody can correct a stored review. */
function asSent(row: Row): Record<string, unknown> {
  const { since, sections, ...review } = row.review ?? {};
  return {
    ...review, ...(besideEarlierOn() ? { since } : {}), ...(sectionsOn() ? { sections } : {}),
    id: row.id, period_key: row.period_key, created_at: row.created_at,
  };
}

/** The stored reviews of the user, the newest first: two years of them. */
async function readNewest(client: Client, userId: string): Promise<Row[]> {
  const { data, error } = await client.from("progress_reviews").select("id, period_key, review, created_at").eq("user_id", userId)
    .order("created_at", { ascending: false }).limit(24);
  if (error) throw new StoreError(`read ${error.code ?? "failed"}`);
  return data ?? [];
}

/** Whether there is a list to open. Not worth an error: without an answer there is no button this time. */
async function hasSeveral(client: Client, userId: string, facts: Record<string, unknown>): Promise<boolean> {
  try {
    const { data, error } = await client.from("progress_reviews").select("id").eq("user_id", userId).limit(2);
    if (error) throw error;
    return (data?.length ?? 0) > 1;
  } catch {
    facts.several = "failed";
    return false;
  }
}

/** The stored review of a period; without one, the newest of the user. */
async function readStored(client: Client, userId: string, periodKey?: string): Promise<Record<string, unknown> | null> {
  const own = client.from("progress_reviews").select("id, period_key, review, created_at").eq("user_id", userId);
  const { data, error } = await (periodKey === undefined
    ? own.order("created_at", { ascending: false }).limit(1)
    : own.eq("period_key", periodKey).limit(1));
  if (error) throw new StoreError(`read ${error.code ?? "failed"}`);
  const row = data?.[0];
  return row ? asSent(row) : null;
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
