/**
 * plateau-alert — the PRO plateau push (cron `30 13 * * *` UTC = 19:00 IST, job `proactive_plateau_alert`).
 *
 * SENDS NOTHING since OI-538 Landing 4d-i (diagnose 65d0a1). It used to push PRO users whose
 * `coach_memory.plateau_risk_score` was >= 0.7, a score built from flat body weight plus calories over target, which
 * is not the app's plateau (the e1RM scan over compound lifts, founder ruling (g)). Migration 197 stores NULL for that
 * score, and this job no longer reads it at all: it keeps the cron auth gate and the cron telemetry row, and answers
 * `sent: 0`. With no database client and no push sender in this file, no change to a stored value can make it push
 * (hermes HD F2, HA F5: a reader of the column could still have fired on a score written back by a racing nightly
 * run). Landing 4d-iii rebuilds the push on the app's scan (`_shared/plateau_scan.ts`), once per lift per plateau
 * (founder decision 5), under the same `plateau_alert` notification switch. Quieter than the app is acceptable until
 * then; louder is not (D-1).
 */

import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { logCronEnd, logCronStart } from "../_shared/cron_telemetry.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

// Audit C-4 (2026-05-11, closes-diagnose 7ad0c4): the cron auth gate stays.
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[cron-auth-gate] unauthorized caller; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const requestId = crypto.randomUUID().split("-")[0];
  const logId = await logCronStart("plateau-alert");
  try {
    console.log(`[plateau-alert] request_id=${requestId} sends nothing until OI-538 Landing 4d-iii`);
    await logCronEnd(logId, "success", { httpStatus: 200, requestId });
    return new Response(
      JSON.stringify({ status: "success", candidates: 0, sent: 0, disabled_until: "oi538_landing_4d_iii" }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    console.error(`[plateau-alert] request_id=${requestId}`, err);
    await logCronEnd(logId, "failed", { httpStatus: 500, requestId, errorSummary: "internal error" });
    return new Response(
      JSON.stringify({ error: "Internal server error", request_id: requestId }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});
