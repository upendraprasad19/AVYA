// supabase/functions/delete-account/index.ts
// DPDP §17 hard erasure — full account deletion with Razorpay cancel, OneSignal
// unsubscribe, Storage purge, auth.users cascade, and audit log.
//
// Flow (order matters):
//   1. JWT auth via getUser (server-side verify, not just header)
//   2. Rate limit — 5 attempts per user per hour (audit Hermes-R2 #9, 7ad009)
//   3. Confirmation token check — body must have DELETE-MY-ACCOUNT-<uid8>
//   4. Razorpay subscription cancel — best-effort/NON-FATAL (a2c8e6): cancel-first
//      (protects user from post-deletion charges); a failure is RECORDED in
//      account_deletion_log.razorpay_cancel_status and the erasure PROCEEDS so a
//      Razorpay outage can't block a legally-required DPDP §17 deletion
//   4b. Google Play (OI-519): cancel each non-refunded Play subscription through RevenueCat, then delete the
//      RevenueCat customer only if every cancel succeeded; best-effort/NON-FATAL, a failure raises a critical alert
//      (revenuecat_leg.ts)
//   5. OneSignal player unsub — best-effort, non-fatal
//   6. Storage purge (every USER_OWNED_BUCKETS bucket) — best-effort, per-bucket errors logged
//   7. auth.users delete (service-role) — CASCADE through public.users + all FKs
//      (5 community surfaces get user_id = NULL per migration 049, not deleted).
//      Refused, or any fault after the user confirmed, or a subscription or files left behind: a critical alert
//      (refused.ts, OI-753)
//   8. Audit insert to account_deletion_log (no FK, survives auth delete)
//
// verify_jwt: true at deploy (user must be authenticated).
// Error sanitization: every non-200 returns { error: <code>, request_id: <8-hex> }.
// No PII in error response bodies.
//
// closes-diagnose: 7ad009 (audit Hermes-R2 #9 rate limit, 2026-05-11)
// closes-diagnose: e8a1c3 (JWT auth — service-role client + getUser(token); the prior
//   createClient(url, userJWT).getUser() rejected EVERY valid user token → 401. 2026-06-12 Obs#10)

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { purgeUserStorage } from "../_shared/purge_user_storage.ts";
import { USER_OWNED_BUCKETS } from "../_shared/user_owned_buckets.ts";
import { cancelPlayRows, deletePlayCustomer, PLAY_DELETE_ALERT_SOURCE, type PlayDeleteDeps } from "./revenuecat_leg.ts";
import { codeOf, countsOf, type DeletionWatch, errorOf, watchDeletion, whereIsUser } from "./refused.ts";

// ── CORS headers (inline — no cors.ts in _shared for this project) ────────────
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

// ── Env vars — fail fast at startup if any are missing ──────────────────────
const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const RAZORPAY_KEY_ID = Deno.env.get("RAZORPAY_KEY_ID");
const RAZORPAY_KEY_SECRET = Deno.env.get("RAZORPAY_KEY_SECRET");
const ONESIGNAL_APP_ID = Deno.env.get("ONESIGNAL_APP_ID");
const ONESIGNAL_REST_API_KEY = Deno.env.get("ONESIGNAL_REST_API_KEY");

if (
  !SUPABASE_URL ||
  !SERVICE_ROLE ||
  !RAZORPAY_KEY_ID ||
  !RAZORPAY_KEY_SECRET ||
  !ONESIGNAL_APP_ID ||
  !ONESIGNAL_REST_API_KEY
) {
  console.error(
    "[delete-account] STARTUP FAILED — missing env vars:",
    {
      SUPABASE_URL: !!SUPABASE_URL,
      SERVICE_ROLE: !!SERVICE_ROLE,
      RAZORPAY_KEY_ID: !!RAZORPAY_KEY_ID,
      RAZORPAY_KEY_SECRET: !!RAZORPAY_KEY_SECRET,
      ONESIGNAL_APP_ID: !!ONESIGNAL_APP_ID,
      ONESIGNAL_REST_API_KEY: !!ONESIGNAL_REST_API_KEY,
    },
  );
  // Throw to fail the function startup — surfaces as 500 Internal Server Error
  throw new Error("[delete-account] required env vars not set");
}

