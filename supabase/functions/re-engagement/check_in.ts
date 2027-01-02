/**
 * Whom the noon check-in goes to, and the run itself (plan docs/plans/2026-12-30-welcome-back.md, section 5). No
 * handler here, so a test imports it without binding a port.
 */
import { fetchAllByIds, fetchAllPages } from "../_shared/paged_fetch.ts";
import { addDaysToKey } from "../_shared/schedule_rows.ts";
import { istDateStr, istDayStartIso } from "../_shared/ist_date.ts";
import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";
import { fetchNotificationPrefs, isNotificationEnabled } from "../_shared/notification_prefs.ts";
import { fetchSickToday } from "../_shared/sick_today.ts";
import type { PushNotificationParams } from "../_shared/send_notification.ts";
import { buildReengagementMessage } from "./message.ts";

/** Days since somebody last had the app open on which they hear from us; after the last, no more. */
export const CHECK_IN_DAYS = [3, 7, 14] as const;

export interface CheckInCounts {
  day_3: number;
  day_7: number;
  day_14: number;
  sent: number;
  prefs_off: number;
  sick: number;
  errors: number;
}

export interface CheckInDeps {
  send: (push: PushNotificationParams) => Promise<boolean>;
  markSent: (userId: string) => Promise<void>;
}

/** The instants an IST day starts and ends at, in UTC: a `+` in a filter reaches PostgREST unencoded. */
function istDay(key: string): { from: string; to: string } {
  const at = (k: string) => new Date(`${k}T00:00:00+05:30`).toISOString();
  return { from: at(key), to: at(addDaysToKey(key, 1)) };
}

/**
 * True when another run of today began before this one ([ownId], null when our row could not be written) and did not
 * fail: nobody is asked twice, whatever else wrote to `coach_memory` (OI-792). A failed question does not stop the run.
 */
// deno-lint-ignore no-explicit-any
export async function ranBefore(supabase: any, ownId: number | null, now: Date): Promise<boolean> {
  try {
    const { data, error } = await supabase
      .from("cron_call_log")
      .select("id")
      .eq("function_name", "re-engagement")
      .in("status", ["started", "success"])
      .gte("started_at", new Date(istDayStartIso(now)).toISOString())
      .lt("id", ownId ?? Number.MAX_SAFE_INTEGER)
      .limit(1);
    if (error) throw error;
    return (data ?? []).length > 0;
  } catch (e) {
    console.warn(`[re-engagement] today's runs not read: ${(e as { message?: string } | null)?.message ?? "unknown"}`);
    return false;
  }
}

/** One check-in to everybody whose last day in the app was 3, 7 or 14 IST days ago. Throws when a read fails. */
export async function runCheckIn(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  deps: CheckInDeps,
  opts: { now: Date; dryRun: boolean },
): Promise<CheckInCounts> {
  const today = istDateStr(opts.now);
  const counts: CheckInCounts = { day_3: 0, day_7: 0, day_14: 0, sent: 0, prefs_off: 0, sick: 0, errors: 0 };
  const names = new Map<string, string | null>();
  for (const days of CHECK_IN_DAYS) {
    const { from, to } = istDay(addDaysToKey(today, -days));
    const rows = await fetchAllPages<{ id: string; full_name: string | null }>(
      () =>
        supabase
          .from("users")
          .select("id, full_name")
          .gte("last_active_at", from)
          .lt("last_active_at", to)
          .or("is_deleted.is.null,is_deleted.eq.false"),
      { orderBy: "id", label: `re-engagement day ${days}` },
    );
    counts[`day_${days}`] = rows.length;
    for (const r of rows) names.set(r.id, r.full_name);
  }
  const userIds = [...names.keys()];
  if (userIds.length === 0) return counts;

  const memory = new Map(
    (await fetchAllByIds<{ user_id: string; preferred_name: string | null; private_mode: boolean | null }>(
      (chunk) => supabase.from("coach_memory").select("user_id, preferred_name, private_mode").in("user_id", chunk),
      userIds,
      { orderBy: "user_id", label: "re-engagement memory" },
    )).map((m) => [m.user_id, m]),
  );
  // Latest first, never today's row: these people have not opened the app for days.
  const notifPrefs = await fetchNotificationPrefs(supabase, userIds);
  // First month 3b: "my reminders stop" while somebody is sick.
  const sickToday = await fetchSickToday(supabase, userIds, today);

  for (const userId of userIds) {
    if (!isNotificationEnabled(notifPrefs, userId, "re_engagement")) {
      counts.prefs_off++;
      continue;
    }
    if (sickToday.has(userId)) {
      counts.sick++;
      continue;
    }
    // The name the person gave the coach, none in private mode; the account's when the coach has no row yet.
    const m = memory.get(userId);
    const name = m ? (m.private_mode === true ? null : m.preferred_name) : names.get(userId);
    const first = name?.trim().split(/\s+/)[0];
    try {
      const ok = opts.dryRun || await deps.send({
        userId,
        title: "Just checking in",
        message: buildReengagementMessage(first ? sanitizeIdentifier(first, { maxLen: 32 }) : null),
        screen: "/ai_coach",
      });
      if (!ok) {
        counts.errors++;
        continue;
      }
      counts.sent++;
      if (!opts.dryRun) await deps.markSent(userId);
    } catch (e) {
      console.warn(`[re-engagement] send failed: ${e instanceof Error ? e.name : "unknown"}`);
      counts.errors++;
    }
  }
  return counts;
}
