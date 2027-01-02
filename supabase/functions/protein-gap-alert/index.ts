/**
 * protein-gap-alert — Brainstorm §5 trigger #3 (PRO only).
 *
 * Cron: 30 14 * * * (UTC) = 20:00 IST = 8pm IST daily.
 * Cron registration deferred to T6 (batched migration).
 *
 * Scans active PRO users whose today's protein intake is under 80 % of their
 * daily protein target (`IN_DAY_PROTEIN_BAR` in message.ts, founder decision 4,
 * 2026-12-01; was 60 %). Pushes a "Xg short" nudge with a diet-aware
 * quick-fix suggestion (paneer/milk for veg, chicken/eggs for non-veg).
 * Offers to follow up with a full dinner suggestion via the AI coach.
 *
 * Tier: PRO only (filtered via subscriptions.status='active' AND end_date > now()).
 *
 * Target and intake (OI-538 Landing 4c B-pass, diagnose 4c7e1a): today's protein target is the
 * `user_profile.target_history` entry in force today (`proteinTargetOf`, the app's history rule); none =
 * skip the user (never nudge without a confirmed target). Today's protein is the app's count of today's
 * slot rows (`todayProteinByUser`: the restore's admission, clamp and one copy per entry).
 *
 * Dedup: each user gets at most one protein_gap push per day, gated via
 * _shared/proactive_dedup.ts → coach_memory.last_proactive_type.
 *
 * Notification preference: respects
 * `protein_alerts.enabled`, read via _shared/notification_prefs.ts
 * (source: user_preferences.notification_preferences since OI-98 / e4a1b7)
 * (default = enabled when absent — most permissive default per T1 pattern).
 */

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { sendPushNotification } from "../_shared/send_notification.ts";
import {
  markProactiveSent,
  shouldSendProactive,
} from "../_shared/proactive_dedup.ts";
import { fetchCoachMemory } from "../_shared/coach_memory.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";
import { logCronStart, logCronEnd } from "../_shared/cron_telemetry.ts";
import {
  fetchNotificationPrefs,
  isNotificationEnabled,
} from "../_shared/notification_prefs.ts";
import { fetchAllByIds, fetchAllPages } from "../_shared/paged_fetch.ts";
import { buildProteinGapMessage, proteinGapDecisionOf, todayProteinByUser } from "./message.ts";
import { istDateStr } from "../_shared/ist_date.ts";
import { fetchSickToday } from "../_shared/sick_today.ts";
import { NSLOT_MEAL_TYPES } from "../_shared/on_target.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;


