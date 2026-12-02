/**
 * evaluate-rank-promotions — nightly cron (00:00 IST / 18:30 UTC).
 *
 * Iterates every signed-up user. For each user, recomputes the rank
 * ceiling from Postgres data (workout_logs total, signup date,
 * deployments_complete from user_progress) and upserts any missing
 * rank_promotions rows + updates the denormalized
 * user_profile.current_rank_code if it lags.
 *
 * Idempotent — UNIQUE (user_id, rank_code) means re-runs are no-ops
 * unless the user's qualified ceiling actually changed.
 *
 * OI-538 Landing 4b-i (plan docs/plans/2026-12-01-coach-parity-l4.md "4b"): the gates read what the app reads.
 * Streak = the stored value only while `streakIsCurrent` (else 0); weeks from `user_profile.onboarding_completed_at`
 * (absent: `users.created_at`; present but unreadable: not eligible); the MCPO gap in whole IST days (null passes);
 * completion = the app's rule over the week rows (`_shared/schedule_completion.ts`), read lazily per user and window.
 * A failed read fails that user's gate closed. Body `{"dry_run": true}` computes and writes nothing.
 *
 * verify_jwt: false  (cron-only). Auth header sent for header-shape
 * consistency with sibling cron functions.
 */

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import {
  EvalState,
  highestQualified,
  isFloorRank,
  LADDER,
  ranksUpTo,
  buildUserProgressMap,
  buildRankPromotionsMap,
  buildCurrentRankMap,
  daysSinceLastWorkoutIst,
  GATES,
  lapseGapPolicyOn,
  rankServiceWeeksOf,
} from "../_shared/rank_engine.ts";
import { completionRateOverWindow, loadCompletionInputs } from "../_shared/schedule_completion.ts";
import { addDaysToKey, loadScheduleRequests, SCHEDULE_ROWS_MAX_USERS } from "../_shared/schedule_rows.ts";
import { completedInCloud, loadDayVetoes } from "../_shared/schedule_vetoes.ts";
import { lastDayIsStaleCopy, STREAK_FRESH_MAX_SPAN_DAYS, streakIsCurrent } from "../_shared/streak_fresh.ts";
import { readCronRunBody } from "../_shared/cron_run_body.ts";
import { istDateStr } from "../_shared/ist_date.ts";
import {
  formatPromotionCeremony,
  rankAddressFor,
  rankDisplayFor,
} from "../_shared/ceremony_text.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { logCronStart, logCronEnd as logCronEndReal } from "../_shared/cron_telemetry.ts";
import { fetchAllByIds, fetchAllPages } from "../_shared/paged_fetch.ts";
import { fetchPagesBounded } from "../_shared/paged_fetch_bounded.ts";
import { countDistinctDates } from "../_shared/distinct_dates.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

// OPT-E — chunk size for the batch pre-fetch .in("user_id", chunk) calls below.
// Matches the BATCH_SIZE=100 precedent in weekly-recalc/index.ts:267 for the
// identical query shape (unchunked .in() risks PostgREST querystring-length
// limits once the user base is large enough — see docs/plan-reviews for the
// crossover estimate; 7 users today makes this a forward-looking guard, not a
// live bug, but the codebase already has a proven pattern for it).
const BATCH_SIZE = 100;

/** Fetches `columns` for every id in `userIds` from `table`, chunked at
 *  BATCH_SIZE, and returns the concatenated rows. Stops and surfaces the
 *  error on the first failing chunk (partial rows from earlier chunks are
 *  discarded by the caller via the error check, matching the all-or-nothing
 *  semantics of the old single unchunked .in() call).
 *
 *  ⚠️ `scripts/check_schema_column_refs.dart` cannot see the 3 call sites
 *  below — its regex only matches a string LITERAL directly inside
 *  `.from('...')` (documented as `.from(<variable>)` = "NOT validated —
 *  partial coverage by design" in that gate's own header). `table` and
 *  `columns` here are parameters, so a future column rename on
 *  user_progress/rank_promotions/user_profile won't be caught by that gate
 *  for these 3 reads — it WILL fail loudly at runtime instead (42703 →
 *  caught by the error check below → whole-tick abort + failed cron log),
 *  not silently degrade, but it's an unflagged blind spot worth knowing
 *  about before trusting a green gate run after a schema change here. */
