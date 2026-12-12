// OI-538 Landing 4b-ii-b (plan docs/plans/2026-12-01-coach-parity-l4.md "4b-ii-b"): the streak freshness read shared
// by the rank cron (`evaluate-rank-promotions` `freshStreaks`, a wrapper since 4b-ii-b) and the coach's
// getPromotionStatus. Moved verbatim from the cron (4b-i): the week rows of every candidate inside the 56-day clamp,
// then the cloud status of the last day only for users whose week row may lag on it (`lastDayIsStaleCopy`), then
// 4a's `streakIsCurrent`. Never louder than the app's walk.

import { addDaysToKey, loadScheduleRequests, SCHEDULE_ROWS_MAX_USERS } from "./schedule_rows.ts";
import { completedInCloud, loadDayVetoes } from "./schedule_vetoes.ts";
import { lastDayIsStaleCopy, STREAK_FRESH_MAX_SPAN_DAYS, streakIsCurrent } from "./streak_fresh.ts";

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

export type StreakFreshness = "fresh" | "stale" | "unknown";

/**
 * The normalised last-workout key a freshness read can use: `last` is the raw `user_progress.last_workout_date` value;
 * its first 10 characters when that is a date key inside [today - 56 days, today], else null (no read: stale).
 */
export function freshnessCandidate(entry: { last: unknown }, todayIST: string): string | null {
  const key = typeof entry.last === "string" ? entry.last.slice(0, 10) : "";
  if (!DATE_KEY.test(key)) return null;
  const floorKey = addDaysToKey(todayIST, -STREAK_FRESH_MAX_SPAN_DAYS);
  return key >= floorKey && key <= todayIST ? key : null;
}

/**
 * Freshness of each entry's stored streak. Each entry's `last` is the key `freshnessCandidate` returned (callers
 * filter with it; this module does not re-normalise). A schedule read failure makes every asked user `unknown`; a user
 * whose veto read failed is `unknown`. `retryDelayMs` goes to both reads (absent = their default).
 */
export async function loadStreakFreshness(
  // deno-lint-ignore no-explicit-any
  db: any,
  entries: Array<{ userId: string; streak: number; last: string }>,
  todayIST: string,
  opts: { label: string; retryDelayMs?: number },
): Promise<{
  states: Map<string, StreakFreshness>;
  asked: number;
  scheduleFailed: boolean;
  vetoAsked: number;
  vetoFailed: number;
}> {
  const states = new Map<string, StreakFreshness>();
  const readable = [...entries].sort((a, b) => (a.last < b.last ? -1 : a.last > b.last ? 1 : 0));
  const requests = [];
  for (let i = 0; i < readable.length; i += SCHEDULE_ROWS_MAX_USERS) {
    const chunk = readable.slice(i, i + SCHEDULE_ROWS_MAX_USERS);
    requests.push({ userIds: chunk.map((x) => x.userId), fromIST: chunk[0].last, toIST: todayIST });
  }
  const retry = opts.retryDelayMs === undefined ? {} : { retryDelayMs: opts.retryDelayMs };
  const schedule = requests.length === 0
    ? { days: new Map(), failed: false }
    : await loadScheduleRequests(db, requests, retry);
  if (schedule.failed) {
    for (const x of readable) states.set(x.userId, "unknown");
    return { states, asked: readable.length, scheduleFailed: true, vetoAsked: 0, vetoFailed: 0 };
  }
  const stale = readable.filter((x) => {
    const days = schedule.days.get(x.userId);
    return days !== undefined && lastDayIsStaleCopy(days.get(x.last));
  });
  const vetoes = await loadDayVetoes(
    db,
    stale.map((x) => ({ userId: x.userId, dates: [x.last] })),
    { label: opts.label, ...retry },
  );
  for (const x of readable) {
    if (vetoes.failedUsers.has(x.userId)) {
      states.set(x.userId, "unknown");
      continue;
    }
    const fresh = streakIsCurrent(x.last, todayIST, schedule.days.get(x.userId) ?? null, {
      lastDayCompletedInCloud: completedInCloud(vetoes, x.userId, x.last),
    });
    states.set(x.userId, fresh ? "fresh" : "stale");
  }
  return {
    states,
    asked: readable.length,
    scheduleFailed: false,
    vetoAsked: stale.length,
    vetoFailed: vetoes.failedUsers.size,
  };
}