// Audit C-4 (2026-05-11, closes-diagnose 7ad0c4): added CRON_SECRET / service-role-key gate.
serve(async (req: Request) => {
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
  const logId = await logCronStart("protein-gap-alert");

  try {
    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    // Today's IST date from the one shared helper (hermes 4c: the local copy's offset was unpinned).
    const todayIST = istDateStr();

    // 1. All active PRO users (status='active' AND end_date > now()).
    //    Mirrors weekly-report's PRO gate.
    //    OI-79: paginated. An un-ranged read stops at PostgREST's db-max-rows
    //    (1000) with HTTP 200 and error===null, so past 1000 active subs the
    //    tail of the PRO base would silently stop receiving this alert.
    // Pinned once, outside the per-page closure — an inline `new Date()` is
    // re-evaluated on every page request, so pages get offset into different
    // result sets and a subscription expiring mid-scan silently drops the row
    // at the page boundary. See _shared/subscription.ts for the full note.
    const cutoffIso = new Date().toISOString();
    const proSubs = await fetchAllPages<{ user_id: string }>(
      () =>
        supabase
          .from("subscriptions")
          .select("user_id")
          .eq("status", "active")
          .gt("end_date", cutoffIso),
      { orderBy: "id", label: "protein-gap-alert pro-subs" },
    );

    if (!proSubs || proSubs.length === 0) {
      console.log(
        `[protein-gap-alert] request_id=${requestId} no active PRO users`,
      );
      await logCronEnd(logId, "success", { httpStatus: 200, requestId });
      return new Response(
        JSON.stringify({ status: "success", pro_users: 0, sent: 0 }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const proUserIds = [
      ...new Set(
        proSubs.map((s: Record<string, unknown>) => s.user_id as string),
      ),
    ];

    // 2. Sum today's protein per user from nutrition_logs (one row per
    //    meal_type per day; column is `total_protein`, NOT `total_protein_g`).
    //
    //    OI-79 — this is the single most exposed read in the cron fleet, and
    //    truncating it is worse than missing a user: it produces a WRONG push.
    //    nutrition_logs holds up to 4 rows per user per day (one per meal
    //    type, live-verified), so a bare .in() read clips at ~250 active PRO
    //    users. The rows that fall off are meals the user DID log, so their
    //    protein sums low, and someone who hit their target gets told they are
    //    short. Paged + chunked: fetchAllByIds bounds the URL (chunk) AND the
    //    row count (page) — chunking alone bounds only the former.
    const nutritionRows = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabase
          .from("nutrition_logs")
          // OI-538 4c B-pass: every field the restore reads, so today's protein is the app's (todayProteinByUser).
          .select("id, user_id, date, rev, meal_type, entries, total_calories, total_protein, total_carbs, total_fat, total_fiber")
          .eq("date", todayIST)
          // Only the four slots the restore admits (hermes 4c HA F3): a direct insert with any other meal_type is never
          // read, so it cannot grow this read.
          .in("meal_type", [...NSLOT_MEAL_TYPES])
          .in("user_id", chunk),
      proUserIds,
      { orderBy: "id", label: "protein-gap-alert nutrition" },
    );

    const proteinByUser = todayProteinByUser(nutritionRows ?? [], todayIST);

    // 3. Today's protein target per user: the app's target history (OI-538 4c B-pass seat B F6; decision D-4). The
    //    old protein_grams / snapshot daily_targets fallback is gone with the snapshot read. Paged as well as chunked
    //    (OI-79): truncation past db-max-rows drops rows with NO error. `fetchAllByIds` throws on a page error, so
    //    the Unit C "throw → cron telemetry failed → next tick retries" contract holds.
    const profiles = await fetchAllByIds<Record<string, unknown>>(
      (chunk) =>
        supabase
          .from("user_profile")
          .select("user_id, target_history, diet_preference")
          .in("user_id", chunk),
      proUserIds,
      { orderBy: "id", label: "protein-gap-alert profiles" },
    );

    const profileByUser = new Map<string, Record<string, unknown>>(
      (profiles ?? []).map((p: Record<string, unknown>) => [
        p.user_id as string,
        p,
      ]),
    );
    // 4. Walk each PRO user, decide if at-risk, send.
    let sent = 0;
    let onTrack = 0;
    let noTarget = 0;
    let dedupSkipped = 0;
    let prefSkipped = 0;
    let sick = 0;
    let errors = 0;

    // F7 — preferences come from the LATEST snapshot per user, separately from
    // the today-pinned content read above. One extra batched query per run.
    const notifPrefs = await fetchNotificationPrefs(supabase, proUserIds);
    // First month 3b: "my reminders stop" while somebody is sick.
    const sickToday = await fetchSickToday(supabase, proUserIds, todayIST);

    for (const userId of proUserIds) {
      const profile = profileByUser.get(userId) ?? {};

      // Today's target from the app's target history only (D-4; OI-538 4c B-pass seat B F6): no protein_grams or
      // snapshot fallback. No entry = no push.
      // The per-user decision is one pure, tested function (hermes 4c): no target / on track / send with the gap.
      const decision = proteinGapDecisionOf(profile.target_history, proteinByUser.get(userId), todayIST);
      if (decision.kind === "no_target") {
        noTarget++;
        continue;
      }
      if (decision.kind === "on_track") {
        onTrack++;
        continue;
      }

      // Notification preference — read from the LATEST snapshot, not this
      // today-pinned one (F7 / Unit E).
      //
      // The date pin above is correct for CONTENT: a protein-gap alert needs
      // today's intake. It was wrong for PREFERENCES. Live, only 1 of 91
      // snapshot rows is dated today, so for ~16 of 17 users `snap` simply did
      // not exist and this check never ran — the toggle looked implemented and
      // was inert. Preferences are not time-series data; the most recent known
      // value is the right one however old.
      if (!isNotificationEnabled(notifPrefs, userId, "protein_alerts")) {
        prefSkipped++;
        continue;
      }
      if (sickToday.has(userId)) {
        sick++;
        continue;
      }

      // Dedup gate.
      const allow = await shouldSendProactive(supabase, userId, "protein_gap");
      if (!allow) {
        dedupSkipped++;
        continue;
      }

      // Personalize: preferred_name from coach_memory (private_mode aware),
      // diet_preference from user_profile, in any stored spelling: message.ts
      // reads it through _shared/food_types.ts normalizeFoodType (the five
      // food types veg / non_veg / eggetarian / pescatarian / vegan; diet
      // plan Unit 2b).
      const memory = await fetchCoachMemory(supabase, userId);
      const usableMemory = memory?.private_mode ? null : memory;
      const preferredName = usableMemory?.preferred_name as string | null;
      // OI-47 round 1 (historical): this firstName feeds the deterministic
      // template message (cron-ai-removal batch, 2026-09-16, removed the
      // Gemini path this comment used to contrast against). Sanitisation
      // still matters: the template interpolates this value directly.
      // Splitting on whitespace drops spaces but not CR, U+2028/2029/0085,
      // controls or angle runs.
      const firstName = preferredName
          ? sanitizeIdentifier(preferredName.split(" ")[0], { maxLen: 32 })
          : null;
      const diet = (profile.diet_preference as string | null) ?? null;

      const message = buildProteinGapMessage(firstName, decision.gap, diet);

      try {
        const ok = await sendPushNotification({
          userId,
          title: "Protein gap",
          message,
          screen: "/ai_coach",
        });
        if (ok) {
          sent++;
          await markProactiveSent(supabase, userId, "protein_gap");
        } else {
          errors++;
        }
      } catch (e) {
        console.warn(
          `[protein-gap-alert] send failed for ${userId}:`,
          e,
        );
        errors++;
      }
    }

    console.log(
      `[protein-gap-alert] request_id=${requestId} pro_users=${proUserIds.length} sent=${sent} on_track=${onTrack} no_target=${noTarget} dedup_skipped=${dedupSkipped} pref_skipped=${prefSkipped} sick=${sick} errors=${errors}`,
    );

    await logCronEnd(logId, "success", { httpStatus: 200, requestId });
    return new Response(
      JSON.stringify({
        status: "success",
        pro_users: proUserIds.length,
        sent,
        on_track: onTrack,
        no_target: noTarget,
        dedup_skipped: dedupSkipped,
        pref_skipped: prefSkipped,
        sick,
        errors,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Sanitised 5xx — never leak raw exception / SQL text.
    console.error(`[protein-gap-alert] request_id=${requestId}`, err);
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
});