async function fetchInChunks(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  table: string,
  columns: string,
  userIds: string[],
  orderBy: string,
): Promise<{ data: Array<Record<string, unknown>>; error: unknown }> {
  // OI-79 — this used to chunk `userIds` into BATCH_SIZE groups and issue one
  // bare .in() per chunk. Chunking bounds the REQUEST (URL length); it does
  // nothing about the RESPONSE, which PostgREST still caps at db-max-rows
  // (1000) with HTTP 200 and error===null. For a table holding N rows per user
  // a 100-id chunk returns 100xN rows, so `rank_promotions` (one row per rank
  // achieved) clips at ~10 ranks/user regardless of how small the chunk is —
  // and clipped rank history reads as "never promoted", re-firing a promotion
  // ceremony the user already had. `fetchAllByIds` pages WITHIN each chunk, so
  // both dimensions are bounded.
  //
  // The {data, error} return shape is kept deliberately: the three call sites
  // funnel into one `prefetchErr` check that aborts the whole tick, and that
  // Unit C (§2.24) contract is unchanged.
  try {
    const data = await fetchAllByIds<Record<string, unknown>>(
      (chunk) => supabase.from(table).select(columns).in("user_id", chunk),
      userIds,
      { orderBy, chunkSize: BATCH_SIZE, label: `evaluate-rank-promotions ${table}` },
    );
    return { data, error: null };
  } catch (err) {
    return { data: [], error: err };
  }
}

/**
 * Injectable seam (coach workout parity 2, S0). The client factory goes through `deps`; auth and `logCronStart` stay
 * direct calls (the adoption contracts pin them as literal call sites). The optional members are test seams (OI-538
 * Landing 4b-i): absent = the real clock, the real `logCronEnd`, the reads' own retry delay.
 */
export interface EvaluateRankPromotionsDeps {
  createClient: typeof createClient;
  /** The IST date key of the run. */
  todayIST?: () => string;
  /** The instant of the run (weeks of service, the stored achieved-at). */
  now?: () => Date;
  logCronEnd?: typeof logCronEndReal;
  /** Delay before the one retry of a schedule / veto read. */
  retryDelayMs?: number;
}

/** The smallest streak any gate asks for: a user below it needs no freshness read. */
const MIN_STREAK_GATE = Math.min(
  ...Object.values(GATES).map((g) => g.streakAtLeast ?? Number.POSITIVE_INFINITY),
);

/** user_profile.onboarding_completed_at per user, the raw value (absent row = absent key). */
export function buildOnboardingStampMap(rows: Array<Record<string, unknown>>): Map<string, unknown> {
  const map = new Map<string, unknown>();
  for (const row of rows) map.set(row.user_id as string, row.onboarding_completed_at);
  return map;
}

/**
 * Streak gates (R8, plan 4b-i R5-S1 / R6-S1): the stored `current_streak_days` counts only while it is the value the
 * app's walk returns today (`streakIsCurrent`, 4a); otherwise 0 (the gate is not met; the next fresh run decides).
 * Two steps: the week rows of every user whose `last_workout_date` is inside the 56-day clamp, then the cloud status
 * of the last day only for users whose week row may lag on it (`lastDayIsStaleCopy`). Never louder than the app.
 */
