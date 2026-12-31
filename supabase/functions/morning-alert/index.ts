/**
 * morning-alert — daily personalised morning push for every active user (PRO only picks the words).
 *
 * Trigger: pg_cron job (jobid varies by deploy; see `cron.job` table). Fires
 *          per timezone bucket — currently single-bucket IST 06:30 with
 *          subscriber-side dedup keyed on the local IST date.
 *
 * Input shape: invoked by cron with no body; reads its working set from DB:
 *   - subscriptions: status='active' AND end_date > now(), via
 *     `fetchProUserIds()` from `_shared/subscription.ts`. BOTH terms matter —
 *     `status` is never reconciled to 'expired', so a status-only check reads
 *     every lapsed row as PRO. (Until 2026-07-26 this function used
 *     `users.subscription_status`, which has no expiry term at all and is
 *     never written back to 'free'; it sent PRO copy to 6 churned users while
 *     the correct predicate returned zero. This header claimed the
 *     `subscriptions` gate the whole time. See diagnose doc.)
 *   - users + user_profile (name, motivation_style, wake_up_time)
 *   - coach_memory (preferred_name, coaching context)
 *   - daily_snapshots (yesterday's steps/calories/etc. for "data_driven" tone)
 *
 * Output shape: per-user side effects —
 *   - OneSignal push via `_shared/send_notification.ts`
 *   - Insert into `ai_coach_interactions` for dedup + telemetry
 *   - cron_telemetry start/end via `_shared/cron_telemetry.ts` (CLAUDE.md §4.5)
 *
 * Env secrets used:
 *   - SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY (cron-auth, DB reads, dedup writes)
 *   - ONESIGNAL_APP_ID / ONESIGNAL_REST_API_KEY (push delivery)
 *
 * verify_jwt: false (cron invocation). Authenticated via
 * `isAuthorizedCronCall()` from `_shared/cron_auth.ts` — Vault-stored
 * service_role_key must match the inbound bearer. See CLAUDE.md
 * `supabase/functions/CLAUDE.md` for the pr-detection drift history.
 *
 * Idempotency: `shouldSendProactive(userId, kind, istDateKey)` blocks repeat
 * sends within the same IST day. `markProactiveSent` writes the dedup row
 * before the OneSignal call so retries on transient OneSignal 5xx don't
 * double-send. Failure surface intentionally per-user — one user's error
 * does not abort the batch.
 */
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { type PushSpot, sendPushNotification, sendPushNotificationDetailed } from "../_shared/send_notification.ts";
import { fetchCoachMemory } from "../_shared/coach_memory.ts";
import { markProactiveSent, shouldSendProactive } from "../_shared/proactive_dedup.ts";
import { logCronStart, logCronEnd as logCronEndReal } from "../_shared/cron_telemetry.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { fetchProUserIds } from "../_shared/subscription.ts";
import {
  fetchNotificationPrefs,
  isNotificationEnabled,
} from "../_shared/notification_prefs.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";
import { fetchSickToday } from "../_shared/sick_today.ts";
import { generateFreeAlert, generateProLightAlert } from "./message.ts";
import { readCronRunBody } from "../_shared/cron_run_body.ts";
import { loadScheduleDays, loadScheduleRequests } from "../_shared/schedule_rows.ts";
import { loadDayVetoes } from "../_shared/schedule_vetoes.ts";
import { loadMorningFacts, type MorningFacts, NO_FACTS } from "./today_facts.ts";
import { loadPartialDays } from "../_shared/partial_day_loader.ts";
import { workoutReminderTimingOn } from "../_shared/workout_reminder.ts";
import { claimMissed, missedOn, missedQuestionOn, MORNING_DEADLINE_MS, morningQuestion, releaseMissed, within } from "../_shared/missed_question.ts";
import { type EarlyRun, EarlyTold, type EarlyWorkoutDeps, newEarlyRun, runEarlyWorkout } from "./early_workout.ts";
import { morningPushFor, weeklyCheckinKillSwitchOn } from "./monday_reminder.ts";
import { istDayOfWeek } from "../_shared/ist_date.ts";

