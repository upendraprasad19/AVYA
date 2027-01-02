/**
 * plateau-alert — the PRO plateau push (cron `30 13 * * *` UTC = 19:00 IST, job `proactive_plateau_alert`).
 *
 * OI-538 Landing 4d-iii (diagnose 4d3a1f): the push the app would make, once per lift per plateau (founder decision
 * 5), on the ONE server plateau (`_shared/plateau_scan.ts`, ruling (g)). The old score (`coach_memory.plateau_risk_score`,
 * gone since 4d-i) and the one-slot proactive dedup (`_shared/proactive_dedup.ts`) are not read: one `last_proactive_type`
 * slot judged against `coach_memory.updated_at` cannot say "this lift was told already, that one was not".
 *
 * Per run: the PRO users (`fetchProUserIdsOrThrow`, the one predicate; a failed read fails the run), sorted and rotated
 * by the IST day ordinal so a budget cut reaches a different tail each day; the library read once. Per chunk of users:
 * their `plateau_notices` rows and their notification preferences, one read each. Per user, in this order:
 *   1. the day stamp = the IST date of the newest `pushed_at` (rows read before any change);
 *   2. the scan (`unavailable` -> skip, nothing cleaned);
 *   3. cleanup (before the preference gate, so an opted-out user's rows still clear; never a row stamped today):
 *      a row goes when its lift has no entry in the window, or is evaluated and not flat (`flatRaw` false), or is not
 *      evaluated and last trained before the recency cut (a real break re-arms; a sparse trainer between sessions
 *      does not);
 *   4. preferences (a degraded read -> no push), then `plateau_alert`, then the day rule (one push per IST day);
 *   5. the first lift of the scan's `flat` list (the app's insight order) with no row;
 *   6. claim, then send: the claim is an insert that does nothing on the primary key, and only a returned row may push
 *      (two overlapping runs cannot both push a lift); a push that fails or throws releases the claim.
 * The body is the app's own notice text (`plateauNoticeText`), title "Plateau check", tap target `/ai_coach`.
 * `{"dry_run": true}` writes nothing (no cleanup, no claim, no push) and reports the counts.
 */

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.39.3";
import { isAuthorizedCronCall } from "../_shared/cron_auth.ts";
import { logCronStart, logCronEnd as logCronEndReal } from "../_shared/cron_telemetry.ts";
import { readCronRunBody } from "../_shared/cron_run_body.ts";
import { istDateStr } from "../_shared/ist_date.ts";
import { fetchAllByIds } from "../_shared/paged_fetch.ts";
import { fetchProUserIdsOrThrow } from "../_shared/subscription.ts";
import {
  fetchNotificationPrefsDetailed,
  isNotificationEnabled,
  type PrefsLookup,
} from "../_shared/notification_prefs.ts";
import { type PushScreen, sendPushNotification } from "../_shared/send_notification.ts";
import {
  istDatePlus,
  type LibraryRow,
  loadActiveLibrary,
  loadPlateauScan,
  PLATEAU_RECENT_DAYS,
  type PlateauScanResult,
  plateauNoticeText,
} from "../_shared/plateau_scan.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export const PUSH_TITLE = "Plateau check";
export const PUSH_SCREEN = "/ai_coach";
/** Users per notices / preferences read. */
export const USER_CHUNK = 100;
/** Users scanned at once. */
export const USER_CONCURRENCY = 4;
/** Wall-clock budget for the per-user work; users not reached are counted, nothing done for them. */
export const RUN_BUDGET_MS = 45_000;

// deno-lint-ignore no-explicit-any
type Db = any;

interface NoticeRow {
  user_id: string;
  lift_key: string;
  pushed_at: string;
}

/**
 * Seams (as `streak-guardian`): auth and `logCronStart` stay direct calls (the adoption pins read their literals);
 * `logCronEnd` is bound `deps.logCronEnd ?? logCronEndReal`.
 */
