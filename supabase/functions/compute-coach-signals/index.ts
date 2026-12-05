// supabase/functions/compute-coach-signals/index.ts
// Nightly cron: computes dropout / pro_upgrade signals for every active user
// and writes them to coach_memory (plateau_risk_score is written NULL since
// migration 197, OI-538 Landing 4d-i: the one plateau rule is the app's e1RM scan).
// Pure SQL — no AI cost.
//
// Known limitation (v1): per-user RPC round-trip, one per user returned by
// active_users_for_signals().
//
// CORRECTED (OI-79, 2026-08-01) — this header used to say "with the 5000-user
// safety ceiling in active_users_for_signals(), worst-case is 5000
// round-trips". That was never reachable. active_users_for_signals() does carry
// an internal `limit 5000` (migration 028), but the function is called over
// PostgREST, which caps ANY response at db-max-rows (1000) — so the SQL limit
// of 5000 could never be observed and the real worst case was 1000, with the
// other 4000 users silently unprocessed and no error. The read is now paged
// (below), so the SQL `limit 5000` is once again the binding constraint and the
// worst case genuinely is 5000 round-trips.

import { createClient, SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { upsertCoachMemory } from "../_shared/coach_memory.ts";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { logCronEnd, logCronStart } from "../_shared/cron_telemetry.ts";
import { fetchAllPages } from "../_shared/paged_fetch.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  // ── Auth gate added 2026-07-26 (diagnose c3f8a1).
  //
  // This function shipped with NO authentication of any kind. It relied
  // entirely on verify_jwt=true at the gateway, which accepts ANY project-signed
  // JWT — including the anon key compiled into every APK and web bundle. Any
  // app user could therefore invoke it and drive up to 5000 RPC round-trips
  // (see the active_users_for_signals ceiling noted above).
  //
  // DEPLOY ORDER MATTERS: this gate must be deployed while verify_jwt is still
  // true (function is then double-protected), THEN verify_jwt flipped to false,
  // THEN migration 108 repoints the cron job onto CRON_SECRET. Flipping the flag
  // before this gate existed would have left the function briefly public.
  if (!await isAuthorizedCronCall(req)) {
    console.warn(`[compute-coach-signals] unauthorized caller; status=401`);
    return new Response(
      JSON.stringify({ error: "Unauthorized" }),
      { status: 401, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }

  const logId = await logCronStart("compute-coach-signals");
  const requestId = crypto.randomUUID().split("-")[0];
  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // OI-79: paged — see the corrected header note. Without this the RPC's own
    // `limit 5000` was unreachable and the batch silently stopped at 1000 users.
    const users = await fetchAllPages<{ user_id: string }>(
      () => supabase.rpc("active_users_for_signals"),
      { orderBy: "user_id", label: "compute-coach-signals active-users" },
    );

    let processed = 0;
    let failed = 0;
    for (const row of users ?? []) {
      const userId = (row as { user_id: string }).user_id;
      try {
        const signals = await computeSignalsForUser(supabase, userId);
        await upsertCoachMemory(supabase, userId, {
          ...signals,
          signals_computed_at: new Date().toISOString(),
        });
        processed++;
      } catch (perUserErr) {
        failed++;
        console.error(
          `[compute-coach-signals] request_id=${requestId} user=${userId} per-user-error:`,
          perUserErr,
        );
        // Continue — one bad user must not abort the batch.
      }
    }

    console.log(
      `[compute-coach-signals] request_id=${requestId} done processed=${processed} failed=${failed}`,
    );
    await logCronEnd(logId, "success", { httpStatus: 200, requestId });
    return new Response(
      JSON.stringify({ status: "ok", processed, failed, request_id: requestId }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    console.error(`[compute-coach-signals] request_id=${requestId}`, err);
    await logCronEnd(logId, "failed", {
      httpStatus: 500,
      requestId,
      // NOT String(err): the dominant throw here is `if (error) throw error`
      // on a supabase-js PostgrestError, which is a plain {message, details,
      // hint, code} object — not an Error subclass — so String() yields
      // "[object Object]" and the telemetry carries no diagnostic content for
      // exactly the failure it exists to surface.
      errorSummary: (err as { message?: string } | null)?.message ??
        String(err),
    });
    return new Response(
      JSON.stringify({ error: "Internal server error", request_id: requestId }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
});

async function computeSignalsForUser(
  supabase: SupabaseClient,
  userId: string,
): Promise<{
  dropout_risk_score: number | null;
  plateau_risk_score: number | null;
  pro_upgrade_probability: number | null;
}> {
  // oi79-ok: single-user RPC — computes the three signals for ONE user_id and
  // returns one row. Called inside the per-user loop; cannot approach the cap.
  const { data, error } = await supabase.rpc("compute_coach_signals_for_user", {
    p_user_id: userId,
  });
  if (error) throw error;
  if (!data || !Array.isArray(data) || data.length === 0) {
    return {
      dropout_risk_score: null,
      plateau_risk_score: null,
      pro_upgrade_probability: null,
    };
  }
  const r = data[0] as {
    dropout_risk_score: number | null;
    plateau_risk_score: number | null;
    pro_upgrade_probability: number | null;
  };
  return {
    dropout_risk_score: r.dropout_risk_score,
    plateau_risk_score: r.plateau_risk_score,
    pro_upgrade_probability: r.pro_upgrade_probability,
  };
}
