/**
 * workout-window-closing — Brainstorm §5 trigger #2.
 *
 * Cron: 30 15 * * * (UTC) = 21:00 IST daily, and `workout_reminder_early` every quarter of an hour in which a
 * reminder is due (AS7, below).
 *
 * Scans all users whose day today is `planned` on the app's week strip (OI-538 Landing 4a, diagnose 85e99f: the
 * app's schedule through `_shared/schedule_rows.ts`, drawn by `_shared/strip_day.ts`; never `scheduled_workouts`,
 * a push-only copy with no cloud delete) and who have no workout_logs row for today, and pushes a single-line
 * "still happening?" nudge via OneSignal, named after today's row. The week row lags a day edit until the next plan
 * push, so (hermes fold H-2, `_shared/schedule_vetoes.ts`) today's `scheduled_workouts` status vetoes a planned day
 * and a day naming a deleted template is not planned. A failed schedule read (after one retry) nudges nobody and ends
 * the cron row `failed`, as does 10 or more listed users with no row read (every listed user has a week row by
 * construction); a failed veto read nudges nobody in that chunk.
 *
 * Body `{"dry_run": true}` (cron auth still required): computes and returns the counters, sends nothing and marks
 * nothing; its `cron_call_log` row carries `error_summary` `dry_run` and stays `success`. An empty body or `{}` is a
 * real run; any other body answers 400 and ends the row `failed` (`_shared/cron_run_body.ts`).
 *
 * AS7 (OI-708; plans docs/plans/athlete-state-as7-server-reminder.md and athlete-state-as7-switch-on.md): a
 * user with a usual training time (`user_profile.preferred_workout_time`) is reminded about 30 minutes before it, by a
 * run every quarter hour with the body `{"mode": "early"}`, and not at 21:00 that day; no early reminder at or before
 * the wake-up time or together with the morning message. An empty body or `{}` stays the 21:00 run. Each push of
 * either run first claims the user's day in the database (`workout_reminder_claim`): at most one workout reminder per
 * user per IST day. With the kill switch (`reminder_timing.ts`) the 21:00 run makes none of these calls and an early
 * run answers `disabled`, except an early dry run, which reads and writes nothing.
 *
 * Tier: both free + PRO (this is operational nudging, not a PRO feature).
 *
 * Dedup: each user gets at most one workout_window push per day, gated
 * via _shared/proactive_dedup.ts → coach_memory.last_proactive_type.
 *
 * Notification preference: respects `workout_reminders.enabled` via
 * _shared/notification_prefs.ts (source: user_preferences.notification_preferences,
 * legacy snapshot as fallback — OI-98 / e4a1b7).
 * Default = enabled when absent (new users haven't toggled); a GENUINE failure
 * to read preferences skips the user rather than risking a disabled nudge.
 */

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { sendPushNotification, sendPushNotificationDetailed } from "../_shared/send_notification.ts";
import {
  fetchNotificationPrefsDetailed,
  isNotificationEnabled,
} from "../_shared/notification_prefs.ts";
import {
  markProactiveSent,
  shouldSendProactive,
} from "../_shared/proactive_dedup.ts";
import { fetchCoachMemory } from "../_shared/coach_memory.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";
import { logCronStart, logCronEnd as logCronEndReal } from "../_shared/cron_telemetry.ts";
import { fetchAllByIds, fetchAllPages } from "../_shared/paged_fetch.ts";
import { loadPartialDays, type PartialDayInfo } from "../_shared/partial_day_loader.ts";
import { partialDayWorkoutName } from "../_shared/partial_day_count.ts";
import { addDaysToKey, loadScheduleDays, type ScheduleDayRow } from "../_shared/schedule_rows.ts";
import { isGhostDay, loadDayVetoes, vetoedByCloudStatus } from "../_shared/schedule_vetoes.ts";
import { readCronRunBody } from "../_shared/cron_run_body.ts";
import { stripDayStatusOf } from "../_shared/strip_day.ts";
import { earlyReminder, selectWindowClosingMessage, windowClosingScreen } from "./message.ts";
import { claimReminder, dueUsers, releaseReminder, type ReminderMode, workoutReminderTimingOn } from "./reminder_timing.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