type MotivationTone = "tough_love" | "gentle" | "data_driven";

/**
 * Wrap a base alert with a tone-specific lead-in. `name` is the user's
 * preferred_name (from coach_memory) when present, falling back to the
 * full_name first token. `tone` is motivation_style from coach_memory; when
 * null/unknown we treat it as "gentle" (the existing default voice).
 */
function applyTone(
  baseAlert: string,
  name: string,
  tone: MotivationTone | null,
  snapshotJson: Record<string, unknown> | null,
): string {
  // OI-47 round 1: splitting on whitespace drops spaces but NOT CR,
  // U+2028/2029/0085, control chars or angle brackets.
  const firstName = sanitizeIdentifier(name?.split(" ")[0], {
    fallback: "there",
    maxLen: 32,
  });

  if (tone === "tough_love") {
    return `${firstName}, no excuses today. ${baseAlert}`;
  }
  if (tone === "data_driven") {
    const snap = snapshotJson ?? {};
    // "today_steps" in yesterday's snapshot = steps recorded yesterday
    const stepsYday = snap.today_steps as number | null;
    if (stepsYday != null) {
      return `${firstName} — yesterday: ${stepsYday} steps. ${baseAlert}`;
    }
    return `${firstName} — ${baseAlert}`;
  }
  // gentle (default) — warm greeting prefix when the base doesn't already lead with the name
  if (baseAlert.startsWith("Good morning")) return baseAlert;
  return `Morning ${firstName}! ${baseAlert}`;
}

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const PAGE_SIZE = 200; // Users fetched per page to cap memory
const CONCURRENCY = 20; // Parallel alert composition + delivery within each chunk

// ── Counters (module-level so generateAndStoreAlert can increment) ────
/** One run's counters (OI-538 Landing 4c: they were module globals; a test seam runs the handler many times). */
interface RunCounts {
  proLightAlerts: number;
  freeAlerts: number;
  errorCount: number;
  successCount: number;
  wouldWrite: number;
}

/**
 * Injectable seam (OI-538 Landing 4c, the streak-guardian pattern). Auth and `logCronStart` stay literal calls (the
 * adoption contracts pin them); `logCronEnd` keeps its literal text through `const logCronEnd = deps.logCronEnd ??
 * logCronEndReal`.
 */
export interface MorningAlertDeps extends EarlyWorkoutDeps {
  /** Tests only; absent = `MORNING_DEADLINE_MS`. */
  missedDeadlineMs?: number;
  createClient: typeof createClient;
  loadScheduleRequests: typeof loadScheduleRequests;
  loadDayVetoes: typeof loadDayVetoes;
  sendPushNotification: typeof sendPushNotification;
  logCronEnd?: typeof logCronEndReal;
  /** Is the reminder at the usual training time on; absent = the real switch. */
  timingOn?: () => boolean;
  /** The run's clock; absent = the real one. */
  now?: () => Date;
}

/**
 * Returns today's date string in IST (UTC+5:30) as YYYY-MM-DD.
 */
function getTodayIST(now: Date = new Date()): string {
  const istOffset = 330 * 60 * 1000;
  const istDate = new Date(now.getTime() + istOffset);
  return istDate.toISOString().split("T")[0];
}

/**
 * Returns yesterday's date string in IST.
 */
function getYesterdayIST(now: Date = new Date()): string {
  const istOffset = 330 * 60 * 1000;
  const istDate = new Date(now.getTime() + istOffset);
  istDate.setDate(istDate.getDate() - 1);
  return istDate.toISOString().split("T")[0];
}

/**
 * Theme E · Test #8 — Floor the current UTC time to the nearest 15-minute
 * IST quarter. Returns 'HH:MM:SS' so it lines up with `time without time zone`.
 */
function floorToQuarterIst(now: Date = new Date()): string {
  const utcMs = now.getTime();
  const istMs = utcMs + (5 * 60 + 30) * 60 * 1000;
  const ist = new Date(istMs);
  const hh = ist.getUTCHours().toString().padStart(2, "0");
  const mm = (Math.floor(ist.getUTCMinutes() / 15) * 15)
    .toString().padStart(2, "0");
  return `${hh}:${mm}:00`;
}