export interface PlateauAlertDeps {
  createAdmin: () => Db;
  fetchPrefs: (db: Db, userIds: string[]) => Promise<PrefsLookup>;
  sendPush: (p: { userId: string; title: string; message: string; screen: PushScreen }) => Promise<boolean>;
  now: () => Date;
  loadLibrary: (db: Db) => Promise<LibraryRow[] | null>;
  scan: (db: Db, userId: string, today: string, library: LibraryRow[] | null) => Promise<PlateauScanResult>;
  logCronEnd?: typeof logCronEndReal;
  /** The budget's clock (milliseconds); absent = `Date.now`. */
  clockMs?: () => number;
  budgetMs?: number;
  /** Users per notices / preferences read; absent = `USER_CHUNK`. */
  chunkSize?: number;
}

/** Whole days since 1970-01-01 of an IST date key: the rotation's day ordinal. */
export function istDayOrdinal(today: string): number {
  return Math.floor(Date.parse(`${today}T00:00:00Z`) / 86_400_000);
}

/** The PRO ids in code-unit order, rotated to start at `ordinal mod n` (n = 0: empty). */
export function rotatedUsers(ids: Iterable<string>, today: string): string[] {
  const sorted = [...ids].sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
  const n = sorted.length;
  if (n === 0) return [];
  const offset = ((istDayOrdinal(today) % n) + n) % n;
  return [...sorted.slice(offset), ...sorted.slice(0, offset)];
}

/** The IST date key of a stored timestamp, or null when unreadable. */
export function istDateOfStamp(v: unknown): string | null {
  if (typeof v !== "string") return null;
  const ms = Date.parse(v);
  return Number.isFinite(ms) ? istDateStr(new Date(ms)) : null;
}

/**
 * Should this notice row go (step 3)? Never a row stamped today. Otherwise: no entry for its lift in the window, or
 * evaluated and not flat, or not evaluated and last trained before the recency cut.
 */
export function noticeClears(
  row: { lift_key: string; pushed_at: string },
  lifts: { name: string; evaluated: boolean; flatRaw: boolean; lastDate: string }[],
  today: string,
): boolean {
  if (istDateOfStamp(row.pushed_at) === today) return false;
  const entry = lifts.find((l) => l.name === row.lift_key);
  if (!entry) return true;
  if (entry.evaluated) return !entry.flatRaw;
  return entry.lastDate < istDatePlus(today, -PLATEAU_RECENT_DAYS);
}

interface Counts {
  pro_users: number;
  reached: number;
  users_not_reached: number;
  notices_read_failed: number;
  prefs_degraded: number;
  scan_unavailable: number;
  cleaned: number;
  cleanup_failed: number;
  opted_out: number;
  day_rule: number;
  no_new_lift: number;
  claim_failed: number;
  claim_lost: number;
  sent: number;
  push_failed: number;
  claim_release_failed: number;
  user_failed: number;
  would_send: number;
  would_clean: number;
}

function zeroCounts(): Counts {
  return {
    pro_users: 0, reached: 0, users_not_reached: 0, notices_read_failed: 0, prefs_degraded: 0, scan_unavailable: 0,
    cleaned: 0, cleanup_failed: 0, opted_out: 0, day_rule: 0, no_new_lift: 0, claim_failed: 0, claim_lost: 0, sent: 0,
    push_failed: 0, claim_release_failed: 0, user_failed: 0, would_send: 0, would_clean: 0,
  };
}

/** Deletes ONE notice row by its key (never an `in.(...)` list: a lift name can hold `,` `(` `)` `"`). */
async function deleteNotice(db: Db, userId: string, liftKey: string): Promise<boolean> {
  try {
    const { error } = await db.from("plateau_notices").delete().eq("user_id", userId).eq("lift_key", liftKey);
    return !error;
  } catch {
    return false;
  }
}