/** Returns today's date in IST (UTC+5:30) as YYYY-MM-DD. */
function getTodayIST(): string {
  const now = new Date();
  const istOffset = 330 * 60 * 1000;
  const istDate = new Date(now.getTime() + istOffset);
  return istDate.toISOString().split("T")[0];
}

/**
 * Injectable seams (coach workout parity 2). Only the client factory, the
 * partial-day loader and the push sender go through `deps`; auth and telemetry
 * stay direct calls (the adoption contracts pin them as literal call sites).
 */
export interface WindowClosingDeps {
  createClient: typeof createClient;
  loadPartialDays: typeof loadPartialDays;
  loadScheduleDays: typeof loadScheduleDays;
  listUsersWithWeek: typeof listUsersWithWeek;
  sendPushNotification: typeof sendPushNotification;
  /** Test seam (4a B-pass seat C F2): observes every cron-log end row; absent = the real `logCronEnd`. */
  logCronEnd?: typeof logCronEndReal;
  /** Test seam (4a B-pass seat C F5/F7): the IST date key of the run; absent = the real clock. */
  todayIST?: () => string;
  /** AS7: is the reminder at the usual training time on; absent = the real switch (on, unless killed). */
  timingOn?: () => boolean;
  /** AS7: the sender that tells a refusal from an unknown answer, used only while the switch is on; absent = the real one. */
  sendDetailed?: typeof sendPushNotificationDetailed;
}

/**
 * The users whose `user_workout_plan.weeks` manifest lists the IST Monday `monday` (the week rows the app reads).
 * Paged; a failed read is `failed`, never an empty list.
 */
export async function listUsersWithWeek(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  monday: string,
): Promise<{ userIds: string[]; failed: boolean }> {
  try {
    // `weeks` is jsonb: the containment value goes as JSON TEXT. A JS array would be sent as the Postgres array
    // literal `cs.{2026-11-30}`, which jsonb rejects (22P02), so every run would fail (4a B-pass seat C, verified live).
    const rows = await fetchAllPages<Record<string, unknown>>(
      () => supabase.from("user_workout_plan").select("user_id").contains("weeks", JSON.stringify([monday])),
      { orderBy: "user_id", label: "workout-window-closing plan rows" },
    );
    return {
      userIds: [...new Set(rows.map((r) => r.user_id).filter((u): u is string => typeof u === "string"))],
      failed: false,
    };
  } catch (e) {
    console.error(`[workout-window-closing] plan-row read failed: ${e instanceof Error ? e.name : "unknown"}`);
    return { userIds: [], failed: true };
  }
}

/** The IST Monday (`YYYY-MM-DD`) of the date key `day`. */
export function mondayOfKey(day: string): string {
  const dow = new Date(`${day}T00:00:00Z`).getUTCDay(); // 0 = Sunday
  return addDaysToKey(day, -((dow + 6) % 7));
}

/** Listed users at or above this with zero rows read is an outage, not a quiet day (hermes fold H-5). */
export const WWC_EMPTY_READ_FAILS_AT = 10;

/**
 * Call-site guard around the partial-day loader (B4-F4): the real loader never
 * throws, but an injected or future one must not be able to abort the cron.
 * A failure degrades to an empty map (every user gets today's line).
 */