/**
 * Send push notification via OneSignal.
 */
async function sendPushToUser(
  deps: MorningAlertDeps,
  userId: string,
  title: string,
  body: string,
  spot?: PushSpot,
): Promise<boolean> {
  return deps.sendPushNotification({
    userId,
    title,
    message: body,
    screen: "/home",
    ...(spot ? { spot } : {}),
  });
}

// ── Core: generate alert for a single user and upsert to snapshot ─────

interface ActiveUser {
  id: string;
  full_name: string | null;
}

async function generateAndStoreAlert(
  user: ActiveUser,
  supabaseClient: SupabaseClient,
  todayIST: string,
  yesterdayIST: string,
  proUserIds: Set<string>,
  facts: MorningFacts,
  counts: RunCounts,
  dryRun: boolean,
): Promise<void> {
  try {
    // PRO status comes from the `subscriptions` table via _shared/subscription.ts,
    // NOT from `users.subscription_status` (a column since DROPPED — OI-202).
    //
    // That column has no expiry term and nothing ever writes it back to 'free'
    // — three code paths set it to 'pro' and none unset it. Live it claimed 6
    // PRO users while the correct predicate returned ZERO, so this function was
    // sending Gemini-generated PRO copy to 6 churned users: paid tokens spent
    // on people who had stopped paying, and no churn signal. See diagnose doc.
    const isPro = proUserIds.has(user.id);

    // Read coach_memory ONCE per user.
    // private_mode users get default copy — explicit guard since fetchCoachMemory
    // returns the row regardless of private_mode (only renderCoachMemoryBlock
    // short-circuits on it). Without nullifying here, preferred_name +
    // motivation_style would leak personalised copy to private_mode users.
    const memory = await fetchCoachMemory(supabaseClient, user.id);
    const usableMemory = memory?.private_mode ? null : memory;
    const userName = usableMemory?.preferred_name ?? user.full_name ?? "Champion";
    const tone = (usableMemory?.motivation_style ?? null) as MotivationTone | null;

    // Fetch yesterday's snapshot for context
    const { data: yesterdaySnap } = await supabaseClient
      .from("user_daily_snapshots")
      .select("snapshot_json")
      .eq("user_id", user.id)
      .eq("snapshot_date", yesterdayIST)
      .single();

    const snapshotJson = yesterdaySnap?.snapshot_json ?? null;

    let alertMessage: string;
    let msgType: "pro_light" | "free" = "free";

    if (isPro && !snapshotJson) {
      // Bug #18 — PRO user with no snapshot (e.g. wasn't active enough yesterday).
      // Use PRO-light personalised template instead of generic free copy.
      // Fetch primary_goal from user_profile for goal-aware messaging.
      const { data: profileRow } = await supabaseClient
        .from("user_profile")
        .select("primary_goal")
        .eq("user_id", user.id)
        .single();

      const primaryGoal = profileRow?.primary_goal ?? null;
      const baseProLight = generateProLightAlert(userName, primaryGoal);
      alertMessage = applyTone(baseProLight, userName, tone, snapshotJson);
      msgType = "pro_light";
      counts.proLightAlerts++;
    } else {
      // Everyone else — including a PRO user WITH a snapshot, now that there
      // is no AI path left to prefer for them.
      const baseFree = generateFreeAlert(userName, snapshotJson, facts, yesterdayIST);
      alertMessage = applyTone(baseFree, userName, tone, snapshotJson);
      msgType = "free";
      counts.freeAlerts++;
    }

    // Bug #18 — Structured per-user log line. Greppable for debugging fallback paths.
    console.log(
      `[morning-alert] user=${user.id} pro=${isPro} snapshot=${!!snapshotJson} msg_type=${msgType}`,
    );

    // A dry run writes nothing (OI-538 Landing 4c): it counts what it would have stored.
    if (dryRun) {
      counts.wouldWrite++;
      counts.successCount++;
      return;
    }

    // Store alert in today's snapshot
    const { data: existingSnapshot } = await supabaseClient
      .from("user_daily_snapshots")
      .select("id, snapshot_json")
      .eq("user_id", user.id)
      .eq("snapshot_date", todayIST)
      .single();

    const updatedJson = {
      ...(existingSnapshot?.snapshot_json ?? {}),
      morning_alert: alertMessage,
      morning_alert_type: msgType,
      morning_alert_generated_at: new Date().toISOString(),
    };

    const { error: upsertError } = await supabaseClient
      .from("user_daily_snapshots")
      .upsert(
        {
          user_id: user.id,
          snapshot_date: todayIST,
          snapshot_json: updatedJson,
          created_at: new Date().toISOString(),
        },
        { onConflict: "user_id,snapshot_date" },
      );

    if (upsertError) {
      console.error(
        `Failed to store alert for user ${user.id}:`,
        upsertError,
      );
      counts.errorCount++;
      return;
    }

    counts.successCount++;
  } catch (userErr) {
    console.error(`Error generating alert for user ${user.id}:`, userErr);
    counts.errorCount++;
  }
}