// Audit C-4 (2026-05-11, closes-diagnose 7ad0c4): the cron auth gate.
export const handler = async (
  req: Request,
  deps: PlateauAlertDeps = realDeps(),
): Promise<Response> => {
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

  const logId = await logCronStart("plateau-alert");
  const logCronEnd = deps.logCronEnd ?? logCronEndReal;
  const body = await readCronRunBody(req);
  if (!body.ok) {
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[plateau-alert] request_id=${requestId} bad_request_body keys=${body.keys}`);
    await logCronEnd(logId, "failed", { httpStatus: 400, requestId, errorSummary: `bad_request_body keys=${body.keys}` });
    return new Response(
      JSON.stringify({ error: "bad_request", request_id: requestId }),
      { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
  const dryRun = body.dryRun;

  try {
    const db = deps.createAdmin();
    const today = istDateStr(deps.now());
    const clockMs = deps.clockMs ?? (() => Date.now());
    const deadline = clockMs() + (deps.budgetMs ?? RUN_BUDGET_MS);
    const chunkSize = deps.chunkSize ?? USER_CHUNK;
    const c = zeroCounts();

    const users = rotatedUsers(await fetchProUserIdsOrThrow(db), today);
    c.pro_users = users.length;
    const library = users.length > 0 ? await deps.loadLibrary(db) : null;
    const libraryFailed = users.length > 0 && library === null;
    if (libraryFailed) console.error(`[plateau-alert] library read failed; every user is scan_unavailable`);

    const oneUser = async (userId: string, rows: NoticeRow[], prefs: PrefsLookup) => {
      // 1. The day stamp, from the rows as read (before any cleanup or claim).
      const stamps = rows.map((r) => istDateOfStamp(r.pushed_at)).filter((d): d is string => d !== null).sort();
      const dayStamp = stamps.length > 0 ? stamps[stamps.length - 1] : null;
      // 2. The scan.
      const scan = await deps.scan(db, userId, today, library);
      if (scan.status !== "ok") {
        c.scan_unavailable++;
        return;
      }
      // 3. Cleanup. A cleared lift is never in `flat` (no entry, not flat, or stale), so `held` keeps every row read.
      const held = new Set(rows.map((r) => r.lift_key));
      for (const row of rows) {
        if (!noticeClears(row, scan.lifts, today)) continue;
        if (dryRun) {
          c.would_clean++;
          continue;
        }
        if (await deleteNotice(db, userId, row.lift_key)) {
          c.cleaned++;
        } else {
          c.cleanup_failed++; // the lift stays silent: the quiet direction
        }
      }
      // 4. Preferences, the switch, the day rule.
      if (prefs.degraded) return; // counted once per chunk
      if (!isNotificationEnabled(prefs.prefs, userId, "plateau_alert")) {
        c.opted_out++;
        return;
      }
      if (dayStamp === today) {
        c.day_rule++;
        return;
      }
      // 5. The pick: the app's insight order, the first lift not yet told.
      const pick = scan.flat.find((l) => !held.has(l.name));
      if (!pick) {
        c.no_new_lift++;
        return;
      }
      if (dryRun) {
        c.would_send++;
        return;
      }
      // 6. Claim, then send.
      let claimed: unknown[] | null = null;
      try {
        const { data, error } = await db.from("plateau_notices")
          .upsert({ user_id: userId, lift_key: pick.name }, { onConflict: "user_id,lift_key", ignoreDuplicates: true })
          .select("lift_key");
        if (error) {
          c.claim_failed++;
          return;
        }
        claimed = Array.isArray(data) ? data : [];
      } catch {
        c.claim_failed++;
        return;
      }
      if (claimed.length === 0) {
        c.claim_lost++; // another run holds this lift: this user's turn ends here
        return;
      }
      let ok = false;
      try {
        ok = await deps.sendPush({ userId, title: PUSH_TITLE, message: plateauNoticeText(pick), screen: PUSH_SCREEN });
      } catch {
        ok = false;
      }
      if (ok) {
        c.sent++;
        return;
      }
      c.push_failed++;
      if (!await deleteNotice(db, userId, pick.name)) c.claim_release_failed++;
    };

    let reachedAll = true;
    for (let i = 0; i < users.length; i += chunkSize) {
      if (clockMs() > deadline) {
        reachedAll = false;
        c.users_not_reached += users.length - i;
        break;
      }
      const chunk = users.slice(i, i + chunkSize);
      let rows: NoticeRow[];
      try {
        rows = await fetchAllByIds<NoticeRow>(
          (ids) => db.from("plateau_notices").select("user_id, lift_key, pushed_at").in("user_id", ids),
          chunk,
          { orderBy: [{ column: "user_id" }, { column: "lift_key" }], label: "plateau-alert notices" },
        );
      } catch {
        c.notices_read_failed += chunk.length;
        c.reached += chunk.length;
        continue;
      }
      let prefs: PrefsLookup;
      try {
        prefs = await deps.fetchPrefs(db, chunk);
      } catch {
        prefs = { prefs: new Map(), degraded: true };
      }
      if (prefs.degraded) c.prefs_degraded += chunk.length;
      const byUser = new Map<string, NoticeRow[]>();
      for (const r of rows) {
        const list = byUser.get(r.user_id) ?? [];
        list.push(r);
        byUser.set(r.user_id, list);
      }
      let next = 0;
      const worker = async () => {
        while (next < chunk.length) {
          const userId = chunk[next++];
          if (clockMs() > deadline) {
            c.users_not_reached++;
            reachedAll = false;
            continue;
          }
          c.reached++;
          try {
            await oneUser(userId, byUser.get(userId) ?? [], prefs);
          } catch (e) {
            c.user_failed++;
            console.error(`[plateau-alert] user turn threw: ${e instanceof Error ? e.name : "unknown"}`);
          }
        }
      };
      await Promise.all(Array.from({ length: Math.min(USER_CONCURRENCY, chunk.length) }, worker));
    }

    // A lost whole read fails the run (it pages, migration 139); a dry run stays `success` (as streak-guardian). A
    // failed library read makes every reached user `scan_unavailable`, so the first term covers it. No reached user got
    // a scan result (each unavailable or its turn threw, in any mix) is a lost whole read too (B-pass seat C).
    const wouldFail = (c.reached > 0 && c.scan_unavailable + c.user_failed === c.reached) ||
      c.prefs_degraded > 0 ||
      c.notices_read_failed > 0 ||
      (c.pro_users > 0 && c.reached === 0);
    const runStatus = !dryRun && wouldFail ? "failed" : "success";
    const parts = Object.entries(c).filter(([, v]) => v !== 0).map(([k, v]) => `${k}=${v}`);
    const summary = [
      ...(dryRun ? ["dry_run"] : []),
      ...(libraryFailed ? ["library_read_failed"] : []),
      ...(dryRun && wouldFail ? ["would_fail"] : []),
      parts.join(" "),
    ].filter((s) => s !== "").join("; ").slice(0, 1000);
    console.log(`[plateau-alert] ${summary || "nothing to do"} reached_all=${reachedAll}`);
    await logCronEnd(logId, runStatus, { httpStatus: 200, ...(summary ? { errorSummary: summary } : {}) });
    return new Response(
      JSON.stringify({
        status: "success",
        ...c,
        ...(libraryFailed ? { library_read_failed: true } : {}),
        ...(dryRun ? { dry_run: true, would_status: wouldFail ? "failed" : "success" } : {}),
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    const requestId = crypto.randomUUID().split("-")[0];
    console.error(`[plateau-alert] request_id=${requestId}`, err);
    await logCronEnd(logId, "failed", { httpStatus: 500, requestId, errorSummary: "internal error" });
    return new Response(
      JSON.stringify({ error: "Internal server error", request_id: requestId }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  }
};

/** The production wiring. */
export function realDeps(): PlateauAlertDeps {
  return {
    createAdmin: () => createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!),
    fetchPrefs: fetchNotificationPrefsDetailed,
    sendPush: sendPushNotification,
    now: () => new Date(),
    loadLibrary: loadActiveLibrary,
    scan: (db, userId, today, library) => loadPlateauScan(db, userId, today, library),
  };
}

if (import.meta.main) {
  // Wrapped, not `serve(handler)`: serve's Handler passes `(req, connInfo)` and handler's second parameter is deps.
  serve((req) => handler(req));
}