async function safeLoad(
  deps: WindowClosingDeps,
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
  deps: WindowClosingDeps = realDeps(),
): Promise<Response> => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  // audit-2026-05-16 E.14.C — replaced inline env-equality JWT auth
  // (Test #16 P1-D drift class) with shared `isAuthorizedCronCall(req)`.
  // Survives Vault/env key rotation: verifies JWT signature against
  // SUPABASE_JWT_SECRET + role-claim === 'service_role'. CRON_SECRET
  // opaque-token escape hatch preserved inside the helper.
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[cron-auth-gate] unauthorized caller; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const requestId = crypto.randomUUID().split("-")[0];
  const logId = await logCronStart("workout-window-closing");
  const logCronEnd = deps.logCronEnd ?? logCronEndReal;
  const body = await readCronRunBody(req, { modes: ["evening", "early"] });
  if (!body.ok) {
    console.error(`[workout-window-closing] request_id=${requestId} bad_request_body keys=${body.keys}`);
    await logCronEnd(logId, "failed", { httpStatus: 400, requestId, errorSummary: `bad_request_body keys=${body.keys}` });
    return new Response(
      JSON.stringify({ error: "bad_request", request_id: requestId }),
      { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
  const dryRun = body.dryRun;
  const mode: ReminderMode = body.mode === "early" ? "early" : "evening";
  const early = mode === "early";
  const timingOn = (deps.timingOn ?? workoutReminderTimingOn)();
  if (early && !timingOn && !dryRun) {
    await logCronEnd(logId, "success", { httpStatus: 200, requestId, errorSummary: "mode=early; disabled" });
    return new Response(
      JSON.stringify({ status: "disabled" }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
  // Off = the evening run below is exactly what it was: no claim, the boolean sender, the shared dedup alone.
  const claims = early || timingOn;

  try {
    const supabase = deps.createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const todayIST = deps.todayIST ? deps.todayIST() : getTodayIST();

    // 1. Today's row of every user with a listed week this Monday, drawn as Home's strip draws it. Only a
    //    `planned` day is nudged (a moved / dropped / rest / completed / leftover row, or a week the plan no
    //    longer lists, is not).
    //    The early run asks only the users whose reminder may be due now; `schedule_day_rows` returns nothing for a
    //    user whose plan does not list this week.
    const due = early ? await dueUsers(supabase) : null;
    const listed = due
      ? { userIds: [...due.usualMinute.keys()], failed: due.failed }
      : await deps.listUsersWithWeek(supabase, mondayOfKey(todayIST));
    const schedule = listed.failed
      ? { days: new Map<string, Map<string, ScheduleDayRow>>(), failed: true }
      : listed.userIds.length === 0
      ? { days: new Map<string, Map<string, ScheduleDayRow>>(), failed: false }
      : await deps.loadScheduleDays(supabase, listed.userIds, todayIST, todayIST);
    let rowsRead = 0;
    for (const m of schedule.days.values()) rowsRead += m.size;
    const stripPlanned = new Map<string, ScheduleDayRow>();
    if (!schedule.failed) {
      for (const [uid, days] of schedule.days) {
        const row = days.get(todayIST);
        if (row && stripDayStatusOf(row, todayIST, todayIST) === "planned") stripPlanned.set(uid, row);
      }
    }
    // H-2: today's `scheduled_workouts` status and the deleted templates (pushed at once; the week row lags).
    const vetoes = await loadDayVetoes(
      supabase,
      [...stripPlanned].map(([userId, row]) => ({ userId, dates: [todayIST], templateIds: [row.template_id] })),
      { label: "workout-window-closing" },
    );
    const todayRowByUser = new Map<string, ScheduleDayRow>();
    for (const [uid, row] of stripPlanned) {
      if (vetoes.failedUsers.has(uid)) continue;
      if (vetoedByCloudStatus(vetoes, uid, todayIST) || isGhostDay(vetoes, uid, row)) continue;
      todayRowByUser.set(uid, row);
    }
    const vetoFailed = vetoes.failedUsers.size;
    const vetoAllFailed = stripPlanned.size > 0 && vetoFailed === stripPlanned.size;
    if (vetoFailed > 0) {
      console.error(`[workout-window-closing] request_id=${requestId} veto_read_failed users=${vetoFailed}`);
    }
    const todayPlanned = todayRowByUser.size;
    // Early, zero rows is normal: a due user need not have a plan.
    const scheduleRowsEmpty = !early && !schedule.failed && listed.userIds.length > 0 && rowsRead === 0;
    // H-5: the listed read, the schedule read, the veto read for every user, or >= 10 listed users with no row is a
    // failed run (it pages, migration 139); a dry run stays `success`. The response is unchanged.
    const runStatus = !dryRun &&
        (schedule.failed || vetoAllFailed || (scheduleRowsEmpty && listed.userIds.length >= WWC_EMPTY_READ_FAILS_AT))
      ? "failed"
      : "success";
    if (schedule.failed) {
      console.error(`[workout-window-closing] request_id=${requestId} schedule_read_failed: nobody is nudged this run`);
    }
    if (scheduleRowsEmpty) {
      console.error(
        `[workout-window-closing] request_id=${requestId} schedule_rows_empty: ${listed.userIds.length} users, 0 rows`,
      );
    }
    const summaryOf = () =>
      [
        ...(early ? ["mode=early"] : []),
        ...(dryRun ? ["dry_run"] : []),
        ...(schedule.failed ? [due?.failed ? "due_read_failed" : "schedule_read_failed"] : []),
        ...(scheduleRowsEmpty ? ["schedule_rows_empty"] : []),
        ...(vetoFailed > 0 ? [`veto_read_failed users=${vetoFailed}`] : []),
      ].join("; ");
    const scheduleFlags = () => ({
      rows_read: rowsRead,
      today_planned: todayPlanned,
      ...(dryRun ? { dry_run: true } : {}),
      ...(schedule.failed ? { schedule_read_failed: true } : {}),
      ...(scheduleRowsEmpty ? { schedule_rows_empty: true } : {}),
      ...(vetoFailed > 0 ? { veto_read_failed: vetoFailed } : {}),
    });

    if (todayRowByUser.size === 0) {
      console.log(
        `[workout-window-closing] request_id=${requestId} no planned day for ${todayIST} rows_read=${rowsRead}`,
      );
      const summary = summaryOf();
      await logCronEnd(logId, runStatus, { httpStatus: 200, requestId, ...(summary ? { errorSummary: summary } : {}) });
      return new Response(
        JSON.stringify({
          status: "success",
          message: "No actionable scheduled workouts today",
          users_checked: 0,
          ...scheduleFlags(),
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // 2. Of those users, find which have ALREADY logged a workout today.
    const userIds = [...todayRowByUser.keys()];
    // OI-79 — Class 1 (silently WRONG, not merely incomplete). This set is used
    // to EXCLUDE users who already trained. A truncated read drops users who
    // DID log, so they fall through to the at-risk branch and get pushed
    // "your training window is closing" hours after they finished their
    // workout. Paged + chunked so the exclusion set is always complete.
    const todayLogs = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabase
          .from("workout_logs")
          .select("user_id")
          .in("user_id", chunk)
          .eq("date", todayIST),
      userIds,
      { orderBy: "id", label: "workout-window-closing today-logs" },
    );

    const loggedUserIds = new Set(
      (todayLogs ?? []).map((l: Record<string, unknown>) => l.user_id as string),
    );

    // 3. At-risk = planned today but not logged.
    const atRiskByUser = new Map<string, ScheduleDayRow>();
    for (const [uid, row] of todayRowByUser) {
      if (!loggedUserIds.has(uid)) atRiskByUser.set(uid, row);
    }

    if (atRiskByUser.size === 0) {
      console.log(
        `[workout-window-closing] request_id=${requestId} all ${todayRowByUser.size} planned users have logged`,
      );
      const summary = summaryOf();
      await logCronEnd(logId, runStatus, { httpStatus: 200, requestId, ...(summary ? { errorSummary: summary } : {}) });
      return new Response(
        JSON.stringify({
          status: "success",
          message: "All scheduled users have logged today",
          users_checked: todayRowByUser.size,
          ...scheduleFlags(),
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // 4. User names in batch. The workout name is today's row's own (the week row IS the day: no template read; a
    //    deleted template's day was dropped above by the ghost veto, since the week row can still carry it).
    const atRiskUserIds = [...atRiskByUser.keys()];
    // OI-79 — paged + chunked. Same Unit C (§2.24) contract as before: a failed
    // batch read must surface rather than coerce to an empty Map.
    const users = await fetchAllByIds<Record<string, unknown>>(
      (chunk) => supabase.from("users").select("id, full_name").in("id", chunk),
      atRiskUserIds,
      { orderBy: "id", label: "workout-window-closing users" },
    );

    const userById = new Map(
      (users ?? []).map((u: Record<string, unknown>) => [
        u.id as string,
        u.full_name as string | null,
      ]),
    );

    // OI-98 / e4a1b7 — ONE batched preference lookup instead of a per-user
    // query inside the loop, reading `user_preferences.notification_preferences`
    // with the legacy snapshot as fallback.
    //
    // `Detailed` is REQUIRED here, not a preference. This function is the one
    // caller whose documented behaviour on "could not read preferences" differs
    // from its behaviour on "no preferences set": it skips rather than risk a
    // nudge the user disabled. The plain `fetchNotificationPrefs` collapses both
    // into ABSENT => SEND, which would silently flip that decision.
    const { prefs: notifPrefs, degraded: prefsDegraded } =
      await fetchNotificationPrefsDetailed(
        supabase,
        [...atRiskByUser.keys()],
      );

    // Partial coach days (some, not all planned exercises logged) get the
    // "N exercise(s) left" line instead of "haven't seen it logged". Loaded
    // once, before the first send, so its `[partial-day]` line precedes them.
    const partial = await safeLoad(deps, supabase, [...atRiskByUser.keys()], todayIST);

    let sent = 0;
    let wouldSend = 0;
    let dedupSkipped = 0;
    let prefSkipped = 0;
    let errors = 0;
    let partialSent = 0;
    let partialFallback = 0;
    let claimAsked = 0;
    let claimNotOpen = 0;
    let claimTaken = 0;
    let claimErrors = 0;
    let pushed = 0;
    let refused = 0;
    let released = 0;
    let releaseFailed = 0;

    for (const [userId, todayRow] of atRiskByUser) {
      // 4a. Notification preference check.
      //
      // Unit C (§2.24) — on a GENUINE inability to read preferences, skip (do
      // NOT send: we cannot verify they did not disable workout_reminders).
      // That is counted as an error, exactly as the per-user read did. A user
      // with NO stored preferences is a different case and still sends —
      // `isNotificationEnabled` applies the most-permissive ABSENT => SEND
      // default, unchanged for new users.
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
        errors++;
        continue;
      }
      if (!isNotificationEnabled(notifPrefs, userId, "workout_reminders")) {
        prefSkipped++;
        continue;
      }

      // 4b. Dedup gate (same calendar day in IST). Not for the early run: that slot is shared by every push type, so
      //     writing it in the morning would let another type (a PR push, hourly) through twice. The claim is its dedup.
      const allow = early || await shouldSendProactive(supabase, userId, "workout_window");
      if (!allow) {
        console.log(
          `[workout-window-closing] skipping ${userId}: dedup hit for workout_window`,
        );
        dedupSkipped++;
        continue;
      }

      // 4c. Personalize from coach_memory (preferred_name overrides
      //     full_name; private_mode strips coach_memory entirely).
      const memory = await fetchCoachMemory(supabase, userId);
      const usableMemory = memory?.private_mode ? null : memory;
      const preferredName = (usableMemory?.preferred_name as string | null) ??
        userById.get(userId) ??
        null;
      // OI-47 round 1 (historical): this firstName feeds the deterministic
      // template message (cron-ai-removal batch, 2026-09-16, removed the
      // Gemini path this comment used to contrast against). Sanitisation
      // still matters: the template interpolates this value directly.
      // Splitting on whitespace drops spaces but not CR, U+2028/2029/0085,
      // controls or angle runs.
      const firstName = preferredName
          ? sanitizeIdentifier(preferredName.split(" ")[0], { maxLen: 32 })
          : null;

      const workoutName = partialDayWorkoutName({ workout_name: todayRow.workout_name });

      const pd = partial.get(userId) ?? null;
      const text = due
        ? earlyReminder(pd, firstName, workoutName, due.usualMinute.get(userId) ?? 0)
        : { title: "Workout window closing", message: selectWindowClosingMessage(pd, firstName, workoutName) };

      // 4d. The claim, last before the push (AS7): it asks the time rule again, so a slow run cannot remind late.
      if (claims) {
        claimAsked++;
        const claim = await claimReminder(supabase, {
          userId,
          day: todayIST,
          mode,
          morningOn: isNotificationEnabled(notifPrefs, userId, "morning_checkin"),
          dryRun,
        });
        if (claim !== "ok") {
          if (claim === "not_open") claimNotOpen++;
          else if (claim === "taken") claimTaken++;
          else {
            claimErrors++;
            errors++;
          }
          continue;
        }
      }

      if (dryRun) {
        wouldSend++;
        continue;
      }

      try {
        pushed++;
        const push = { userId, ...text, screen: early ? "/train" : windowClosingScreen(pd) };
        const result = claims
          ? await (deps.sendDetailed ?? sendPushNotificationDetailed)(push)
          : await deps.sendPushNotification(push) ? "sent" : "refused";
        if (result === "sent") {
          sent++;
          if (pd && pd.left >= 1) partialSent++;
          else partialFallback++;
          if (!early) await markProactiveSent(supabase, userId, "workout_window");
        } else {
          errors++;
          // Only a definite refusal gives the day back; an unknown answer may have been a delivered push.
          if (claims && result === "refused") {
            refused++;
            if (await releaseReminder(supabase, { userId, day: todayIST, mode })) released++;
            else releaseFailed++;
          }
        }
      } catch (e) {
        console.warn(
          `[workout-window-closing] send failed for ${userId}:`,
          e,
        );
        errors++;
      }
    }

    console.log(
      `[workout-window-closing] request_id=${requestId} rows_read=${rowsRead} today_planned=${todayPlanned} checked=${atRiskByUser.size} sent=${sent} dedup_skipped=${dedupSkipped} pref_skipped=${prefSkipped} errors=${errors} partial_sent=${partialSent} partial_fallback=${partialFallback} dry_run=${dryRun}` +
        (claims
          ? ` mode=${mode} claim_not_open=${claimNotOpen} claim_taken=${claimTaken} claim_errors=${claimErrors} released=${released} release_failed=${releaseFailed}`
          : ""),
    );

    // A degraded preference read that skipped every at-risk user is a failed whole read too (hermes delta seat C F3).
    // So is a run in which every claim failed, or every push was refused (AS7; a revoked push key looks like that).
    const claimsFailed = claimAsked > 0 && claimErrors === claimAsked;
    const allRefused = pushed > 0 && refused === pushed;
    const summary = [
      summaryOf(),
      ...(prefsDegraded ? ["prefs_read_failed"] : []),
      ...(claimsFailed ? ["claims_failed"] : []),
      ...(allRefused ? ["pushes_refused"] : []),
    ].filter((x) => x).join("; ");
    const endStatus = !dryRun && (prefsDegraded || claimsFailed || allRefused) ? "failed" : runStatus;
    await logCronEnd(logId, endStatus, { httpStatus: 200, requestId, ...(summary ? { errorSummary: summary } : {}) });
    return new Response(
      JSON.stringify({
        status: "success",
        users_checked: atRiskByUser.size,
        notifications_sent: sent,
        dedup_skipped: dedupSkipped,
        pref_skipped: prefSkipped,
        errors,
        partial_sent: partialSent,
        partial_fallback: partialFallback,
        ...scheduleFlags(),
        ...(dryRun ? { would_send: wouldSend } : {}),
        ...(claims
          ? {
            mode,
            claim_not_open: claimNotOpen,
            claim_taken: claimTaken,
            claim_errors: claimErrors,
            released,
            release_failed: releaseFailed,
          }
          : {}),
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Sanitised 5xx — never leak raw exception / SQL text.
    console.error(`[workout-window-closing] request_id=${requestId}`, err);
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
export function realDeps(): WindowClosingDeps {
  return { createClient, loadPartialDays, loadScheduleDays, listUsersWithWeek, sendPushNotification };
}

if (import.meta.main) {
  // Wrapped, not `serve(handler)`: serve's Handler passes `(req, connInfo)`
  // and handler's second parameter is deps.
  serve((req) => handler(req));
}