// ── Process a batch of users with bounded concurrency ─────────────────

async function processBatch(
  users: ActiveUser[],
  supabaseClient: SupabaseClient,
  todayIST: string,
  yesterdayIST: string,
  proUserIds: Set<string>,
  facts: Map<string, MorningFacts>,
  counts: RunCounts,
  dryRun: boolean,
): Promise<void> {
  for (let i = 0; i < users.length; i += CONCURRENCY) {
    const chunk = users.slice(i, i + CONCURRENCY);
    await Promise.allSettled(
      chunk.map((user) =>
        generateAndStoreAlert(
          user,
          supabaseClient,
          todayIST,
          yesterdayIST,
          proUserIds,
          facts.get(user.id) ?? NO_FACTS,
          counts,
          dryRun,
        )
      ),
    );
  }
}

// ── Delivery mode: paginated fetch + bounded concurrency ──────────────

async function deliverAlerts(
  supabaseClient: SupabaseClient,
  todayIST: string,
  deps: MorningAlertDeps,
  now: Date,
  dryRun: boolean,
  reminderOff: boolean,
  early: EarlyRun,
  yesterdayIST: string,
  problems: string[],
): Promise<{
  asked: number;
  totalAlerts: number;
  pushSent: number;
  wouldSend: number;
  wouldSendFolded: number;
  wouldSendReminderOnly: number;
}> {
  // The Monday weigh-in and photo sentence (slice 4, D15): IST Monday, once
  // per run from the run's own clock.
  const isMonday = istDayOfWeek(now) === 1;
  const earlyTold = new EarlyTold(supabaseClient, early, todayIST, deps.skipReadTimeoutMs);
  let wouldSend = 0;
  let wouldSendFolded = 0;
  let wouldSendReminderOnly = 0;
  let pushSent = 0;
  let totalAlerts = 0;
  let offset = 0;
  let hasMore = true;
  // First month 3e: the question about yesterday's missed workout ends the morning message. After one failure the run
  // asks nobody else: the messages wait for it once, not on every page.
  let asked = 0;
  let asking = missedQuestionOn();

  // Theme E · Test #8 — Personalize delivery to each user's wake_up_time.
  // The cron now fires every 15 min; we ask the RPC for users whose
  // wake_up_time floors to the current IST quarter. The 07:00 quarter is
  // the fallback bucket for users with NULL wake_up_time.
  const currentQuarter = floorToQuarterIst(now);
  const isFallbackQuarter = currentQuarter === "07:00:00";
  console.log(
    `[morning-alert.deliver] quarter=${currentQuarter} fallback_window=${isFallbackQuarter}`,
  );

  while (hasMore) {
    const { data: snapshots, error: snapError } = await supabaseClient.rpc(
      "morning_alert_pick_quarter",
      {
        p_today: todayIST,
        p_quarter: currentQuarter,
        p_fallback: isFallbackQuarter,
        p_offset: offset,
        p_limit: PAGE_SIZE,
      },
    );

    if (snapError) {
      console.error(`Delivery fetch error at offset ${offset}:`, snapError);
      break;
    }

    if (!snapshots || snapshots.length === 0) break;
    if (snapshots.length < PAGE_SIZE) hasMore = false;
    offset += PAGE_SIZE;

    totalAlerts += snapshots.length;
    console.log(
      `morning-alert [deliver]: delivering batch at offset ${offset - PAGE_SIZE}, ${snapshots.length} alerts`,
    );

    const missed = asking
      ? await within(
        deps.missedDeadlineMs ?? MORNING_DEADLINE_MS,
        missedOn(supabaseClient, deps, {
          day: yesterdayIST,
          evening: false,
          users: snapshots.map((s: { user_id: string }) => s.user_id),
        }),
        (problem) => {
          asking = false;
          problems.push(problem);
        },
      )
      : null;

    // Deliver with bounded concurrency
    for (let i = 0; i < snapshots.length; i += CONCURRENCY) {
      type MorningSnapRow = {
        user_id: string;
        snapshot_json: Record<string, unknown> | null;
      };
      const group = snapshots.slice(i, i + CONCURRENCY) as MorningSnapRow[];
      // Whoever got the early workout message today has had the morning message (and the Monday sentence) in it.
      const told = await earlyTold.among(group.map((r) => r.user_id));
      // Written at 02:00: whoever has said since that they are sick was told "my reminders stop" (first month 3b).
      const sick = await fetchSickToday(supabaseClient, group.map((r) => r.user_id), todayIST);
      const chunk = group.filter((r) => !told.has(r.user_id) && !sick.has(r.user_id));
      if (chunk.length === 0) continue;
      // Preferences for THIS chunk, latest-desc. Fetched HERE — in deliver
      // mode — because this is the branch that actually pushes. An earlier
      // draft plumbed it through generate mode instead, where nothing consults
      // it, leaving this call site referencing identifiers that do not exist
      // in scope (B-pass P0).
      const deliverPrefs = await fetchNotificationPrefs(
        supabaseClient,
        chunk.map((r) => r.user_id),
      );

      await Promise.allSettled(
        chunk.map(async (snap: MorningSnapRow) => {
          // ONE decision per user per run: the morning alert, the alert with
          // the Monday sentence, the sentence alone, or nothing
          // (monday_reminder.ts). Preferences come from the LATEST row, not
          // this yesterday-pinned snapshot (F7 / Unit E): the date pin is
          // right for CONTENT and was wrong for PREFERENCES.
          const push = morningPushFor({
            alert: snap.snapshot_json?.morning_alert,
            morningEnabled: isNotificationEnabled(deliverPrefs, snap.user_id, "morning_checkin"),
            reminderEnabled: isNotificationEnabled(deliverPrefs, snap.user_id, "weekly_checkin_reminder"),
            isMonday,
            reminderOff,
          });
          if (!push) return;

          // Proactive dedup: skip if this push's type was already sent today.
          const allow = await shouldSendProactive(
            supabaseClient,
            snap.user_id,
            push.type,
          );
          if (!allow) {
            console.log(
              `[morning-alert] skipping ${snap.user_id}: dedup hit for ${push.type}`,
            );
            return;
          }

          // Claimed right before the push; only a message that goes anyway carries the question.
          const workout = push.type === "morning_brief" ? missed?.get(snap.user_id) : undefined;
          const ask = workout !== undefined && await claimMissed(supabaseClient, snap.user_id, yesterdayIST, dryRun);
          if (ask) asked++;

          // A dry run sends nothing and marks nothing (OI-538 Landing 4c).
          if (dryRun) {
            wouldSend++;
            if (push.folded) wouldSendFolded++;
            if (push.type === "weekly_checkin_reminder") wouldSendReminderOnly++;
            return;
          }

          // Send push via OneSignal
          // [TODO] FCM not implemented — alert stored in DB only for user ${snap.user_id}
          const pushOk = await sendPushToUser(
            deps,
            snap.user_id,
            "ICANBEFITTER",
            ask ? `${push.body} ${morningQuestion(workout!)}` : push.body,
            push.type === "weekly_checkin_reminder" ? "log_weight" : undefined,
          );
          if (pushOk) {
            pushSent++;
            await markProactiveSent(supabaseClient, snap.user_id, push.type);
          } else if (ask) {
            asked--;
            await releaseMissed(supabaseClient, snap.user_id, yesterdayIST);
          }
        }),
      );
    }
  }

  return { asked, totalAlerts, pushSent, wouldSend, wouldSendFolded, wouldSendReminderOnly };
}

