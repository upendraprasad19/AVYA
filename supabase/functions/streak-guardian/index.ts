/**
 * streak-guardian — Daily 20:00 IST (8 PM, 14:30 UTC) cron.
 *
 * Finds users with a live streak of 7+ days (OI-598, `_shared/streak_risk.ts`, the app's coach-card rule) who have
 * NOT logged a workout today.
 * Sends a push notification via OneSignal to nudge them, only when the app agrees (OI-538 Landing 4a, diagnose
 * 85e99f): today is a `planned` day on Home's week strip (`_shared/strip_day.ts`) and the stored streak is still the
 * value the app's walk returns today (`_shared/streak_fresh.ts`), both read from the app's schedule
 * (`_shared/schedule_rows.ts`). The week row lags a day edit until the next plan push, so (hermes folds H-1 / H-2,
 * `_shared/schedule_vetoes.ts`) today's `scheduled_workouts` status vetoes a planned day, a day naming a deleted
 * template is not planned, and a `last_workout_date` the week row still reads `planned` counts as completed when its
 * `scheduled_workouts` row reads `completed`. A failed schedule read (after one retry) sends nobody and ends the
 * cron row `failed`; a failed veto read sends nobody in that chunk.
 *
 * First month 3e: before the streak messages, whoever trains mornings and missed today's workout is asked "What got in
 * the way?" (`_shared/missed_question.ts`); whoever was asked gets no streak message. Its failure stops nothing.
 *
 * First month 5: on a Sunday whoever gets the free recap (`_shared/free_recap.ts`) gets neither.
 *
 * Body `{"dry_run": true}` (cron auth still required): computes and returns the counters, sends nothing and marks
 * nothing; its `cron_call_log` row carries `error_summary` `dry_run` and stays `success`. An empty body or `{}` is a
 * real run; any other body answers 400 and ends the row `failed` (`_shared/cron_run_body.ts`).
 *
 * Respects the user's streak_alerts setting, read via
 * _shared/notification_prefs.ts from user_preferences.notification_preferences
 * (legacy snapshot as fallback — OI-98 / e4a1b7).
 */

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { sendPushNotification, sendPushNotificationDetailed } from "../_shared/send_notification.ts";
import { freeRecapTonight } from "../_shared/free_recap.ts";
import { askThisEvening, type EveningRun, missedQuestionOn } from "../_shared/missed_question.ts";
import { markProactiveSent, shouldSendProactive } from "../_shared/proactive_dedup.ts";
import {
  fetchNotificationPrefsDetailed,
  isNotificationEnabled,
} from "../_shared/notification_prefs.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { logCronStart, logCronEnd as logCronEndReal } from "../_shared/cron_telemetry.ts";
import { fetchAllByIds, fetchAllPages } from "../_shared/paged_fetch.ts";
import { loadPartialDays, type PartialDayInfo } from "../_shared/partial_day_loader.ts";
import { STREAK_RISK_MIN_DAYS, streakRiskEligible } from "../_shared/streak_risk.ts";
import { addDaysToKey, loadScheduleDays, loadScheduleRequests, SCHEDULE_ROWS_MAX_USERS } from "../_shared/schedule_rows.ts";
import { completedInCloud, isGhostDay, loadDayVetoes, vetoedByCloudStatus } from "../_shared/schedule_vetoes.ts";
import { readCronRunBody } from "../_shared/cron_run_body.ts";
import { isMutedDay, stripDayStatusOf } from "../_shared/strip_day.ts";
import { STREAK_FRESH_MAX_SPAN_DAYS, streakIsCurrent } from "../_shared/streak_fresh.ts";
import { selectStreakMessage } from "./message.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

/**
 * Returns today's date in IST (UTC+5:30) as YYYY-MM-DD.
 */
function getTodayIST(): string {
  const now = new Date();
  const istOffset = 330 * 60 * 1000;
  const istDate = new Date(now.getTime() + istOffset);
  return istDate.toISOString().split("T")[0];
}

