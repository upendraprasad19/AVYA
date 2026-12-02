import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { istDateStr } from "../_shared/ist_date.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { logCronEnd, logCronStart } from "../_shared/cron_telemetry.ts";
import { fetchAllByIds, fetchAllPages } from "../_shared/paged_fetch.ts";
import { excludeDeletedLogs, liveLogsForWindow } from "./live_log_filter.ts";
import { completedDayCounts, mergeMonotonicTotal } from "./completed_days.ts";
import { buildDayMap, istDatesEnding, windowLogIds } from "../_shared/exercise_day.ts";
import { loadCompletionRates } from "../_shared/schedule_completion.ts";

/** The completion read's share of the run (ms); the function's wall clock is longer (hermes 4c HA F2). */
export const COMPLETION_READ_BUDGET_MS = 90_000;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

interface WorkoutLog {
  user_id: string;
  exercise_id: string;
  exercise_name: string;
  weight_kg: number | null;
  reps: number | null;
  completed_at: string;
  date: string; // the RESOLVED workout day (IST), not the write time
}

/**
 * Calculates experience level based on 4 weeks of workout data.
 *
 * Scoring:
 * - Weight progression: Did they increase weight on key exercises? (0-25)
 * - Completion rate (0-25): the app's rank completion rule over the last 4 weeks (OI-538 Landing 4c,
 *   `_shared/schedule_completion.ts`: the week strip's rows, rest / moved / dropped / pre_onboarding left out, blank
 *   days between the first and the last row counted as missed, nothing after today); was every `scheduled_workouts`
 *   row since 28 days with no upper bound
 * - Exercise variety: Unique exercises used (0-25)
 * - Consistency: How many of the 4 weeks had at least 1 workout (0-25)
 *
 * Total: 0-100
 * beginner: 0-39, intermediate: 40-69, advanced: 70-100
 */
export function calculateExperienceLevel(
  logs: WorkoutLog[],
  completionRate: number,
): string {
  if (logs.length === 0) return "beginner";

  // --- Weight Progression Score (0-25) ---
  // Group logs by exercise, check if weight increased over the 4 weeks
  const exerciseWeights: Record<string, { date: string; weight: number }[]> = {};
  for (const log of logs) {
    if (log.weight_kg && log.weight_kg > 0) {
      const key = log.exercise_id ?? log.exercise_name;
      if (!exerciseWeights[key]) exerciseWeights[key] = [];
      exerciseWeights[key].push({ date: log.date, weight: log.weight_kg });
    }
  }

  let progressingExercises = 0;
  let totalWeightedExercises = 0;
  for (const entries of Object.values(exerciseWeights)) {
    if (entries.length < 2) continue;
    totalWeightedExercises++;
    const sorted = entries.sort(
      (a, b) => new Date(a.date).getTime() - new Date(b.date).getTime(),
    );
    const firstWeight = sorted[0].weight;
    const lastWeight = sorted[sorted.length - 1].weight;
    if (lastWeight > firstWeight) progressingExercises++;
  }

  const progressionScore =
    totalWeightedExercises > 0
      ? Math.round((progressingExercises / totalWeightedExercises) * 25)
      : 0;

  // --- Completion Rate Score (0-25) --- (the app's rule; 0 when nothing was scheduled, as before)
  const completionScore = Math.round(Math.min(Math.max(completionRate, 0), 1) * 25);

  // --- Exercise Variety Score (0-25) ---
  const uniqueExercises = new Set(
    logs.map((l) => l.exercise_id ?? l.exercise_name),
  );
  // 15+ unique exercises in 4 weeks = max score
  const varietyScore = Math.round(Math.min(uniqueExercises.size / 15, 1) * 25);

  // --- Consistency Score (0-25) ---
  // How many of the 4 weeks had at least 1 workout logged
  const weeksWithWorkouts = new Set<number>();
  const now = new Date();
  for (const log of logs) {
    const logDate = new Date(log.date);
    const weekNum = Math.floor(
      (now.getTime() - logDate.getTime()) / (7 * 24 * 60 * 60 * 1000),
    );
    if (weekNum >= 0 && weekNum < 4) weeksWithWorkouts.add(weekNum);
  }
  const consistencyScore = Math.round((weeksWithWorkouts.size / 4) * 25);

  const totalScore =
    progressionScore + completionScore + varietyScore + consistencyScore;

  if (totalScore >= 70) return "advanced";
  if (totalScore >= 40) return "intermediate";
  return "beginner";
}

/**
 * Injectable seam (coach workout parity 2, S0). Only the client factory goes
 * through `deps`; auth and telemetry stay direct calls (the adoption contracts
 * pin them as literal call sites).
 */