export async function freshStreaks(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  progress: Array<{ userId: string; streak: number; lastWorkoutDate: unknown }>,
  todayIST: string,
  retryDelayMs?: number,
): Promise<{
  streaks: Map<string, number>;
  asked: number;
  scheduleFailed: boolean;
  vetoAsked: number;
  vetoFailed: number;
}> {
  const streaks = new Map<string, number>();
  const floorKey = addDaysToKey(todayIST, -STREAK_FRESH_MAX_SPAN_DAYS);
  const readable = progress
    .filter((p) => p.streak >= MIN_STREAK_GATE)
    .map((p) => ({ ...p, last: typeof p.lastWorkoutDate === "string" ? p.lastWorkoutDate.slice(0, 10) : "" }))
    .filter((p) => DATE_KEY.test(p.last) && p.last >= floorKey && p.last <= todayIST)
    .sort((a, b) => (a.last < b.last ? -1 : a.last > b.last ? 1 : 0));
  const requests = [];
  for (let i = 0; i < readable.length; i += SCHEDULE_ROWS_MAX_USERS) {
    const chunk = readable.slice(i, i + SCHEDULE_ROWS_MAX_USERS);
    requests.push({ userIds: chunk.map((x) => x.userId), fromIST: chunk[0].last, toIST: todayIST });
  }
  const opts = retryDelayMs === undefined ? {} : { retryDelayMs };
  const schedule = requests.length === 0
    ? { days: new Map(), failed: false }
    : await loadScheduleRequests(supabase, requests, opts);
  if (schedule.failed) {
    return { streaks, asked: readable.length, scheduleFailed: true, vetoAsked: 0, vetoFailed: 0 };
  }
  const stale = readable.filter((x) => {
    const days = schedule.days.get(x.userId);
    return days !== undefined && lastDayIsStaleCopy(days.get(x.last));
  });
  const vetoes = await loadDayVetoes(
    supabase,
    stale.map((x) => ({ userId: x.userId, dates: [x.last] })),
    { label: "evaluate-rank-promotions", ...opts },
  );
  // A failed veto read needs no skip of its own: only stale users are asked, a failed one has no status, so
  // `completedInCloud` is false and `streakIsCurrent` refuses the stale last row (B-pass 4b-i seat A F4: the old
  // explicit skip was an equivalent mutant). It still counts in `vetoFailed`.
  for (const x of readable) {
    const fresh = streakIsCurrent(x.last, todayIST, schedule.days.get(x.userId) ?? null, {
      lastDayCompletedInCloud: completedInCloud(vetoes, x.userId, x.last),
    });
    if (fresh) streaks.set(x.userId, x.streak);
  }
  return {
    streaks,
    asked: readable.length,
    scheduleFailed: false,
    vetoAsked: stale.length,
    vetoFailed: vetoes.failedUsers.size,
  };
}

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