/**
 * Injectable seams (coach workout parity 2). The client factory, the loaders and
 * the push sender go through `deps`; auth and `logCronStart` stay direct calls
 * (the adoption contracts pin them as literal call sites). `logCronEnd` and
 * `todayIST` are optional test seams (4a B-pass): the handler binds
 * `const logCronEnd = deps.logCronEnd ?? logCronEndReal`, so every call keeps
 * its literal `logCronEnd(` text.
 */
export interface StreakGuardianDeps {
  createClient: typeof createClient;
  loadPartialDays: typeof loadPartialDays;
  loadScheduleRequests: typeof loadScheduleRequests;
  sendPushNotification: typeof sendPushNotification;
  /** First month 3e: the question's own loader, sender and time limit; absent = the real ones. */
  loadScheduleDays?: typeof loadScheduleDays;
  sendDetailed?: typeof sendPushNotificationDetailed;
  eveningDeadlineMs?: number;
  /** First month 5; absent = the real one. */
  freeRecapTonight?: typeof freeRecapTonight;
  /** Test seam (4a B-pass seat C F2): observes every cron-log end row; absent = the real `logCronEnd`. */
  logCronEnd?: typeof logCronEndReal;
  /** Test seam (4a B-pass seat C F5/F7): the IST date key of the run; absent = the real clock. */
  todayIST?: () => string;
}

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

/** The stored `last_workout_date` as a date key, or null. */
function lastWorkoutKey(v: unknown): string | null {
  if (typeof v !== "string") return null;
  const k = v.slice(0, 10);
  return DATE_KEY.test(k) ? k : null;
}

/**
 * Call-site guard around the partial-day loader (B4-F4): the real loader never
 * throws, but an injected or future one must not be able to abort the cron.
 * A failure degrades to an empty map (every user gets today's family message).
 */
async function safeLoad(
  deps: StreakGuardianDeps,
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  todayIST: string,
): Promise<Map<string, PartialDayInfo>> {
  try {
    return await deps.loadPartialDays(supabase, userIds, todayIST);
  } catch (e) {
    console.error(`[partial-day] loader threw: ${e instanceof Error ? e.name : "unknown"}`);
    return new Map<string, PartialDayInfo>();
  }
}

