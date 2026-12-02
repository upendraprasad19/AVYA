/**
 * The app's rank completion rule, ported for the server (OI-538 Landing 4c, plan docs/plans/2026-12-01-coach-parity-l4.md
 * 4c "schedule_completion.ts"): `WorkoutRepository.completionRateOverWindow`
 * (lib/features/train/repositories/workout_repository.dart:643-691) with its box-wide bounds `_scheduleRowBounds` (:612-633).
 *
 * Over the IST dates from `today - windowWeeks * 7` through today (29 dates for 4 weeks):
 *   - a day with a row: skipped when status is `rest`, `moved` or `dropped` or reason is `pre_onboarding`; otherwise
 *     scheduled, and completed when status is `completed` (the row's TYPE is not read: a `rest`-type row with status
 *     `planned` counts, unlike the adherence rule `classifyScheduleDay`, 4e-ii's);
 *   - a blank day: counted as scheduled and missed only with the lapse-gap policy on, on or after the user's FIRST row
 *     date, strictly before the LAST row date (future rows included) and strictly before today;
 *   - nothing scheduled = 0.
 * The rows are `loadScheduleDays` (migration 196) and the bounds `public.schedule_day_bounds` (migration 195): both
 * read only the weeks the user's manifest lists, the set the app restores, with the same two stored-size bounds. The
 * bounds call also REPORTS what those bounds skipped for a user (a listed week row over 256 KB, a manifest over 64 KB);
 * such a user's rows are short too, so the user is unreadable (`failedUsers`), never counted from a partial box: for
 * a count a silent skip is not quieter. The bounds are read for that report even with the lapse-gap policy off.
 *
 * Stated divergences: an impossible key (`schedule_2026-02-30`) never reaches the server (the SQL skips it), while the
 * app's bounds would roll it over; rows of unlisted weeks still on a phone (OI-252 ghost days) count there, not here.
 * The app's bounds read EVERY `schedule_YYYY-MM-DD` key its restore merged (`sync_sched_weeks.dart` adds a listed row's
 * whole `days` map), whatever the value and whichever week row held it; the SQL reads only a JSON object under one of
 * the row's own seven keys. The app's writer never stores either other shape (B-pass seat A F8). A manifest listing more
 * than 260 entries is reported like an oversized one, so that user is unreadable here (the app would count them).
 * The app reads its lapse-gap switch from Hive (`disable_lapse_gap_policy`, default ON); the caller passes `lapseGap`
 * (rank_engine keeps its env switch `DISABLE_LAPSE_GAP_POLICY`).
 *
 * Fixture shared with the Dart test: `_shared/testdata/completion_fixture.json`.
 */
import { addDaysToKey, loadScheduleDays, SCHEDULE_ROWS_MAX_USERS, type ScheduleDayRow } from "./schedule_rows.ts";

export interface ScheduleBounds {
  first: string;
  last: string;
}

/** One user's answer from `schedule_day_bounds`: the bounds (null when no day counts) and what was skipped. */
export interface UserBounds {
  bounds: ScheduleBounds | null;
  /** A listed week row or the manifest was over its size bound: the user's box was not read in full. */
  skipped: boolean;
}

/** Statuses the app skips on both sides of the rate (`WorkoutScheduleReadService.invisibleScheduleStatuses` + `rest`). */
const SKIPPED_STATUSES: ReadonlySet<string> = new Set(["rest", "moved", "dropped"]);

/** Pure port of `completionRateOverWindow`. `rows`: IST date key -> row for the window (extra keys are ignored). */
export function completionRateOverWindow(
  rows: ReadonlyMap<string, ScheduleDayRow> | undefined,
  bounds: ScheduleBounds | null,
  todayIST: string,
  windowWeeks: number,
  lapseGap: boolean,
): number {
  if (!(windowWeeks > 0)) return 0;
  const start = addDaysToKey(todayIST, -windowWeeks * 7);
  const first = lapseGap ? bounds?.first ?? null : null;
  const last = lapseGap ? bounds?.last ?? null : null;
  let scheduled = 0;
  let completed = 0;
  for (let d = start; d <= todayIST; d = addDaysToKey(d, 1)) {
    const row = rows?.get(d);
    if (!row) {
      if (first !== null && last !== null && d >= first && d < last && d < todayIST) scheduled++;
      continue;
    }
    if (row.status !== null && SKIPPED_STATUSES.has(row.status)) continue;
    if (row.reason === "pre_onboarding") continue;
    scheduled++;
    if (row.status === "completed") completed++;
  }
  return scheduled === 0 ? 0 : completed / scheduled;
}

export interface CompletionRates {
  /** user id -> rate in [0, 1]; users whose read failed are absent (see `failedUsers`). */
  rates: Map<string, number>;
  /** Users whose rows or bounds could not be read (or were not reached before the deadline). The CALLER owns the
   * direction. */
  failedUsers: Set<string>;
  /** The deadline stopped the read before every chunk was started; the users of the chunks not started are failed. */
  deadlineHit: boolean;
}