// ── Main handler ──────────────────────────────────────────────────────

/**
 * Whether one page of the generate run lost a WHOLE facts read: its schedule, progress or nutrition read failed, or the
 * veto read failed for each of its users (round 2 R2A F4 / F5). The run pages only when every page did.
 */
export function pageLostAWholeRead(
  facts: { progressFailed: boolean; scheduleFailed: boolean; nutritionFailed: boolean; vetoFailedUsers: number },
  pageUsers: number,
): boolean {
  return facts.progressFailed || facts.scheduleFailed || facts.nutritionFailed ||
    (pageUsers > 0 && facts.vetoFailedUsers >= pageUsers);
}

export const handler = async (
  req: Request,
  deps: MorningAlertDeps = realDeps(),
): Promise<Response> => {
  const logCronEnd = deps.logCronEnd ?? logCronEndReal;
  const now = deps.now?.() ?? new Date();
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  // OI-31 (audit-2026-05-17 Hermes F6) — cron-only function. Blast radius
  // is high: a public POST could trigger AI-generation + push notification
  // fan-out to every user in the morning quarter window. Helper verifies
  // JWT signature + role-claim === 'service_role'.
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[cron-auth-gate] morning-alert unauthorized; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const logId = await logCronStart("morning-alert");

  // The body (OI-538 Landing 4c, 4a's H-4 rule with a mode): the live jobs send `{"mode": "generate"}` (job 5) and
  // `{"mode": "deliver"}` (jobs 16, 17); `dry_run` may ride with either. Anything else is refused (400, a failed row),
  // never read as a real run: a mistyped dry run must not send.
  const body = await readCronRunBody(req, { modes: ["generate", "deliver"] });
  if (!body.ok) {
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[morning-alert] request_id=${requestId} bad_request_body keys=${body.keys}`);
    await logCronEnd(logId, "failed", { httpStatus: 400, requestId, errorSummary: "bad_request_body" });
    return new Response(
      JSON.stringify({ error: "bad_request", request_id: requestId }),
      { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
  const dryRun = body.dryRun;

  try {
    const startTime = Date.now();
    const supabaseClient = deps.createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

    // "generate" (02:00 IST) or "deliver" (every 15 minutes, 03:30-12:29 IST).
    const mode = body.mode ?? "generate";

    const todayIST = getTodayIST(now);
    const yesterdayIST = getYesterdayIST(now);

    if (mode === "deliver") {
      // ── DELIVERY MODE (7AM IST) ──────────────────────────────
      // Read stored alerts page by page and deliver via push
      console.log("morning-alert [deliver]: starting delivery run");

      // Kill switch for the Monday sentence, read once per run.
      const reminderOff = weeklyCheckinKillSwitchOn(Deno.env.get("DISABLE_WEEKLY_CHECKIN_REMINDER"));
      console.log(`[morning-alert.deliver] weekly_checkin_reminder=${reminderOff ? "off" : "on"}`);

      // First month 2a-2: the early workout message first, so the morning messages know who had it. The kill switch
      // stops the sending only; who was told in an earlier quarter is still left out.
      const early = (deps.timingOn ?? workoutReminderTimingOn)()
        ? await runEarlyWorkout(supabaseClient, deps, {
          todayIST,
          dryRun,
          isMonday: istDayOfWeek(now) === 1,
          reminderOff,
        })
        : newEarlyRun();

      const missedProblems: string[] = [];
      const { asked, totalAlerts, pushSent, wouldSend, wouldSendFolded, wouldSendReminderOnly } =
        await deliverAlerts(
          supabaseClient,
          todayIST,
          deps,
          now,
          dryRun,
          reminderOff,
          early,
          yesterdayIST,
          missedProblems,
        );

      const elapsed = Date.now() - startTime;
      console.log(
        `morning-alert [deliver]: completed in ${elapsed}ms, ` +
          `${totalAlerts} alerts, ${pushSent} push sent, ${early.sent} early`,
      );

      const summary = [...(dryRun ? ["dry_run"] : []), ...early.problems, ...missedProblems].join("; ");
      await logCronEnd(logId, !dryRun && (early.failed || missedProblems.length > 0) ? "failed" : "success", {
        httpStatus: 200,
        ...(summary ? { errorSummary: summary } : {}),
      });
      return new Response(
        JSON.stringify({
          status: "success",
          mode: "deliver",
          total_alerts: totalAlerts,
          push_sent: pushSent,
          early_sent: early.sent,
          questions_asked: asked,
          elapsed_ms: elapsed,
          ...(dryRun
            ? {
              dry_run: true,
              would_send: wouldSend,
              would_send_early: early.wouldSend,
              would_send_folded: wouldSendFolded,
              would_send_reminder_only: wouldSendReminderOnly,
            }
            : {}),
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    // ── GENERATION MODE (2AM IST) ────────────────────────────
    // Paginated fetch of active users — never loads all into memory at once
    console.log("morning-alert [generate]: starting generation run");

    const sevenDaysAgo = new Date(now.getTime());
    sevenDaysAgo.setDate(sevenDaysAgo.getDate() - 7);
    const sevenDaysAgoISO = sevenDaysAgo.toISOString();

    // PRO set fetched ONCE for the whole run, then O(1) membership per user.
    // Deliberately not per-user: this function paginates, so an isProUser()
    // call inside the loop would be one query per user per night.
    //
    // On query error this returns an EMPTY set, i.e. nobody is PRO and every
    // user gets the free template. That is the fail-safe direction — the
    // alternative is sending the PRO-light template to users we cannot
    // confirm (both templates are deterministic since cron-ai-removal,
    // 2026-09-16 — this comment previously described the pre-batch
    // Gemini-token-spend tradeoff, which no longer applies).
    const proUserIds = await fetchProUserIds(supabaseClient);
    console.log(
      `morning-alert [generate]: ${proUserIds.size} PRO user(s) ` +
        `(subscriptions.status='active' AND end_date > now())`,
    );

    // Reset counters
    const counts: RunCounts = { proLightAlerts: 0, freeAlerts: 0, errorCount: 0, successCount: 0, wouldWrite: 0 };
    // What the facts could not read (each only makes the message say less; summed over the pages).
    let progressFailed = 0;
    let scheduleFailed = 0;
    let vetoFailedUsers = 0;
    let pagesLostARead = 0;
    let nutritionFailed = 0;

    let offset = 0;
    let hasMore = true;
    let batchNum = 0;
    let totalUsers = 0;

    while (hasMore) {
      const { data: users, error: usersError } = await supabaseClient
        .from("users")
        .select("id, full_name")
        .gte("last_active_at", sevenDaysAgoISO)
        // OI-79: a .range() loop needs a stable, unique sort key. Postgres
        // guarantees no row order without ORDER BY and PostgREST adds none, so
        // without this two pages can overlap or leave a gap — silently
        // double-alerting one user and skipping another. `users.id` is the PK.
        .order("id", { ascending: true })
        .range(offset, offset + PAGE_SIZE - 1);

      if (usersError) {
        console.error(`Failed to fetch users at offset ${offset}:`, usersError);
        // If first page fails, return error; otherwise continue with what we have
        if (offset === 0) {
          await logCronEnd(logId, "failed", {
            httpStatus: 500,
            errorSummary: `fetch users failed: ${String(usersError)}`,
          });
          return new Response(
            JSON.stringify({ error: "Failed to fetch active users" }),
            {
              status: 500,
              headers: { ...corsHeaders, "Content-Type": "application/json" },
            },
          );
        }
        break;
      }

      if (!users || users.length === 0) break;
      if (users.length < PAGE_SIZE) hasMore = false;

      batchNum++;
      totalUsers += users.length;
      const batchStart = Date.now();

      console.log(
        `morning-alert [generate]: processing batch ${batchNum}, ` +
          `${users.length} users (offset ${offset})`,
      );

      // Today's day, the streak and yesterday's nutrition for this page, with the app's rules (OI-538 Landing 4c).
      const facts = await loadMorningFacts(
        supabaseClient,
        (users as ActiveUser[]).map((u) => u.id),
        todayIST,
        yesterdayIST,
        deps,
      );
      if (facts.progressFailed) progressFailed++;
      if (facts.scheduleFailed) scheduleFailed++;
      if (facts.nutritionFailed) nutritionFailed++;
      vetoFailedUsers += facts.vetoFailedUsers;
      // A page that lost a whole facts read (schedule, progress, nutrition, or the veto read for each of its users).
      if (pageLostAWholeRead(facts, users.length)) pagesLostARead++;

      await processBatch(
        users,
        supabaseClient,
        todayIST,
        yesterdayIST,
        proUserIds,
        facts.facts,
        counts,
        dryRun,
      );

      console.log(
        `morning-alert [generate]: batch ${batchNum} done in ${Date.now() - batchStart}ms`,
      );

      offset += PAGE_SIZE;
    }

    const elapsed = Date.now() - startTime;
    console.log(
      `morning-alert [generate]: completed in ${elapsed}ms, ` +
        `${totalUsers} users across ${batchNum} batches, ` +
        `${counts.successCount} success, ${counts.proLightAlerts} pro_light, ${counts.freeAlerts} free, ${counts.errorCount} errors`,
    );

    // A failed facts read only drops lines (no day, streak or nutrition claim); the summary names it. A WHOLE read that
    // failed (that read failed on every page, or the veto read for every user) ends the cron row `failed` so it pages
    // (migration 139), as 4a's evening pushes do (H-5; hermes 4c delta F6); a dry run stays `success`. The snapshots
    // written by the run are kept and the response is unchanged.
    const summary = [
      dryRun ? "dry_run" : null,
      progressFailed > 0 ? `progress_read_failed pages=${progressFailed}` : null,
      scheduleFailed > 0 ? `schedule_read_failed pages=${scheduleFailed}` : null,
      vetoFailedUsers > 0 ? `veto_read_failed users=${vetoFailedUsers}` : null,
      nutritionFailed > 0 ? `nutrition_read_failed pages=${nutritionFailed}` : null,
    ].filter((x): x is string => x !== null).join("; ");
    // Every page lost a whole read (round 2 R2A F4 / F5: per PAGE, so a mixed run where each page lost a different
    // read pages too; a partial failure and a run with no users stay `success`).
    const wholeFactsFailed = batchNum > 0 && pagesLostARead === batchNum;
    const runStatus = !dryRun && wholeFactsFailed ? "failed" : "success";
    await logCronEnd(logId, runStatus, { httpStatus: 200, ...(summary ? { errorSummary: summary } : {}) });
    return new Response(
      JSON.stringify({
        status: "success",
        mode: "generate",
        users_processed: counts.successCount,
        pro_light_alerts: counts.proLightAlerts,
        free_alerts: counts.freeAlerts,
        errors: counts.errorCount,
        schedule_read_failed: scheduleFailed,
        nutrition_read_failed: nutritionFailed,
        ...(dryRun ? { dry_run: true, would_write: counts.wouldWrite } : {}),
        total_active: totalUsers,
        batches: batchNum,
        elapsed_ms: elapsed,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Sanitised 5xx: never leak raw exception / upstream provider text.
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[morning-alert] request_id=${requestId}`, err);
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

/** The production wiring: the real functions themselves. */
export function realDeps(): MorningAlertDeps {
  return {
    createClient,
    loadScheduleRequests,
    loadScheduleDays,
    loadDayVetoes,
    loadPartialDays,
    sendPushNotification,
    sendDetailed: sendPushNotificationDetailed,
  };
}

if (import.meta.main) {
  // Wrapped, not `serve(handler)`: serve's Handler passes `(req, connInfo)` and handler's second parameter is deps.
  serve((req) => handler(req));
}