// Audit C-4 (2026-05-11, closes-diagnose 7ad0c4): added CRON_SECRET / service-role-key gate.
export const handler = async (
  req: Request,
  deps: StreakGuardianDeps = realDeps(),
): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  // ── Audit 2026-05-16 / E.14.C — JWT signature + role-claim auth.
  //
  // See `supabase/functions/_shared/cron_auth.ts` for the rationale —
  // env-equality drift was the Test #16 P1-D root cause. CRON_SECRET
  // opaque-token path is preserved inside the helper as escape hatch.
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[cron-auth-gate] unauthorized caller; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const logId = await logCronStart("streak-guardian");
  const logCronEnd = deps.logCronEnd ?? logCronEndReal;
  const body = await readCronRunBody(req);
  if (!body.ok) {
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[streak-guardian] request_id=${requestId} bad_request_body keys=${body.keys}`);
    await logCronEnd(logId, "failed", { httpStatus: 400, requestId, errorSummary: `bad_request_body keys=${body.keys}` });
    return new Response(
      JSON.stringify({ error: "bad_request", request_id: requestId }),
      { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
  const dryRun = body.dryRun;

  try {
    const supabase = deps.createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const todayIST = deps.todayIST ? deps.todayIST() : getTodayIST();

    // First month 5: the Sunday recap is the one message of that evening.
    const recap = await (deps.freeRecapTonight ?? freeRecapTonight)(supabase, todayIST);
    const asked: EveningRun = missedQuestionOn()
      ? await askThisEvening(
        supabase,
        { loadScheduleDays, sendDetailed: sendPushNotificationDetailed, ...deps },
        { todayIST, dryRun, not: recap },
      )
      : { told: new Set(), sent: 0, problems: [] };
    const askedStatus = !dryRun && asked.problems.length > 0 ? "failed" : "success";
    const askedSummary = [...(dryRun ? ["dry_run"] : []), ...asked.problems].join("; ");
    const askedCounts = dryRun ? { would_ask: asked.told.size } : { questions_sent: asked.sent };

    // 1. Find users with a live streak of 7+ days (OI-598: the app's "streak at risk" rule, founder 2026-12-16;
    //    it used to be 2+ finished streak WEEKS while the app's card needed 3+).
    //    OI-79: paged — an un-ranged read caps at 1000 with no error, so past
    //    1000 users on a streak the tail would silently stop being guarded.
    //
    //    The old guard here was `if (streakErr || !streakUsers || length === 0)`
    //    → log cron "success", return 200 "No users with streak > 2 weeks".
    //    That conflated a FAILED read with an EMPTY one: a broken query reported
    //    a healthy tick and nobody's streak got guarded, invisibly. Same class as
    //    diagnose a7e2c4 (Edge-Function reads coercing a failure into empty
    //    data). `fetchAllPages` throws, so the error now propagates to the outer
    //    catch → cron telemetry "failed" → next tick retries. The genuinely-empty
    //    case still exits 200.
    const streakUsers = (await fetchAllPages<Record<string, unknown>>(
      () =>
        supabase
          .from("user_progress")
          // `current_streak_days` is selected AND gated on, not just selected:
          // eligibility used to read ONLY `current_streak_weeks` while the message
          // body quoted `current_streak_days` from the daily snapshot — two caches
          // refreshed by different writers on different schedules. When they
          // disagreed the push contradicted itself in a single notification.
          // Founder's account 2026-08-05: current_streak_weeks=4 (frozen; last
          // workout 2026-05-22) but current_streak_days=0 → "Don't break your
          // 28-day streak" landed beside "streak at 0 days". Both numbers now come
          // from THIS row, so they cannot disagree, and a user whose live streak is
          // already 0 is never told they have one to protect (diagnose e3b9d7).
          // OI-598: the days gate is now the whole rule, `STREAK_RISK_MIN_DAYS`
          // (7); the weeks gate is gone.
          .select("user_id, current_streak_days, last_workout_date")
          .gte("current_streak_days", STREAK_RISK_MIN_DAYS),
      { orderBy: "id", label: "streak-guardian streak-users" },
    )).filter((u) => streakRiskEligible(u.current_streak_days as number) && !asked.told.has(u.user_id as string) &&
      !recap.has(u.user_id as string));

    if (streakUsers.length === 0) {
      await logCronEnd(logId, askedStatus, { httpStatus: 200, ...(askedSummary ? { errorSummary: askedSummary } : {}) });
      return new Response(
        JSON.stringify({
          status: "success",
          message: "No users with a 7+ day streak",
          users_checked: 0,
          ...askedCounts,
          ...(dryRun ? { dry_run: true } : {}),
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const userIds = streakUsers.map((u: Record<string, unknown>) => u.user_id as string);

    // 2. Check which of these users have logged a workout today.
    //    OI-79 — Class 1 (silently WRONG). This set EXCLUDES users who already
    //    trained, so anything missing from it becomes a false "your streak is at
    //    risk" push to someone who worked out hours ago.
    //    Two independent routes produced that outcome and both are closed here:
    //    (a) truncation past db-max-rows — no error, just a short list; and
    //    (b) the read did not destructure `error` at all, so a genuine query
    //        failure coerced to `?? []` = "nobody logged today" = alert everyone.
    //        That is the a7e2c4 bug class; this site was missed by that sweep.
    //    `fetchAllByIds` pages, chunks, and throws — all three routes closed.
    const todayLogs = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabase
          .from("workout_logs")
          .select("user_id")
          .in("user_id", chunk)
          .eq("date", todayIST),
      userIds,
      { orderBy: "id", label: "streak-guardian today-logs" },
    );

    const loggedUserIds = new Set(
      (todayLogs ?? []).map((l: Record<string, unknown>) => l.user_id as string),
    );

    // 3. Filter to users who have NOT logged today.
    const atRiskUsers = streakUsers.filter(
      (u: Record<string, unknown>) => !loggedUserIds.has(u.user_id as string),
    );

    if (atRiskUsers.length === 0) {
      await logCronEnd(logId, askedStatus, { httpStatus: 200, ...(askedSummary ? { errorSummary: askedSummary } : {}) });
      return new Response(
        JSON.stringify({
          status: "success",
          message: "All streak users have logged today",
          users_checked: streakUsers.length,
          ...askedCounts,
          ...(dryRun ? { dry_run: true } : {}),
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // 3b. The app's day rules (OI-538 Landing 4a). A user whose `last_workout_date` is null, malformed, after
    //     today (migration 156 allows IST today + 1) or more than 56 days back is not fresh: no read, no send. The
    //     rest are sorted by `last_workout_date` and cut into 100-user chunks, each read over [its own earliest
    //     last_workout_date .. today] (at most 57 days; hermes fold H-6).
    const floorKey = addDaysToKey(todayIST, -STREAK_FRESH_MAX_SPAN_DAYS);
    const readable = atRiskUsers
      .map((u) => ({ u, last: lastWorkoutKey(u.last_workout_date) }))
      .filter((x): x is { u: Record<string, unknown>; last: string } =>
        x.last !== null && x.last >= floorKey && x.last <= todayIST
      )
      .sort((a, b) => (a.last < b.last ? -1 : a.last > b.last ? 1 : 0));
    const requests = [];
    for (let i = 0; i < readable.length; i += SCHEDULE_ROWS_MAX_USERS) {
      const chunk = readable.slice(i, i + SCHEDULE_ROWS_MAX_USERS);
      requests.push({ userIds: chunk.map((x) => x.u.user_id as string), fromIST: chunk[0].last, toIST: todayIST });
    }
    const schedule = requests.length === 0
      ? { days: new Map(), failed: false }
      : await deps.loadScheduleRequests(supabase, requests);
    let rowsRead = 0;
    for (const m of schedule.days.values()) rowsRead += m.size;
    // H-1 / H-2: today's and the last workout day's `scheduled_workouts` status, and the deleted templates, for the
    // users whose today the week row draws planned.
    const stripPlanned = schedule.failed ? [] : readable.filter((x) => {
      const today = schedule.days.get(x.u.user_id as string)?.get(todayIST);
      return !isMutedDay(today) && stripDayStatusOf(today, todayIST, todayIST) === "planned";
    });
    const vetoes = await loadDayVetoes(
      supabase,
      stripPlanned.map((x) => ({
        userId: x.u.user_id as string,
        dates: [todayIST, x.last],
        templateIds: [schedule.days.get(x.u.user_id as string)?.get(todayIST)?.template_id ?? null],
      })),
      { label: "streak-guardian" },
    );
    let todayPlanned = 0;
    let freshCount = 0;
    const candidates = stripPlanned.filter((x) => {
      const uid = x.u.user_id as string;
      if (vetoes.failedUsers.has(uid)) return false;
      const days = schedule.days.get(uid);
      if (vetoedByCloudStatus(vetoes, uid, todayIST) || isGhostDay(vetoes, uid, days?.get(todayIST))) return false;
      todayPlanned++;
      if (!streakIsCurrent(x.last, todayIST, days ?? null, {
        lastDayCompletedInCloud: completedInCloud(vetoes, uid, x.last),
      })) return false;
      freshCount++;
      return true;
    }).map((x) => x.u);
    const vetoFailed = vetoes.failedUsers.size;
    const vetoAllFailed = stripPlanned.length > 0 && vetoFailed === stripPlanned.length;
    const scheduleRowsEmpty = !schedule.failed && readable.length > 0 && rowsRead === 0;
    if (schedule.failed) {
      console.error("[streak-guardian] schedule_read_failed: no user is sent the streak push this run");
    }
    if (scheduleRowsEmpty) {
      console.error(`[streak-guardian] schedule_rows_empty: ${readable.length} users read, 0 rows`);
    }
    if (vetoFailed > 0) {
      console.error(`[streak-guardian] veto_read_failed users=${vetoFailed}: those users are not sent the streak push`);
    }

    // 4. Check notification preferences.
    //
    // OI-98 / e4a1b7 — ONE batched lookup instead of a per-user query inside
    // the loop, reading `user_preferences.notification_preferences` with the
    // legacy snapshot as fallback. `_shared/notification_prefs.ts` carries the
    // reasoning; the short version is that the snapshot copy was push-only,
    // destroyed on reinstall, and read from whichever row happened to be
    // newest.
    //
    // `Detailed` rather than the plain helper because THIS function
    // deliberately skips a user it cannot verify rather than risk a nudge they
    // switched off — so it needs "could not ask" kept apart from "asked, no
    // preferences set". The plain helper collapses both into ABSENT => SEND,
    // which is right for its six callers and wrong here.
    const { prefs: notifPrefs, degraded: prefsDegraded } =
      await fetchNotificationPrefsDetailed(
        supabase,
        candidates.map((u) => u.user_id as string),
      );
    if (prefsDegraded) {
      console.error(
        "[streak-guardian] preference lookup degraded — skipping all sends " +
          "rather than pushing to users whose streak_alerts may be off",
      );
    }

    // Partial coach days get the "N exercise(s) left" line. The loader receives
    // ONLY users that survive the preference gate (same pure predicate as the
    // per-user check in the loop; nothing new is read). Users blocked only by
    // the dedup gate are still loaded: that gate is a per-user DB read.
    const eligible = prefsDegraded ? [] : candidates
      .filter((u) => isNotificationEnabled(notifPrefs, u.user_id as string, "streak_alerts"))
      .map((u) => u.user_id as string);
    const partial = await safeLoad(deps, supabase, eligible, todayIST);

    let sent = 0;
    let wouldSend = 0;
    let skipped = 0;

    for (const user of candidates) {
      const userId = user.user_id as string;

      // Unit C (§2.24), preserved in DIRECTION through the OI-98 move:
      // a user with NO stored preferences still gets the nudge (a user whose
      // streak is on the line must), and only a GENUINE inability to read the
      // preferences skips them. `isNotificationEnabled` applies ABSENT => SEND,
      // so the first half needs no special case; `prefsDegraded` carries the
      // second.
      //
      // ⚠ ONE WAY THIS IS NOT IDENTICAL, stated rather than glossed (B-pass
      // Finding 4). The old per-user query failed per USER; `degraded` is
      // batch-wide, because `fetchAllByIds` raises on any page and one lost
      // page makes the whole lookup untrustworthy. So a transient error now
      // skips EVERY candidate this run instead of one. That is the same
      // direction (skip rather than risk an unwanted push) and it is
      // self-healing — the next scheduled run re-reads — but it is a wider
      // blast radius for a transient fault, and calling it "preserved
      // verbatim" would have been an over-claim.
      if (prefsDegraded) {
        skipped++;
        continue;
      }
      if (!isNotificationEnabled(notifPrefs, userId, "streak_alerts")) {
        skipped++;
        continue;
      }

      // Proactive dedup: skip if streak_protection already sent today.
      const allow = await shouldSendProactive(supabase, userId, "streak_protection");
      if (!allow) {
        console.log(
          `[streak-guardian] skipping ${userId}: dedup hit for streak_protection`,
        );
        skipped++;
        continue;
      }

      // 5. Build a contextual message based on streak + snapshot data.
      //
      // ⚠ This snapshot read is for MESSAGE COPY ONLY (weight / target weight),
      // NOT for notification preferences — those now come from
      // `user_preferences.notification_preferences` via the batched helper
      // above (OI-98 / e4a1b7). The original query served BOTH purposes; when
      // the preference half moved to the helper the whole query went with it,
      // orphaning the two `snap?.*` reads below. CI's `deno check` caught it as
      // TS2304 `Cannot find name 'snapshot'` — there is no local Deno here, so
      // the type-check gap is real and this is what it costs.
      //
      // Deliberately per-user and `maybeSingle`: a user with no snapshot row
      // yields `data: null` -> `snap = {}` -> both reads are null, which the
      // copy below already tolerates. It is NOT batched because, unlike the
      // preference lookup, a miss here degrades one message rather than
      // silently changing a send/don't-send decision.
      const { data: snapshot } = await supabase
        .from("user_daily_snapshots")
        .select("snapshot_json")
        .eq("user_id", userId)
        .order("snapshot_date", { ascending: false })
        .limit(1)
        .maybeSingle();
      const snap = snapshot?.snapshot_json ?? {};
      // From the user_progress row this user was SELECTED on — not from the
      // snapshot — so the number gating the send is the number the copy quotes.
      // No `?? weeks * 7` fallback: the `.gte("current_streak_days", ...)` above
      // means SQL already excluded NULL (a NULL fails `>=`), so a fallback here
      // would be unreachable today AND would silently restore the exact
      // two-source contradiction this fix removes if that gate were ever
      // loosened. The guarantee lives in the query; don't shadow it.
      const streakDays = user.current_streak_days as number;
      const weight = snap?.current_weight_kg as number | null;
      const targetWeight = snap?.target_weight_kg as number | null;
      // The goal of the same snapshot row: decides which side of the target counts as reached (OI-638).
      const goal = (snap?.profile as { primary_goal?: unknown } | null | undefined)?.primary_goal;

      // A `recent_pr_exercise` branch used to sit here, titling the push "You
      // hit a PR recently!". It carried NO recency check: the field comes
      // from ai_snapshot_builder._getPRTimelineSummary, which scans every
      // exlog row ever with no date cutoff, so "recently" could mean months
      // ago. Removed rather than date-bounded: `pr-detection` is a separate
      // cron with a correct 20-minute lookback that already owns "you just
      // hit a PR" in real time. Diagnose e3b9d7.
      const { title, message } = selectStreakMessage({
        streakDays,
        weight,
        targetWeight,
        goal,
        partialDay: partial.get(userId) ?? null,
      });

      if (dryRun) {
        wouldSend++;
        continue;
      }

      const ok = await deps.sendPushNotification({
        userId,
        title,
        message,
        screen: "/train",
      });

      if (ok) {
        sent++;
        await markProactiveSent(supabase, userId, "streak_protection");
      }
    }

    const summary = [
      ...(askedSummary ? [askedSummary] : []),
      ...(schedule.failed ? ["schedule_read_failed"] : []),
      ...(scheduleRowsEmpty ? ["schedule_rows_empty"] : []),
      ...(vetoFailed > 0 ? [`veto_read_failed users=${vetoFailed}`] : []),
      ...(prefsDegraded && candidates.length > 0 ? ["prefs_read_failed"] : []),
    ].join("; ");
    // H-5: a whole read that failed (the schedule read, or the veto read for every user it was asked for) ends the
    // cron row `failed` so it pages (migration 139); a dry run stays `success`. The response is unchanged.
    // A degraded preference read that skipped every candidate is a failed whole read too (hermes delta seat C F3).
    const runStatus = !dryRun && (schedule.failed || vetoAllFailed || (prefsDegraded && candidates.length > 0))
      ? "failed"
      : askedStatus;
    console.log(
      `[streak-guardian] at_risk=${atRiskUsers.length} rows_read=${rowsRead} today_planned=${todayPlanned} ` +
        `fresh=${freshCount} sent=${sent} dry_run=${dryRun}`,
    );
    await logCronEnd(logId, runStatus, { httpStatus: 200, ...(summary ? { errorSummary: summary } : {}) });
    return new Response(
      JSON.stringify({
        status: "success",
        users_checked: streakUsers.length,
        ...askedCounts,
        at_risk: atRiskUsers.length,
        rows_read: rowsRead,
        today_planned: todayPlanned,
        fresh: freshCount,
        notifications_sent: sent,
        skipped_by_preference: skipped,
        ...(dryRun ? { dry_run: true, would_send: wouldSend } : {}),
        ...(schedule.failed ? { schedule_read_failed: true } : {}),
        ...(scheduleRowsEmpty ? { schedule_rows_empty: true } : {}),
        ...(vetoFailed > 0 ? { veto_read_failed: vetoFailed } : {}),
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Sanitised 5xx: never leak raw exception / SQL text.
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[streak-guardian] request_id=${requestId}`, err);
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

/** The production wiring: the real functions themselves (no call text here). */
export function realDeps(): StreakGuardianDeps {
  return { createClient, loadPartialDays, loadScheduleRequests, sendPushNotification };
}

if (import.meta.main) {
  // Wrapped, not `serve(handler)`: serve's Handler passes `(req, connInfo)`
  // and handler's second parameter is deps.
  serve((req) => handler(req));
}
