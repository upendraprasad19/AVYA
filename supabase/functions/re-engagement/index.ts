/**
 * re-engagement: the noon check-in for people who stopped opening the app.
 *
 * Cron: 30 06 * * * (UTC) = 12:00 IST, daily (migration 031, body `{}`).
 *
 * It goes out on the 3rd, 7th and 14th IST day after the last day the app was open (`users.last_active_at`), then
 * stops: `check_in.ts`, plan docs/plans/2026-12-30-welcome-back.md. Free and PRO. One fixed text (`message.ts`), no AI.
 * Respects the switch "Check-ins When Away", sick days and `coach_memory.private_mode` (no name).
 *
 * One run a day: a second one sends nothing (`already_ran`). Body `{"dry_run": true}` sends and marks nothing, writes
 * no cron row and answers with the counts.
 */

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { sendPushNotification } from "../_shared/send_notification.ts";
import { markProactiveSent } from "../_shared/proactive_dedup.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { logCronEnd, logCronStart } from "../_shared/cron_telemetry.ts";
import { readCronRunBody } from "../_shared/cron_run_body.ts";
import { ranBefore, runCheckIn } from "./check_in.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const reply = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[cron-auth-gate] unauthorized caller; status=401`);
    return reply(401, { error: "Unauthorized" });
  }

  const requestId = crypto.randomUUID().split("-")[0];
  const body = await readCronRunBody(req);
  const dryRun = body.ok && body.dryRun;
  // A dry run must not count as today's run.
  const logId = dryRun ? null : await logCronStart("re-engagement");
  if (!body.ok) {
    await logCronEnd(logId, "failed", { httpStatus: 400, requestId, errorSummary: `bad_request_body keys=${body.keys}` });
    return reply(400, { error: "bad_request" });
  }

  try {
    const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
    const now = new Date();
    if (!dryRun && await ranBefore(supabase, logId, now)) {
      console.log(`[re-engagement] request_id=${requestId} already ran today`);
      await logCronEnd(logId, "success", { httpStatus: 200, requestId });
      return reply(200, { status: "already_ran", sent: 0 });
    }
    const counts = await runCheckIn(supabase, {
      send: sendPushNotification,
      markSent: (userId) => markProactiveSent(supabase, userId, "re_engagement"),
    }, { now, dryRun });
    console.log(`[re-engagement] request_id=${requestId} dry_run=${dryRun} ${JSON.stringify(counts)}`);
    await logCronEnd(logId, "success", { httpStatus: 200, requestId });
    return reply(200, { status: "success", dry_run: dryRun, ...counts });
  } catch (err) {
    console.error(`[re-engagement] request_id=${requestId}`, err);
    await logCronEnd(logId, "failed", {
      httpStatus: 500,
      requestId,
      // NOT a bare String(err): a supabase-js PostgrestError is a plain
      // {message, details, hint, code} object, so String() yields "[object Object]".
      errorSummary: (err as { message?: string } | null)?.message ?? String(err),
    });
    return reply(500, { error: "Internal server error", request_id: requestId });
  }
});