export interface WeeklyRecalcDeps {
  createClient: typeof createClient;
}

export const handler = async (
  req: Request,
  deps: WeeklyRecalcDeps = realDeps(),
): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  // ── Auth gate added 2026-07-26 (diagnose c3f8a1, Hermes L23/L24).
  //
  // This function shipped verify_jwt=false with NO authentication of any kind
  // while creating a SERVICE-ROLE client below — so any unauthenticated POST
  // from anywhere on the internet could drive a full-fleet recalculation over
  // every user. It escaped every guard because it is scheduled by nothing (zero
  // cron.job rows) and its client constant `weeklyRecalcFunction` is declared
  // but never invoked, so neither the cron registry nor any call-site grep saw
  // it — while `cron_auth_adoption_test.dart` omitted it and
  // `cron_telemetry_adoption_test.dart` listed it, the two hand-maintained
  // lists disagreeing about what it even is.
  //
  // Exactly the F44 shape: an unguarded verify_jwt=false service-role endpoint
  // invisible because no list covered it.
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[weekly-recalc] unauthorized caller; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  // OI-21 / audit-2026-05-29 EF-2: in-function execution telemetry so the
  // alert_edge_function_health cron (migrations 076/077) can SEE weekly-recalc
  // failures via cron_call_log. pg_cron's job_run_details only reflects the
  // net.http_post dispatch, not the EF's actual HTTP outcome.
  //
  // Placed AFTER the gate above — before it, an anonymous caller would get an
  // unauthenticated INSERT into public.cron_call_log (see _shared/cron_auth.ts).
  const logId = await logCronStart("weekly-recalc");

  try {
    const start = Date.now();

    // Cron-shaped job: service-role client, authorized by the CRON_SECRET gate
    // above rather than by a caller JWT.
    const supabaseClient = deps.createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // audit-2026-05-11 H-8 — 4-week window now IST-anchored so the
    // weekly recalc covers IST weeks not UTC weeks (5h30m drift
    // would mis-align with the user's actual training calendar).
    // L1b (plan B3): the window is exactly 28 IST dates ending today. The
    // summary rows are selected by `workout_log_id` (UUID v5 of each date,
    // `_shared/exercise_day.ts`), NOT by `completed_at` — that is the write
    // time, so an edited old log would sit inside a `completed_at` window while
    // belonging to a day outside it.
    const windowDates = istDatesEnding(28);
    const dayMap = await buildDayMap();
    const logIds = await windowLogIds(windowDates);

    // ── STEP 1: Bulk fetch ALL data in 2 parallel reads ──
    // Read from workout_log_exercises (per-exercise data) instead of workout_logs
    // (which now stores summary rows after sync refactor). All-user read:
    // `idx_wle_workout_log_id` serves the `.in("workout_log_id", ...)`.
    const [rawLogs, planRows, completedLogRows] = await Promise.all([
      fetchAllByIds<{ id: number | string; user_id: string; workout_log_id: string | null; exercise_id: string; exercise_name: string; set_number: number | null; is_pr: boolean | null; weight_kg: number | null; reps: number | null; completed_at: string; deleted_at: string | null }>(
        (chunk) =>
          supabaseClient
            .from("workout_log_exercises")
            // OI-246 follow-up (round-2 review finding P2, 2026-09-29): deleted_at
            // is selected so a deleted-and-tombstoned row can be excluded below
            // (migrations 150/151 suffix exercise_id on delete, which would
            // otherwise fragment the variety score and weight-progression
            // grouping). L1b adds id / workout_log_id / set_number for the
            // one-live-row-per-key rule and the day resolution.
            .select(
              "id, user_id, workout_log_id, exercise_id, exercise_name, set_number, is_pr, weight_kg, reps, completed_at, deleted_at",
            )
            .in("workout_log_id", chunk),
        logIds,
        { orderBy: "id", label: "weekly-recalc wle" }, // OI-79: PK — the only stable page key.
      ),
      // OI-538 Landing 4c: the users who have a schedule are the users with a plan row (the week rows' manifest);
      // `scheduled_workouts` is no longer read (a push-only copy with no cloud delete). Paged by its PK.
      fetchAllPages<{ user_id: string }>(
        () => supabaseClient.from("user_workout_plan").select("user_id"),
        { orderBy: "user_id", label: "weekly-recalc plan users" },
      ),
      // Completed days: `workout_logs` is the cloud mirror of `wlog_<date>`
      // (written by `markCompleted` only), the same set the client counts in
      // `completedWorkoutDayCount`. The floor for `total_workouts_done` comes
      // from here, never from exercise rows, so a partial day cannot lift it.
      // Same 28 IST dates as the window above (OI-492).
      // This read only feeds a floor that can RAISE the lifetime counter, so
      // its failure must not veto the tick (B-pass S1-F1): on error the map
      // is empty, `mergeMonotonicTotal` keeps every stored total, and the
      // experience levels are still written. Next Sunday raises the floor.
      fetchAllPages<{ id: number | string; user_id: string; date: string | null }>(
        () =>
          supabaseClient
            .from("workout_logs")
            .select("id, user_id, date")
            .gte("date", windowDates[0])
            .lte("date", windowDates[27]),
        { orderBy: "id", label: "weekly-recalc completed-days" },
      ).catch((err) => {
        console.error(
          `[weekly-recalc] completed-days read failed; total_workouts_done kept as stored this tick`,
          err,
        );
        return [] as Array<{ id: number | string; user_id: string; date: string | null }>;
      }),
    ]);
    const completedByUser = completedDayCounts(completedLogRows);

    // OI-246 follow-up (round-2 review finding P2) — exclude tombstoned rows
    // BEFORE deriving allLogs, so a deleted exercise log never reaches the
    // exercise-variety / weight-progression grouping below (see the fetch
    // comment above for why this matters specifically for this table).
    // L1b (B1/B3): then ONE live row per (user, day, exercise), in-window by
    // RESOLVED day, `date` = that day (not the write time).
    const liveRawLogs = liveLogsForWindow(excludeDeletedLogs(rawLogs), dayMap, windowDates);

    const allLogs: WorkoutLog[] = liveRawLogs;

    console.log(
      `weekly-recalc: fetched ${allLogs.length} logs, ${planRows.length} plan users in ${Date.now() - start}ms`,
    );

    // ── STEP 2: Group by user_id in JavaScript ──
    const logsByUser = new Map<string, WorkoutLog[]>();
    for (const log of allLogs) {
      const list = logsByUser.get(log.user_id);
      if (list) {
        list.push(log);
      } else {
        logsByUser.set(log.user_id, [log]);
      }
    }

    // Every user with logs or a schedule (a user might have logs but no schedule, or vice versa).
    const candidates = new Set<string>([
      ...logsByUser.keys(),
      ...planRows.map((r) => r.user_id).filter((u) => typeof u === "string" && u.length > 0),
    ]);

    // The completion rate, as the app computes it (OI-538 Landing 4c). A user whose schedule could not be read in
    // full is LEFT OUT of this run: their stored level stays (a -1 or a 0 would score down and demote every level),
    // recorded as `schedule_read_failed users=<n>`.
    // Chunks read 4 at a time; no new chunk starts after COMPLETION_READ_BUDGET_MS of the run (hermes 4c HA F2), so the
    // writes and the cron row's end still happen inside the function's wall clock. Users not reached keep their level.
    const completion = await loadCompletionRates(supabaseClient, [...candidates], istDateStr(), 4, true, {
      deadlineMs: start + COMPLETION_READ_BUDGET_MS,
    });
    const scheduleFailed = completion.failedUsers.size;
    if (scheduleFailed > 0) {
      console.error(`[weekly-recalc] schedule_read_failed users=${scheduleFailed}: their stored levels are kept this run`);
    }
    const allUserIds = new Set<string>([...candidates].filter((u) => !completion.failedUsers.has(u)));

    console.log(
      `weekly-recalc: grouped data for ${allUserIds.size} users in ${Date.now() - start}ms`,
    );

    // ── STEP 3: Calculate experience level for each user locally ──
    const levels = new Map<string, string>();
    const workoutCounts = new Map<string, number>();

    for (const userId of allUserIds) {
      const userLogs = logsByUser.get(userId) || [];
      const level = calculateExperienceLevel(userLogs, completion.rates.get(userId) ?? 0);
      levels.set(userId, level);
      // Distinct COMPLETED days (workout_logs.date), not exercise rows and not
      // partial days: see completedLogRows above.
      workoutCounts.set(userId, completedByUser.get(userId) ?? 0);
    }

    console.log(
      `weekly-recalc: calculated levels for ${levels.size} users in ${Date.now() - start}ms`,
    );

    // ── STEP 4: Batch UPDATE in chunks of 100 concurrent upserts ──
    const BATCH_SIZE = 100;
    const userIds = Array.from(allUserIds);
    let processed = 0;
    let errors = 0;
    const nowIso = new Date().toISOString();

    // Diagnose 3a7b9f (2026-05-27, c2 audit finding): `total_workouts_done`
    // is a LIFETIME monotonic counter incremented by client at workout
    // completion (train_provider.dart:1420). Pre-fix this cron overwrote
    // it with the count of distinct dates from the LAST 4 WEEKS of
    // workout_log_exercises (recompute window at line 174-176 + line 251).
    // For any user who trained more than 4 weeks ago, the recalc would
    // silently DECREASE their lifetime counter every Sunday. Defense:
    // pre-fetch existing values and apply GREATEST in the upsert payload.
    // Same monotonic-field-recompute class as the rank demotion fix.
    // OI-79 round-2: this read destructured `data` but NOT `error`, so a failed
    // query coerced to `rows ?? []`, `existingProgress` stayed EMPTY, and the
    // GREATEST guard directly below had nothing to compare against — silently
    // re-opening diagnose 3a7b9f (every user's LIFETIME total_workouts_done
    // overwritten with a 4-week count each Sunday). The defense against a
    // monotonic demotion was itself unguarded.
    //
    // Truncation was never the risk here — BATCH_SIZE=100 against a
    // one-row-per-user table is 100 rows — so this is routed through
    // fetchAllByIds for its THROW-on-error semantics, not for paging. A
    // failure now reaches the outer catch, the tick is recorded failed, and
    // next Sunday retries, instead of quietly demoting every user.
    const progressRows = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabaseClient
          .from("user_progress")
          .select("user_id, total_workouts_done")
          .in("user_id", chunk),
      userIds,
      { orderBy: "id", chunkSize: BATCH_SIZE, label: "weekly-recalc existing-progress" },
    );
    const existingProgress = new Map<string, number>();
    for (const row of progressRows) {
      existingProgress.set(
        row.user_id as string,
        (row.total_workouts_done as number | null) ?? 0,
      );
    }

    for (let i = 0; i < userIds.length; i += BATCH_SIZE) {
      const chunk = userIds.slice(i, i + BATCH_SIZE);

      const results = await Promise.all(
        chunk.map((userId) => {
          const recomputed = workoutCounts.get(userId) || 0;
          const existing = existingProgress.get(userId) || 0;
          const monotonicTotal = mergeMonotonicTotal(recomputed, existing);
          return supabaseClient
            .from("user_progress")
            .upsert(
              {
                user_id: userId,
                detected_experience_level: levels.get(userId),
                experience_last_calculated: nowIso,
                total_workouts_done: monotonicTotal,
              },
              { onConflict: "user_id" },
            )
            .then((res) => ({ userId, error: res.error }));
        }),
      );

      for (const result of results) {
        if (result.error) {
          console.error(
            `Failed to update experience for user ${result.userId}:`,
            result.error,
          );
          errors++;
        } else {
          processed++;
        }
      }
    }

    const totalTime = Date.now() - start;
    console.log(
      `weekly-recalc: processed ${processed} users, ${errors} errors in ${totalTime}ms`,
    );

    // A schedule read that failed for EVERY candidate wrote nothing: the run failed (it pages); a partial failure is a
    // summary item on a success row (those users keep their stored level until next Sunday).
    const allScheduleFailed = candidates.size > 0 && scheduleFailed === candidates.size;
    const status = allScheduleFailed ? "failed" : errors === 0 ? "success" : (errors > processed ? "failed" : "partial");
    const httpStatus = allScheduleFailed || errors > processed ? 500 : 200;
    const summary = [
      errors > 0 ? `${errors} user-update errors` : null,
      scheduleFailed > 0 ? `schedule_read_failed users=${scheduleFailed}` : null,
      completion.deadlineHit ? "completion_deadline_hit" : null,
    ].filter((x): x is string => x !== null).join("; ");
    // A deadline hit means users were not reached: the row ends `failed` so it pages, the response is unchanged.
    await logCronEnd(logId, httpStatus >= 400 || completion.deadlineHit ? "failed" : "success", {
      httpStatus,
      errorSummary: summary.length > 0 ? summary : undefined,
    });
    return new Response(
      JSON.stringify({
        status,
        users_processed: processed,
        errors,
        total_users: allUserIds.size,
        total_logs: allLogs.length,
        plan_users: planRows.length,
        schedule_read_failed: scheduleFailed,
        duration_ms: totalTime,
      }),
      {
        status: httpStatus,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Sanitised 5xx: never leak raw exception / SQL text.
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[weekly-recalc] request_id=${requestId}`, err);
    await logCronEnd(logId, "failed", {
      httpStatus: 500,
      requestId,
      errorSummary: String(err),
    });
    return new Response(
      JSON.stringify({ error: "Internal server error", request_id: requestId }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
};

/** The production wiring: the real function itself (no call text here). */
export function realDeps(): WeeklyRecalcDeps {
  return { createClient };
}

if (import.meta.main) {
  // Wrapped, not `serve(handler)`: serve's Handler passes `(req, connInfo)`
  // and handler's second parameter is deps.
  serve((req) => handler(req));
}
