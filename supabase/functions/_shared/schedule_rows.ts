/**
 * The app's schedule as the server jobs read it (OI-538 Landing 4a, plan docs/plans/2026-12-01-coach-parity-l4.md).
 *
 * One reader for every server job that needs schedule days: `public.schedule_day_rows` (migration 196, which
 * re-created migration 194's function with a direct key lookup, two size bounds and `template_id`) returns the
 * `schedule_<date>` rows of the week rows the user's `user_workout_plan.weeks` manifest lists (the rule every client
 * reader and `partial_day_loader.ts` apply), as `{type, status, completed_at, reason, workout_name, template_id}` per
 * IST day, without the exercise arrays. Never `scheduled_workouts`: that table is a push-only copy with no cloud delete, so a
 * regenerated plan's old rows stay there as `planned`.
 *
 * The SQL function takes at most 100 users and 70 IST days per call and returns pages of at most 1000 rows; this
 * loader chunks users, slices the span and pages with `p_offset` / `p_limit`, advancing by the rows RECEIVED and
 * stopping only on an EMPTY page (a server cap below 1000 can neither skip nor end a read), under a hard call cap per
 * (chunk, slice) of ceil(users x days x 7 / 1000) + 1 (a day lies in at most 7 week rows), past which the read fails
 * (a response that ignores the offset cannot loop). At most 4 calls are in flight. Any error (a returned one, a
 * throw, a non-array page, the cap) makes the whole result `failed`, after ONE retry of the whole read about 2 s
 * later (the cron fires once a day); the caller owns the failure direction (the 8 pm and 9 pm pushes send nobody).
 * Only the RPC error's `code` is logged.
 */

/** One schedule day as the server sees it: the row's own values, absent keys as `null`. */
export interface ScheduleDayRow {
  type: string | null;
  status: string | null;
  completed_at: string | null;
  reason: string | null;
  workout_name: string | null;
  /** The app's `tmpl_<uuid>` key of a template day (verbatim), else null. */
  template_id: string | null;
}

export interface ScheduleDays {
  /** user id -> IST date key -> row. A user with no listed row in the span is absent. */
  days: Map<string, Map<string, ScheduleDayRow>>;
  failed: boolean;
}

export const SCHEDULE_ROWS_MAX_USERS = 100;
export const SCHEDULE_ROWS_MAX_SPAN_DAYS = 70;
export const SCHEDULE_ROWS_PAGE = 1000;
/** Calls in flight at once. */
export const SCHEDULE_ROWS_CONCURRENCY = 4;
/** The wait before the one retry of a failed read. */
export const SCHEDULE_ROWS_RETRY_MS = 2000;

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

/** The most calls one (chunk, slice) read may make: every row fits, plus the empty page that ends it. */
export function scheduleCallCap(users: number, from: string, to: string): number {
  const days = Math.round((Date.parse(`${to}T00:00:00Z`) - Date.parse(`${from}T00:00:00Z`)) / 86_400_000) + 1;
  return Math.ceil((Math.max(users, 1) * Math.max(days, 1) * 7) / SCHEDULE_ROWS_PAGE) + 1;
}

/** One read: these users over this IST span. */
export interface ScheduleRequest {
  userIds: string[];
  fromIST: string;
  toIST: string;
}

export interface ScheduleReadOptions {
  /** The wait before the one retry; default {@link SCHEDULE_ROWS_RETRY_MS}. */
  retryDelayMs?: number;
}

class ScheduleReadFailed extends Error {
  constructor(reason: string) {
    super(reason);
    this.name = "ScheduleReadFailed";
  }
}

async function readOnce(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  tasks: Array<{ chunk: string[]; from: string; to: string }>,
): Promise<Map<string, Map<string, ScheduleDayRow>>> {
  const days = new Map<string, Map<string, ScheduleDayRow>>();
  // Pages kept per task and applied in task order, so the result does not depend on which call finished first (two
  // overlapping listed weeks of one user and day always come from the same task, in the SQL's order).
  const pagesByTask: Array<Array<Array<Record<string, unknown>>>> = tasks.map(() => []);
  let next = 0;
  // A flag of its own (hermes delta seat C F5): a rejection carrying `null` must still fail the read.
  let failed = false;
  let failure: unknown = null;
  const worker = async () => {
    while (!failed && next < tasks.length) {
      const t = next++;
      const { chunk, from, to } = tasks[t];
      const cap = scheduleCallCap(chunk.length, from, to);
      let offset = 0;
      for (let call = 0;; call++) {
        if (call >= cap) throw new ScheduleReadFailed(`call cap ${cap} reached`);
        const { data, error } = await supabase.rpc("schedule_day_rows", {
          p_user_ids: chunk,
          p_from: from,
          p_to: to,
          p_offset: offset,
          p_limit: SCHEDULE_ROWS_PAGE,
        });
        if (error) {
          const code = typeof (error as { code?: unknown }).code === "string" ? (error as { code: string }).code : "none";
          throw new ScheduleReadFailed(`rpc error code=${code}`);
        }
        if (!Array.isArray(data)) throw new ScheduleReadFailed("page is not an array");
        if (data.length === 0) break;
        pagesByTask[t].push(data as Array<Record<string, unknown>>);
        offset += data.length;
      }
    }
  };
  const run = async () => {
    try {
      await worker();
    } catch (e) {
      if (!failed) {
        failed = true;
        failure = e;
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(SCHEDULE_ROWS_CONCURRENCY, tasks.length) }, run));
  if (failed) throw failure instanceof Error ? failure : new ScheduleReadFailed("a call failed with a non-error value");
  for (const data of pagesByTask.flat()) {
    for (const r of data) {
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
        template_id: text(r.template_id),
      });
    }
  }
  return days;
}

/**
 * Reads every listed schedule day of each request's users over its own IST span (a user in two requests is read
 * twice; the later page wins per day, the same row either way). All or nothing, retried once.
 */
export async function loadScheduleRequests(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  requests: ScheduleRequest[],
  opts: ScheduleReadOptions = {},
): Promise<ScheduleDays> {
  const tasks: Array<{ chunk: string[]; from: string; to: string }> = [];
  for (const req of requests) {
    const ids = [...new Set(req.userIds.filter((u) => typeof u === "string" && u.length > 0))];
    const spans = sliceSpan(req.fromIST, req.toIST);
    for (let i = 0; i < ids.length; i += SCHEDULE_ROWS_MAX_USERS) {
      const chunk = ids.slice(i, i + SCHEDULE_ROWS_MAX_USERS);
      for (const [from, to] of spans) tasks.push({ chunk, from, to });
    }
  }
  if (tasks.length === 0) return { days: new Map(), failed: false };
  const delay = opts.retryDelayMs ?? SCHEDULE_ROWS_RETRY_MS;
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      return { days: await readOnce(supabase, tasks), failed: false };
    } catch (e) {
      const why = e instanceof ScheduleReadFailed ? e.message : e instanceof Error ? e.name : "unknown";
      console.error(`[schedule-rows] read failed (attempt ${attempt + 1} of 2): ${why}`);
      if (attempt === 0 && delay > 0) await new Promise((r) => setTimeout(r, delay));
    }
  }
  return { days: new Map(), failed: true };
}

/**
 * Reads every listed schedule day of `userIds` in the IST span `[fromIST, toIST]`.
 */
export function loadScheduleDays(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  fromIST: string,
  toIST: string,
  opts: ScheduleReadOptions = {},
): Promise<ScheduleDays> {
  return loadScheduleRequests(supabase, [{ userIds, fromIST, toIST }], opts);
}
