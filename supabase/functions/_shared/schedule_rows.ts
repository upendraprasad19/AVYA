/**
 * The app's schedule as the server jobs read it (OI-538 Landing 4a, plan docs/plans/2026-12-01-coach-parity-l4.md).
 *
 * One reader for every server job that needs schedule days: `public.schedule_day_rows` (migration 194) returns the
 * `schedule_<date>` rows of the week rows the user's `user_workout_plan.weeks` manifest lists (the rule every client
 * reader and `partial_day_loader.ts` apply), as `{type, status, completed_at, reason, workout_name}` per IST day,
 * without the exercise arrays. Never `scheduled_workouts`: that table is a push-only copy with no cloud delete, so a
 * regenerated plan's old rows stay there as `planned`.
 *
 * The SQL function takes at most 100 users and 70 IST days per call and returns pages of at most 1000 rows; this
 * loader chunks users, slices the span and pages with `p_offset` / `p_limit` until a short page. Any error (a returned
 * one, a throw, a non-array page) makes the whole result `failed`: the caller owns the failure direction (the 8 pm
 * and 9 pm pushes send nobody).
 */

/** One schedule day as the server sees it: the row's own values, absent keys as `null`. */
export interface ScheduleDayRow {
  type: string | null;
  status: string | null;
  completed_at: string | null;
  reason: string | null;
  workout_name: string | null;
}

export interface ScheduleDays {
  /** user id -> IST date key -> row. A user with no listed row in the span is absent. */
  days: Map<string, Map<string, ScheduleDayRow>>;
  failed: boolean;
}

export const SCHEDULE_ROWS_MAX_USERS = 100;
export const SCHEDULE_ROWS_MAX_SPAN_DAYS = 70;
export const SCHEDULE_ROWS_PAGE = 1000;

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

/** `key` plus `n` days, both `YYYY-MM-DD` (calendar arithmetic in UTC, no time zone involved). */
export function addDaysToKey(key: string, n: number): string {
  const d = new Date(`${key}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  const y = String(d.getUTCFullYear()).padStart(4, "0");
  const m = String(d.getUTCMonth() + 1).padStart(2, "0");
  const day = String(d.getUTCDate()).padStart(2, "0");
  return `${y}-${m}-${day}`;
}

/** Inclusive `[from, to]` sliced into spans of at most `max` days. Empty when `to < from` or a key is malformed. */
export function sliceSpan(from: string, to: string, max = SCHEDULE_ROWS_MAX_SPAN_DAYS): Array<[string, string]> {
  if (!DATE_KEY.test(from) || !DATE_KEY.test(to) || to < from) return [];
  const out: Array<[string, string]> = [];
  let start = from;
  while (start <= to) {
    const cap = addDaysToKey(start, max - 1);
    const end = cap < to ? cap : to;
    out.push([start, end]);
    start = addDaysToKey(end, 1);
  }
  return out;
}

function text(v: unknown): string | null {
  return typeof v === "string" ? v : null;
}

/**
 * Reads every listed schedule day of `userIds` in the IST span `[fromIST, toIST]`.
 */
export async function loadScheduleDays(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  fromIST: string,
  toIST: string,
): Promise<ScheduleDays> {
  const days = new Map<string, Map<string, ScheduleDayRow>>();
  const ids = [...new Set(userIds.filter((u) => typeof u === "string" && u.length > 0))];
  const spans = sliceSpan(fromIST, toIST);
  if (ids.length === 0 || spans.length === 0) return { days, failed: false };

  try {
    for (let i = 0; i < ids.length; i += SCHEDULE_ROWS_MAX_USERS) {
      const chunk = ids.slice(i, i + SCHEDULE_ROWS_MAX_USERS);
      for (const [from, to] of spans) {
        let offset = 0;
        while (true) {
          const { data, error } = await supabase.rpc("schedule_day_rows", {
            p_user_ids: chunk,
            p_from: from,
            p_to: to,
            p_offset: offset,
            p_limit: SCHEDULE_ROWS_PAGE,
          });
          if (error || !Array.isArray(data)) return { days: new Map(), failed: true };
          for (const r of data as Array<Record<string, unknown>>) {
            const uid = r.user_id;
            const day = r.day;
            if (typeof uid !== "string" || typeof day !== "string") continue;
            let byDay = days.get(uid);
            if (!byDay) {
              byDay = new Map();
              days.set(uid, byDay);
            }
            byDay.set(day.slice(0, 10), {
              type: text(r.type),
              status: text(r.status),
              completed_at: text(r.completed_at),
              reason: text(r.reason),
              workout_name: text(r.workout_name),
            });
          }
          if (data.length < SCHEDULE_ROWS_PAGE) break;
          offset += SCHEDULE_ROWS_PAGE;
        }
      }
    }
  } catch (e) {
    console.error(`[schedule-rows] read threw: ${e instanceof Error ? e.name : "unknown"}`);
    return { days: new Map(), failed: true };
  }
  return { days, failed: false };
}