// Rate-limit config (Hermes-R2 #9, 7ad009; moved onto usage_counters OI-162
// slice 4, f2c8d5): 5 attempts per user per hour, enforced atomically via
// `consume_quota()` against `usage_counters` (quota_key `delete_account`).
// ⚠ The PRIOR mechanism (count(*) on ai_coach_interactions rows with
// channel='delete_account_attempt') NEVER WORKED — that table has no
// `prompt_snippet`/`response_snippet` columns and `user_message` is NOT NULL
// with no default, so the fire-and-forget insert failed every time into a
// handler that only logged a warning. `attemptCount` was structurally always
// 0 and this limit has never fired in production. See f2c8d5.
const RATE_LIMIT_MAX = 5;
const RATE_LIMIT_WINDOW_MS = 60 * 60 * 1000; // 1 hour, FIXED bucket (not rolling)
const RATE_LIMIT_QUOTA_KEY = "delete_account";

// ── Helper: sanitized error response (no PII, no stack traces) ───────────────
function jsonError(
  status: number,
  error: string,
  requestId: string,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(
    JSON.stringify({ error, request_id: requestId }),
    {
      status,
      headers: { ...corsHeaders, ...extraHeaders, "Content-Type": "application/json" },
    },
  );
}

// ── Main handler ─────────────────────────────────────────────────────────────
serve(async (req: Request) => {
  // Preflight
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") {
    const requestId = crypto.randomUUID().split("-")[0];
    return jsonError(405, "method_not_allowed", requestId);
  }

  const requestId = crypto.randomUUID().split("-")[0];
  // From the user's confirmation until the account is gone: a fault in between must be heard of (OI-753).
  let watch: DeletionWatch | null = null;

  try {
    // ── 1. JWT AUTH ──────────────────────────────────────────────────────────
    // Must re-validate server-side — never trust header alone.
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      console.warn(`[delete-account] request_id=${requestId} missing auth header`);
      return jsonError(401, "unauthenticated", requestId);
    }

    // Validate the user's JWT explicitly via getUser(<token>) — confirms the token
    // is for a real authenticated user. Obs#10 (2026-06-12 live E2E): the prior
    // `createClient(SUPABASE_URL, <userJWT>).auth.getUser()` passed the USER JWT as
    // the supabaseKey, so the apikey header became the userJWT (which GoTrue
    // rejects) AND getUser() got no token to validate → EVERY valid user token got
    // 401 → DPDP §17 erasure was unreachable for ALL users. Mirror the working EFs
    // (daily-snapshot / ai-media-proxy / assess-body-composition): a service-role
    // client + getUser(token). Proven live: /auth/v1/user + ai-proxy accept the same
    // token (200) that the old delete-account path rejected (401, req 84b8f6ad).
    const token = authHeader.replace("Bearer ", "");
    const userClient = createClient(SUPABASE_URL as string, SERVICE_ROLE as string);
    const { data: userRes, error: userErr } = await userClient.auth.getUser(token);
    if (userErr || !userRes?.user) {
      console.warn(
        `[delete-account] request_id=${requestId} auth getUser failed:`,
        userErr?.message,
      );
      return jsonError(401, "unauthenticated", requestId);
    }
    const userId = userRes.user.id;

    // Admin client for all privileged operations below
    const admin = createClient(SUPABASE_URL as string, SERVICE_ROLE as string);

    // ── 2. RATE LIMIT (Hermes-R2 #9, 7ad009; OI-162 slice 4, f2c8d5) ─────────
    // 5 attempts per user per hour. Prevents DoS where a malicious actor
    // knowing a target's 8-char user_id prefix repeatedly attempts deletion
    // (each attempt fires Razorpay + DB queries before the 400 reject).
    // `consume_quota()` both CHECKS and INCREMENTS atomically — one call
    // replaces the old count-then-insert pair, which was never atomic and
    // (per the header note above) never actually wrote anything either.
    // FIXED bucket, not rolling: consume_quota's PK includes window_start, so
    // this permits a burst of up to 2x the limit across a bucket boundary
    // (5 near :59, 5 more at :00). Accepted — the confirmation-token check
    // below (caller's own 8-char user-id prefix) is the primary control; this
    // limit is secondary defense-in-depth, not a cross-account guard (a
    // caller can only ever rate-limit their OWN account, since userId comes
    // from their own validated JWT).
    // Hermes L21 F3 (2026-09-11): deliberately UTC epoch-floor, not IST,
    // and stated rather than left to look like an oversight against
    // CLAUDE.md §4.5's IST rule — that rule governs user-visible DAILY
    // reset moments, and this is a sub-day rate-limit bucket with no
    // user-visible reset; only bucket DURATION is observable (via
    // Retry-After), and duration is timezone-invariant. Full reasoning:
    // diagnose f2c8d5's `ist_handling` field.
    const bucketStartMs =
      Math.floor(Date.now() / RATE_LIMIT_WINDOW_MS) * RATE_LIMIT_WINDOW_MS;
    const bucketStart = new Date(bucketStartMs).toISOString();
    const { data: usedCount, error: rateErr } = await admin.rpc(
      "consume_quota",
      {
        p_user_id: userId,
        p_quota_key: RATE_LIMIT_QUOTA_KEY,
        p_window_start: bucketStart,
        p_limit: RATE_LIMIT_MAX,
      },
    );

    if (rateErr) {
      // Fail-open: log + continue. A DPDP §17 erasure is a legal right and
      // must not be blocked by a counter outage. (Deliberately DIFFERENT from
      // verify-payment below, which now fails CLOSED — see that file's
      // comment for why the two differ.)
      console.warn(
        `[delete-account] request_id=${requestId} consume_quota failed (fail-open):`,
        rateErr.message,
      );
    } else if (usedCount === -1) {
      const retryAfterSeconds = Math.max(
        1,
        Math.ceil((bucketStartMs + RATE_LIMIT_WINDOW_MS - Date.now()) / 1000),
      );
      console.warn(
        `[delete-account] request_id=${requestId} user=${userId} rate-limited ` +
          `(quota_key=${RATE_LIMIT_QUOTA_KEY}, limit=${RATE_LIMIT_MAX})`,
      );
      return jsonError(
        429,
        "rate_limited",
        requestId,
        { "Retry-After": String(retryAfterSeconds) },
      );
    }

    // ── 3. CONFIRMATION TOKEN ────────────────────────────────────────────────
    // Prevents a stolen JWT replay from triggering deletion without also knowing
    // the user's own ID prefix. Body must contain exact token.
    let body: Record<string, unknown>;
    try {
      body = await req.json();
    } catch {
      return jsonError(400, "invalid_request_body", requestId);
    }

    const expected = `DELETE-MY-ACCOUNT-${userId.substring(0, 8)}`;
    if (body.confirmation_token !== expected) {
      console.warn(
        `[delete-account] request_id=${requestId} user=${userId} confirmation_token_mismatch`,
      );
      return jsonError(400, "confirmation_token_mismatch", requestId);
    }

    console.log(
      `[delete-account] request_id=${requestId} user=${userId} confirmed — starting erasure`,
    );
    watch = watchDeletion(admin, { userId, requestId });
    watch.at("razorpay");

    // ── 4. RAZORPAY CANCEL — best-effort, NON-FATAL (a2c8e6) ─────────────────
    // DPDP §17 erasure is a legal RIGHT that must NOT be indefinitely blocked by
    // an external dependency (a Razorpay API hiccup). Pre-fix ANY cancel failure
    // returned 502 and ABORTED the entire erasure — an external outage could
    // block a legally-required deletion. We still CANCEL FIRST (a healthy cancel
    // protects the user from post-deletion charges), but a FAILURE is now
    // RECORDED DURABLY in account_deletion_log.razorpay_cancel_status (no FK,
    // survives the auth delete) for out-of-band follow-up — the user is NOT
    // silently left subscribed — and the erasure PROCEEDS.
    let razorpayStatus = "no_active_sub";
    const cancelFailures: string[] = [];

    const { data: subs, error: subsErr } = await admin
      .from("subscriptions")
      .select("razorpay_subscription_id")
      .eq("user_id", userId)
      .eq("status", "active");

    if (subsErr) {
      console.error(
        `[delete-account] request_id=${requestId} subscription lookup failed` +
          ` (non-fatal, proceeding with erasure):`,
        subsErr.message,
      );
      razorpayStatus = "lookup_failed";
    }

    for (const sub of subs ?? []) {
      if (!sub.razorpay_subscription_id) continue;

      try {
        const razorRes = await fetch(
          `https://api.razorpay.com/v1/subscriptions/${sub.razorpay_subscription_id}/cancel`,
          {
            method: "POST",
            headers: {
              Authorization:
                "Basic " +
                btoa(`${RAZORPAY_KEY_ID}:${RAZORPAY_KEY_SECRET}`),
              "Content-Type": "application/json",
            },
          },
        );

        if (!razorRes.ok) {
          const detail = await razorRes.text();
          console.error(
            `[delete-account] request_id=${requestId} razorpay cancel failed` +
              ` (non-fatal) sub=${sub.razorpay_subscription_id} status=${razorRes.status} body=${detail}`,
          );
          cancelFailures.push(`${sub.razorpay_subscription_id}:${razorRes.status}`);
          continue;
        }

        razorpayStatus = "cancelled";
        console.log(
          `[delete-account] request_id=${requestId} razorpay sub=${sub.razorpay_subscription_id} cancelled`,
        );
      } catch (e) {
        console.error(
          `[delete-account] request_id=${requestId} razorpay cancel exception` +
            ` (non-fatal):`,
          e,
        );
        cancelFailures.push(`${sub.razorpay_subscription_id}:exception`);
      }
    }

    // Record any failed cancellation(s) durably so the subscription can be
    // cancelled out-of-band. The erasure still proceeds (DPDP §17).
    if (cancelFailures.length > 0) {
      razorpayStatus = `cancel_failed:${cancelFailures.join(",")}`.slice(0, 400);
    }

    // ── 4b. GOOGLE PLAY CANCEL (RevenueCat) — best-effort, NON-FATAL (OI-519 U4) ─
    // Same rule as the Razorpay leg: cancel first, never block the erasure. It
    // does not read the mirror switch. A failure is a critical `alerts` row (the
    // durable record: account_deletion_log has no Play column) naming the user
    // whose Google subscription must be cancelled by hand. Only the CANCELS run
    // here; the RevenueCat customer is deleted after the auth delete (section 6b):
    // a cancel's webhook must not re-create it while the users row still exists.
    const playDeps: PlayDeleteDeps = {
      secret: Deno.env.get("REVENUECAT_SECRET_KEY") ?? null,
      readPlayTxns: async () => {
        const { data, error } = await admin
          .from("subscriptions")
          .select("store_original_transaction_id, status")
          .eq("user_id", userId)
          .eq("store", "play")
          .neq("status", "cancelled")
          .limit(10);
        if (error) return { error: String(error.code ?? "unknown") };
        return {
          txns: (data ?? []).map((r: { store_original_transaction_id: string | null; status: string }) => ({
            txn: r.store_original_transaction_id ?? null,
            expired: r.status === "expired",
          })),
        };
      },
      alert: async (summary, context) => {
        const { error } = await admin.from("alerts").insert({
          source: PLAY_DELETE_ALERT_SOURCE,
          severity: "critical",
          summary,
          context_json: { ...context, request_id: requestId },
        });
        if (error) {
          console.error(
            `[delete-account] request_id=${requestId} play alert insert failed code=${error.code ?? "unknown"}`,
          );
        }
      },
    };
    watch.at("google_play", { subscription: razorpayStatus });
    const play = await cancelPlayRows(userId, playDeps);
    console.log(`[delete-account] request_id=${requestId} play=${play.status}`);

    // ── 4. ONESIGNAL UNSUBSCRIBE — best-effort, non-fatal ────────────────────
    // Unsubscribe the device so it stops receiving pushes after account deletion.
    // If this fails, the device just keeps receiving pushes until OS uninstall —
    // annoying but not a data integrity risk.
    watch.at("push", { google_play: play.status });
    try {
      const { data: progress, error: progressErr } = await admin
        .from("user_progress")
        .select("onesignal_player_id")
        .eq("user_id", userId)
        .maybeSingle();

      if (progressErr) {
        console.warn(
          `[delete-account] request_id=${requestId} onesignal lookup error (non-fatal):`,
          progressErr.message,
        );
      } else {
        const playerId = progress?.onesignal_player_id;
        if (playerId) {
          await fetch(
            `https://onesignal.com/api/v1/players/${playerId}?app_id=${ONESIGNAL_APP_ID}`,
            {
              method: "DELETE",
              headers: {
                Authorization: `Basic ${ONESIGNAL_REST_API_KEY}`,
              },
            },
          ).catch((e) =>
            console.warn(
              `[delete-account] request_id=${requestId} onesignal unsub failed (non-fatal):`,
              e,
            )
          );
          console.log(
            `[delete-account] request_id=${requestId} onesignal player_id=${playerId} unsubscribed`,
          );
        } else {
          console.log(
            `[delete-account] request_id=${requestId} no onesignal player_id on record`,
          );
        }
      }
    } catch (e) {
      console.warn(
        `[delete-account] request_id=${requestId} onesignal step error (non-fatal):`,
        e,
      );
    }

    // ── 5. STORAGE PURGE — best-effort, non-fatal ────────────────────────────
    // Purge all user-owned objects in every bucket the app writes to
    // (USER_OWNED_BUCKETS — single-owner audit 2026-09-26, P0 #6: avatars and
    // banners were missed). Recursive (OI-32); errors are accumulated in
    // purgeStats and logged but never block the delete.
    watch.at("files");
    const purgeStats = await purgeUserStorage(
      admin.storage,
      userId,
      USER_OWNED_BUCKETS,
      requestId,
    );

    // ── 6. AUTH.USERS DELETE ─────────────────────────────────────────────────
    // Service-role admin call. This cascades through:
    //   auth.users → public.users (FK ON DELETE CASCADE per migration 039)
    //   public.users → user_profile, user_preferences, user_progress,
    //                  workout_logs, nutrition_logs, weight_logs, ... (standard FKs)
    //   5 community surfaces (user_custom_exercises, user_custom_foods,
    //   community_reviews, food_corrections, promo_code_uses) get user_id = NULL
    //   via ON DELETE SET NULL per migration 049.
    //   account_deletion_log has NO FK — survives the delete.
    watch.at("account", { files: countsOf(purgeStats) });
    const delErr = await errorOf(() => admin.auth.admin.deleteUser(userId));

    // An error can also be a dropped line after the deletion went through: ask.
    if (delErr) {
      const user = await whereIsUser(delErr, () => admin.auth.admin.getUserById(userId));
      console.error(
        `[delete-account] request_id=${requestId} auth delete failed code=${codeOf(delErr)} user=${user}:`,
        (delErr as Error).message,
      );
      if (user !== "gone") {
        // Only a user who is known to be there was refused; the app says no more than that either.
        const refused = user === "there";
        await watch.report(refused ? "refused" : "fault", delErr);
        return jsonError(500, refused ? "auth_delete_failed" : "internal_error", requestId);
      }
    }
    // Beside what follows, not before it: the log row does not wait for an alert.
    const settled = watch.gone(razorpayStatus, purgeStats);

    console.log(
      `[delete-account] request_id=${requestId} user=${userId} auth.users deleted`,
    );

    // ── 6b. REVENUECAT CUSTOMER DELETE (OI-519) — best-effort, NON-FATAL ─────
    // After the auth delete: the mirror now refuses this uid (no users row), so
    // no webhook can re-create the customer this DELETE erases. Never rethrows
    // (point of no return); a failure is a critical alert from the leg.
    if (play.deleteCustomer) {
      try {
        const customer = await deletePlayCustomer(userId, playDeps);
        console.log(`[delete-account] request_id=${requestId} play_customer=${customer.status}`);
      } catch (_) {
        console.error(`[delete-account] request_id=${requestId} play_customer=exception`);
      }
    }

    // ── 7. AUDIT LOG ─────────────────────────────────────────────────────────
    // Inserted AFTER auth delete — table has no FK, so the row survives. It MUST
    // NOT rethrow: the account is already gone (point of no return). d5b2f8
    // (2026-06-12 live E2E): a PostgREST builder is a thenable with NO `.catch()`
    // method, so the old `.insert({...}).catch(...)` evaluated `.catch` as
    // undefined and threw a TypeError → the EF 500'd AFTER the successful delete
    // AND the audit row never wrote (insert never ran). This path had NEVER
    // executed before the e8a1c3 auth fix (auth always 401'd). Use the supabase
    // pattern: await + check `error`, all inside a try/catch.
    try {
      const { error: auditErr } = await admin
        .from("account_deletion_log")
        .insert({
          deleted_user_id: userId,
          deleted_at: new Date().toISOString(),
          request_id: requestId,
          razorpay_cancel_status: razorpayStatus,
          storage_purge_status: purgeStats,
        });
      if (auditErr) throw auditErr;
    } catch (e: unknown) {
      // a2c8e6 (B-pass F1): console.ERROR, not warn — this row is the ONLY durable
      // out-of-band record of a FAILED Razorpay cancel. If the audit insert ALSO
      // fails (a correlated Supabase+Razorpay outage), emit a distinctive,
      // greppable last-resort line so ops can still find the active subscription
      // that needs MANUAL cancellation from the raw function logs (which survive
      // independently of the table row) — the user no longer has an account to
      // dispute ongoing charges.
      console.error(
        `[delete-account] request_id=${requestId} audit insert failed (non-fatal):`,
        e,
      );
      if (
        razorpayStatus.startsWith("cancel_failed") ||
        razorpayStatus === "lookup_failed"
      ) {
        console.error(
          `[delete-account] ORPHAN_BILLING request_id=${requestId} ` +
            `user=${userId} razorpay_cancel_status=${razorpayStatus} — audit ` +
            `row NOT persisted; subscription needs MANUAL cancellation.`,
        );
      }
    }

    console.log(
      `[delete-account] request_id=${requestId} erasure complete — razorpay=${razorpayStatus}` +
        ` storage=${JSON.stringify(purgeStats)}`,
    );
    await settled;

    return new Response(
      JSON.stringify({ success: true, request_id: requestId }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    // Outer catch — log full detail server-side, return sanitized 500 to client.
    console.error(
      `[delete-account] request_id=${requestId} unhandled exception:`,
      err,
    );
    await watch?.report("fault", err);
    return jsonError(500, "internal_error", requestId);
  }
});
