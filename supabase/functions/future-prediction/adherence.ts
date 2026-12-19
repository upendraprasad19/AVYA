/**
 * future-prediction's 4-week adherence (OI-538 Landing 4b-i): the app's completion rule
 * (`WorkoutRepository.completionRateOverWindow(4)`) over the app's week rows, through `_shared/schedule_completion.ts`,
 * the rank cron's function. Its own module so a test imports it without index.ts's module-scope `serve()`.
 */
import { istDateStr } from "../_shared/ist_date.ts";
import { lapseGapPolicyOn } from "../_shared/rank_engine.ts";
import { completionRateOverWindow, loadCompletionInputs } from "../_shared/schedule_completion.ts";

/** Test seams for the adherence read: the IST date key of the run and the schedule read's retry delay. */
export interface AdherenceOptions {
  todayIST?: string;
  retryDelayMs?: number;
}

/**
 * The 4-week completion rate the app computes (`WorkoutRepository.completionRateOverWindow(4)`), or null when there
 * is no history (no row whose status is not `rest`) or the read failed: the caller then uses its flat fallback.
 */
export async function adherenceOverFourWeeks(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  userId: string,
  opts: AdherenceOptions = {},
): Promise<number | null> {
  const today = opts.todayIST ?? istDateStr();
  const readOpts = opts.retryDelayMs === undefined ? {} : { retryDelayMs: opts.retryDelayMs };
  const inp = await loadCompletionInputs(supabase, [userId], today, 4, readOpts);
  if (inp.failedUsers.has(userId) || !inp.bounds.has(userId)) return null;
  const rows = inp.rows.get(userId);
  const hasHistory = rows !== undefined && [...rows.values()].some((r) => r.status !== "rest");
  if (!hasHistory) return null;
  return completionRateOverWindow(rows, inp.bounds.get(userId) ?? null, today, 4, lapseGapPolicyOn());
}