export interface CompletionReadOptions {
  /** Wall-clock ms (by `now`) after which no NEW chunk is started (hermes 4c HA F2). Absent = no deadline. */
  deadlineMs?: number;
  now?: () => number;
}

/** Chunks read at once (hermes 4c HA F2: 50 000 users are 500 chunks; one at a time took minutes). */
export const COMPLETION_CHUNK_CONCURRENCY = 4;

const DAY = /^\d{4}-\d{2}-\d{2}/;

/**
 * Reads rows and bounds per chunk of at most 100 users, at most `COMPLETION_CHUNK_CONCURRENCY` chunks at once, so a
 * failed chunk leaves exactly its own users failed, and returns each user's rate over the window ending `todayIST`.
 * A chunk whose BOUNDS call failed is retried one user at a time (hermes 4c HA F1: one account whose stored rows make
 * the call fail or time out must not fail the other 99), and only the users still failing are failed. Never throws.
 */
export async function loadCompletionRates(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userIds: string[],
  todayIST: string,
  windowWeeks: number,
  lapseGap: boolean,
  opts: CompletionReadOptions = {},
): Promise<CompletionRates> {
  const rates = new Map<string, number>();
  const failedUsers = new Set<string>();
  const now = opts.now ?? Date.now;
  let deadlineHit = false;
  const ids = [...new Set(userIds.filter((u) => typeof u === "string" && u.length > 0))];
  const from = addDaysToKey(todayIST, -Math.max(0, windowWeeks) * 7);
  const chunks: string[][] = [];
  for (let i = 0; i < ids.length; i += SCHEDULE_ROWS_MAX_USERS) chunks.push(ids.slice(i, i + SCHEDULE_ROWS_MAX_USERS));

  const readChunk = async (chunk: string[]): Promise<void> => {
    const rows = await loadScheduleDays(supabase, chunk, from, todayIST);
    if (rows.failed) {
      for (const u of chunk) failedUsers.add(u);
      return;
    }
    let bounds = await loadBounds(supabase, chunk);
    if (bounds === null) {
      // Isolate: one call per user; a user whose own call fails is failed, the others are read.
      bounds = new Map();
      for (const u of chunk) {
        const one = await loadBounds(supabase, [u]);
        if (one === null) failedUsers.add(u);
        else for (const [k, v] of one) bounds.set(k, v);
      }
    }
    for (const u of chunk) {
      if (failedUsers.has(u)) continue;
      const b = bounds.get(u);
      if (b?.skipped) {
        failedUsers.add(u);
        continue;
      }
      rates.set(u, completionRateOverWindow(rows.days.get(u), b?.bounds ?? null, todayIST, windowWeeks, lapseGap));
    }
  };

  let next = 0;
  const worker = async (): Promise<void> => {
    while (next < chunks.length) {
      const chunk = chunks[next++];
      if (opts.deadlineMs !== undefined && now() >= opts.deadlineMs) {
        deadlineHit = true;
        for (const u of chunk) failedUsers.add(u);
        continue;
      }
      try {
        await readChunk(chunk);
      } catch (e) {
        console.error(`[schedule-completion] chunk read threw: ${e instanceof Error ? e.name : "unknown"}`);
        for (const u of chunk) {
          failedUsers.add(u);
          rates.delete(u);
        }
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(COMPLETION_CHUNK_CONCURRENCY, chunks.length) }, worker));
  return { rates, failedUsers, deadlineHit };
}

/**
 * `public.schedule_day_bounds` for at most 100 users; `null` on any error or a malformed answer. A user absent from the
 * answer has no plan row (nothing listed: no bounds, nothing skipped).
 */
export async function loadBounds(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  chunk: string[],
): Promise<Map<string, UserBounds> | null> {
  try {
    // One row per asked user at most (the SQL caps a call at 100 users): the literal limit states that bound.
    const { data, error } = await supabase.rpc("schedule_day_bounds", { p_user_ids: chunk }).limit(100);
    if (error || !Array.isArray(data) || data.length > chunk.length) return null;
    const out = new Map<string, UserBounds>();
    const asked = new Set(chunk);
    for (const r of data as Array<Record<string, unknown>>) {
      if (r === null || typeof r !== "object") return null;
      const { user_id: uid, first_day: f, last_day: l, skipped_weeks: n, manifest_skipped: m } = r;
      if (typeof uid !== "string" || typeof n !== "number" || !Number.isInteger(n) || n < 0 || typeof m !== "boolean") {
        return null;
      }
      // A user not asked for, or a user twice, is a malformed answer (fail closed; B-pass seat A F7).
      if (!asked.has(uid) || out.has(uid)) return null;
      let bounds: ScheduleBounds | null = null;
      if (f !== null || l !== null) {
        if (typeof f !== "string" || typeof l !== "string" || !DAY.test(f) || !DAY.test(l)) return null;
        bounds = { first: f.slice(0, 10), last: l.slice(0, 10) };
      }
      out.set(uid, { bounds, skipped: n > 0 || m });
    }
    return out;
  } catch (e) {
    console.error(`[schedule-completion] bounds read threw: ${e instanceof Error ? e.name : "unknown"}`);
    return null;
  }
}