export const handler = async (
  req: Request,
  deps: EvaluateRankPromotionsDeps = realDeps(),
): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  // audit-2026-05-16 E.14.C — installed shared `isAuthorizedCronCall(req)`
  // gate (no prior inline check existed; cron caller relied on
  // `verify_jwt: false` alone). Survives Vault/env key rotation: verifies
  // JWT signature against SUPABASE_JWT_SECRET + role-claim ===
  // 'service_role'. CRON_SECRET opaque-token escape hatch preserved
  // inside the helper. Closes Test #16 P1-D drift class.
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[cron-auth-gate] unauthorized caller; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const requestId = crypto.randomUUID().split("-")[0];
  const logId = await logCronStart("evaluate-rank-promotions");
  const logCronEnd = deps.logCronEnd ?? logCronEndReal;

  // `{"dry_run": true}` computes and returns the would-be promotions and writes nothing (no `rank_promotions` upsert,
  // whose trigger sends the congrats push, migration 073; no ceremony row; no profile update). The cron sends `{}`.
  const body = await readCronRunBody(req);
  if (!body.ok) {
    console.error(`[evaluate-rank-promotions] request_id=${requestId} bad_request_body keys=${body.keys}`);
    await logCronEnd(logId, "failed", { httpStatus: 400, requestId, errorSummary: `bad_request_body keys=${body.keys}` });
    return new Response(
      JSON.stringify({ error: "bad_request", request_id: requestId }),
      { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
  const dryRun = body.dryRun;

  try {
    const supabase = deps.createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const now = deps.now ? deps.now() : new Date();
    const todayIST = deps.todayIST ? deps.todayIST() : istDateStr(now);
    const lapseGap = lapseGapPolicyOn();
    const readOpts = deps.retryDelayMs === undefined ? {} : { retryDelayMs: deps.retryDelayMs };

    // 1. Pull the user roster (id + signup time).
    //    OI-79: paged. This is the WHOLE roster with no filter, so it is the
    //    first read in this function to hit db-max-rows — at 1000 users every
    //    later signup would silently stop being evaluated for promotion.
    let users: Array<Record<string, unknown>> | null = null;
    let usersErr: unknown = null;
    try {
      users = await fetchAllPages<Record<string, unknown>>(
        () => supabase.from("users").select("id, created_at"),
        { orderBy: "id", label: "evaluate-rank-promotions roster" },
      );
    } catch (e) {
      usersErr = e;
    }

    if (usersErr || !users) {
      console.error(`[evaluate-rank-promotions] request_id=${requestId}`, usersErr);
      await logCronEnd(logId, "failed", {
        httpStatus: 500,
        requestId,
        errorSummary: String(usersErr),
      });
      return new Response(
        JSON.stringify({ error: "Internal server error", request_id: requestId }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // OPT-E — pre-fetch reads that were previously issued once PER USER
    // (user_progress, rank_promotions, user_profile.current_rank_code) in a
    // single .in() call each. Reduces N*3 queries/tick to 3. Read totalWorkouts
    // (COUNT below) stays per-user (COUNT batching needs a GROUP BY RPC); the
    // completion reads (4b-i) are lazy per user and window, only for users the
    // walk brings to a completion rung (a year or more in).
    // Batch-read-in-a-whole-batch-cron → throw (Unit C §2.24 precedent,
    // matches the users-roster-fetch abort above: a failed pre-fetch here is as
    // fatal as a failed roster fetch, not a per-user condition).
    const userIds = (users as Array<Record<string, unknown>>).map((u) => u.id as string);
    const [progressBatch, ranksBatch, profileBatch] = await Promise.all([
      fetchInChunks(
        supabase,
        "user_progress",
        "user_id, current_streak_days, deployments_complete, last_workout_date",
        userIds,
        "id",
      ),
      // rank_promotions is the multi-row-per-user one — see the note in
      // fetchInChunks for why chunking alone did not bound it.
      fetchInChunks(supabase, "rank_promotions", "user_id, rank_code", userIds, "id"),
      fetchInChunks(supabase, "user_profile", "user_id, current_rank_code, onboarding_completed_at", userIds, "id"),
    ]);
    const prefetchErr = progressBatch.error ?? ranksBatch.error ?? profileBatch.error;
    if (prefetchErr) {
      console.error(`[evaluate-rank-promotions] request_id=${requestId} pre-fetch batch err`, prefetchErr);
      await logCronEnd(logId, "failed", {
        httpStatus: 500,
        requestId,
        errorSummary: String(prefetchErr),
      });
      return new Response(
        JSON.stringify({ error: "Internal server error", request_id: requestId }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }
    const progressMap = buildUserProgressMap(progressBatch.data ?? []);
    const ranksMap = buildRankPromotionsMap(ranksBatch.data ?? []);
    const currentRankMap = buildCurrentRankMap(profileBatch.data ?? []);
    const stampMap = buildOnboardingStampMap(profileBatch.data ?? []);

    // 2. Streaks the app would show today (R8). A failed read leaves those users at 0 (fail closed).
    const fresh = await freshStreaks(
      supabase,
      userIds.map((id) => {
        const p = progressMap.get(id);
        return {
          userId: id,
          streak: typeof p?.current_streak_days === "number" ? p.current_streak_days : 0,
          lastWorkoutDate: p?.last_workout_date,
        };
      }),
      todayIST,
      deps.retryDelayMs,
    );

    let evaluated = 0;
    let promoted = 0;
    let wouldPromoteUsers = 0;
    let weeksUnreadable = 0;
    const wouldPromoteByRank: Record<string, number> = {};
    const completionAsked = new Set<string>();
    const completionFailed = new Set<string>();

    for (const u of users as Array<Record<string, unknown>>) {
      const userId = u.id as string;
      // Decision 2: weeks of service from the onboarding stamp (absent: users.created_at). Null = not readable: no
      // weeks gate passes (NaN fails `qualifies`).
      const weeks = rankServiceWeeksOf(stampMap.get(userId), u.created_at, now.getTime());
      if (weeks === null) weeksUnreadable++;
      const weeksSinceSignup = weeks ?? Number.NaN;

      // Total workouts done (cloud source of truth): DISTINCT completed days
      // (distinct `workout_logs.date`), like the client's
      // `completedWorkoutDayCount`. A head ROW count over-counted the dates that
      // carry two rows (coach workout parity 2, OI-492).
      // Unit C (§2.24) — per-user reads in this whole-batch cron CAPTURE the error
      // and SKIP just this user (console.error + continue, matching the insert-error
      // idiom at the upsert below). Pre-fix a silent failure coerced to `?? 0` / null
      // → a WRONG rank state (streak/workouts/deployments read as 0) → a generic or
      // mis-graded promotion ceremony. A top-level throw would zero the WHOLE day's
      // promotions, so skip-one-user (self-heals next daily run) is correct here.
      let totalWorkouts: number;
      try {
        const res = await fetchPagesBounded<{ date: string | null }>(
          (withCount) =>
            supabase
              .from("workout_logs")
              .select("id, date", withCount ? { count: "exact" } : undefined)
              .eq("user_id", userId),
          {
            orderBy: [{ column: "id" }],
            maxPages: 20,
            label: "evaluate-rank-promotions workout-days",
          },
        );
        // A cut would UNDER-count: fail this user, never show a wrong number.
        if (res.truncated) throw new Error("workout_logs read truncated");
        totalWorkouts = countDistinctDates(res.rows);
      } catch (e) {
        // Skip this user (self-heals next night); a top-level throw would zero
        // the whole night's promotions.
        console.error(`[evaluate-rank-promotions] user=${userId} totalWorkouts err`, e);
        continue;
      }

      // OPT-E — progress row comes from the batch pre-fetch above (was a
      // per-user .maybeSingle() query; absent-from-map = no row for this user,
      // same as the old query's `data: null` — NOT an error, so `?? 0` below
      // still carries the same meaning it always did).
      const progressRow = progressMap.get(userId) ?? null;

      // Lazy, memoised per window: read only when the walk reaches a completion rung (R5-S3 / R6-S2).
      const rateByWindow = new Map<number, Promise<number>>();
      const completionRateProvider = (windowWeeks: number): Promise<number> => {
        let p = rateByWindow.get(windowWeeks);
        if (!p) {
          completionAsked.add(userId);
          p = (async () => {
            const inp = await loadCompletionInputs(supabase, [userId], todayIST, windowWeeks, readOpts);
            if (inp.failedUsers.has(userId) || !inp.bounds.has(userId)) {
              completionFailed.add(userId);
              return -1.0;
            }
            return completionRateOverWindow(
              inp.rows.get(userId),
              inp.bounds.get(userId) ?? null,
              todayIST,
              windowWeeks,
              lapseGap,
            );
          })();
          rateByWindow.set(windowWeeks, p);
        }
        return p;
      };

      const state: EvalState = {
        streak: fresh.streaks.get(userId) ?? 0,
        totalWorkouts,
        weeksSinceSignup,
        deploymentsComplete:
          (progressRow?.deployments_complete as number | undefined) ?? 0,
        // Ruling (e): whole IST days; null (absent, malformed, future) passes.
        lastWorkoutDaysAgo: daysSinceLastWorkoutIst(progressRow?.last_workout_date, todayIST),
        completionRateProvider,
      };

      const winner = await highestQualified(state);
      const eligibleCodes = ranksUpTo(winner.code).map((r) => r.code);

      // OPT-E — what's already on file, from the batch pre-fetch above (was a
      // per-user .select().eq() query). Absent-from-map = no earned ranks yet
      // for this user, same as the old query's empty array.
      const existingCodes = ranksMap.get(userId) ?? new Set<string>();

      const toInsert = eligibleCodes
        .filter((c) => !existingCodes.has(c))
        .map((c) => ({
          user_id: userId,
          rank_code: c,
          trigger_type: "combined",
          trigger_metadata: {
            streak: state.streak,
            total_workouts: state.totalWorkouts,
            weeks: weeks,
            source: "cron",
          },
        }));

      if (dryRun) {
        // Only an announced promotion counts: the floor rung is history, never a ceremony or a push (8b1f3d; B-pass
        // 4b-i seat A F5).
        const announced = toInsert.filter((row) => !isFloorRank(row.rank_code));
        if (announced.length > 0) {
          wouldPromoteUsers++;
          for (const row of announced) {
            wouldPromoteByRank[row.rank_code] = (wouldPromoteByRank[row.rank_code] ?? 0) + 1;
          }
        }
        evaluated += 1;
        continue;
      }

      if (toInsert.length > 0) {
        const { error: insertErr } = await supabase
          .from("rank_promotions")
          .upsert(toInsert, { onConflict: "user_id,rank_code" });
        if (insertErr) {
          console.error(
            `[evaluate-rank-promotions] user=${userId} insert err`,
            insertErr,
          );
          continue;
        }
        promoted += toInsert.length;

        // Insert a Captain-voice ceremony row in ai_coach_interactions for
        // each newly-earned rank, in ladder order. The client surfaces these
        // via _restoreCoachInteractions → coachBox → ChatHistoryNotifier.
        //
        // We reconstruct "old rank" as the highest code already on file
        // before this batch (existingCodes), falling back to the floor rung
        // for a brand-new user. Then we walk the toInsert list in ladder
        // order. Diagnose 8b1f3d: the floor rung itself gets no ceremony
        // (its row above is history only), so a first run inserting the
        // floor + SD1 yields exactly one ceremony, floor -> SD1.
        const ladderOrder = LADDER.map((r) => r.code);
        const sortedNew = toInsert
          .map((row) => row.rank_code)
          .filter((c) => !isFloorRank(c))
          .sort(
            (a, b) => ladderOrder.indexOf(a) - ladderOrder.indexOf(b),
          );

        // Determine the starting "previous" rank for ceremony sequencing.
        let prevCode: string = existingCodes.size > 0
          ? [...existingCodes].sort(
              (a, b) => ladderOrder.indexOf(a) - ladderOrder.indexOf(b),
            ).at(-1)! // highest existing rank before this batch
          : LADDER[0].code;

        for (const newCode of sortedNew) {
          const ceremonyText = formatPromotionCeremony({
            oldRankAddress: rankAddressFor(prevCode),
            oldRankCode: prevCode,
            newRankCode: newCode,
            newRankDisplay: rankDisplayFor(newCode),
            newRankAddress: rankAddressFor(newCode),
            totalWorkouts: state.totalWorkouts,
            weeksHeld: state.weeksSinceSignup,
          });

          const { error: ceremonyErr } = await supabase
            .from("ai_coach_interactions")
            .insert({
              user_id: userId,
              channel: "promotion_ceremony",
              user_message: "",
              ai_response: ceremonyText,
              model_used: "ceremony_template",
              created_at: now.toISOString(),
            });

          if (ceremonyErr) {
            // Non-fatal — log but keep going. The rank_promotion row is
            // already committed; a missing ceremony message is recoverable.
            console.warn(
              `[evaluate-rank-promotions] user=${userId} ceremony insert err for ${newCode}`,
              ceremonyErr,
            );
          }

          prevCode = newCode;
        }
      }

      // Sync denormalized current rank — only ever PROMOTE, never demote.
      //
      // Diagnose 3a7b9f (2026-05-27): pre-fix the cron unconditionally
      // overwrote `current_rank_code` with `winner.code` (the currently-
      // qualifying ceiling). When a user broke a sailor-track streak gate
      // (e.g. SD1 → streakAtLeast: 7), `winner.code` recomputed to SD2 and
      // the user was silently demoted. Rank is permanent: `rank_promotions`
      // is the append-only event log; `user_profile.current_rank_code` is
      // its denormalization and must monotonically increase.
      // OPT-E — current_rank_code comes from the batch pre-fetch above (was a
      // per-user .maybeSingle() query). Absent-from-map = no profile row yet,
      // same as the old query's `data: null`.
      const currentCode = currentRankMap.get(userId) ?? null;
      const currentOrdinal = currentCode === null
        ? -1
        : (LADDER.find((r) => r.code === currentCode)?.ordinal ?? -1);
      if (winner.ordinal > currentOrdinal) {
        await supabase.from("user_profile").update({
          current_rank_code: winner.code,
          current_rank_achieved_at: now.toISOString(),
        }).eq("user_id", userId);
      }

      evaluated += 1;
    }

    // Run status (R5-S6 / R6-S1): a read that failed for SOME users is `success` with `error_summary`; one that failed
    // for EVERY user it was asked for ends `failed` (it pages, migration 139). A dry run stays `success`.
    const vetoAllFailed = fresh.vetoAsked > 0 && fresh.vetoFailed === fresh.vetoAsked;
    const completionAllFailed = completionAsked.size > 0 && completionFailed.size === completionAsked.size;
    const scheduleFailed = fresh.scheduleFailed && fresh.asked > 0;
    const summary = [
      ...(dryRun ? ["dry_run"] : []),
      ...(scheduleFailed ? [`schedule_read_failed users=${fresh.asked}`] : []),
      ...(fresh.vetoFailed > 0 ? [`veto_read_failed users=${fresh.vetoFailed}`] : []),
      ...(completionFailed.size > 0 ? [`completion_read_failed=${completionFailed.size}`] : []),
      ...(weeksUnreadable > 0 ? [`weeks_unreadable=${weeksUnreadable}`] : []),
    ].join("; ");
    const runStatus = !dryRun && (scheduleFailed || vetoAllFailed || completionAllFailed) ? "failed" : "success";
    console.log(
      `[evaluate-rank-promotions] request_id=${requestId} evaluated=${evaluated} promoted=${promoted} ` +
        `streak_read=${fresh.asked} streak_fresh=${fresh.streaks.size} completion_read=${completionAsked.size} ` +
        `completion_read_failed=${completionFailed.size} dry_run=${dryRun}`,
    );
    await logCronEnd(logId, runStatus, { httpStatus: 200, requestId, ...(summary ? { errorSummary: summary } : {}) });
    return new Response(
      JSON.stringify({
        status: "success",
        evaluated,
        promoted,
        request_id: requestId,
        streak_read: fresh.asked,
        streak_fresh: fresh.streaks.size,
        ...(dryRun
          ? { dry_run: true, would_promote_users: wouldPromoteUsers, would_promote_by_rank: wouldPromoteByRank }
          : {}),
        ...(scheduleFailed ? { schedule_read_failed: true } : {}),
        ...(fresh.vetoFailed > 0 ? { veto_read_failed: fresh.vetoFailed } : {}),
        ...(completionFailed.size > 0 ? { completion_read_failed: completionFailed.size } : {}),
        ...(weeksUnreadable > 0 ? { weeks_unreadable: weeksUnreadable } : {}),
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    console.error(`[evaluate-rank-promotions] request_id=${requestId}`, err);
    await logCronEnd(logId, "failed", {
      httpStatus: 500,
      requestId,
      errorSummary: String(err),
    });
    return new Response(
      JSON.stringify({ error: "Internal server error", request_id: requestId }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
};

/** The production wiring: the real function itself (no call text here). */
export function realDeps(): EvaluateRankPromotionsDeps {
  return { createClient };
}

if (import.meta.main) {
  // Wrapped, not `serve(handler)`: serve's Handler passes `(req, connInfo)`
  // and handler's second parameter is deps.
  serve((req) => handler(req));
}
