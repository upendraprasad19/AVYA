// i-see-you-callout/pr_moment.ts — OI-538 Landing 4e-i-a (diagnose 4e1a7c), B-pass seat B findings 2, 3 and 6.
//
// The "PR after bad sleep" callout, decided in one place: the recent PRs (newest first, `recentLivePrs`) are walked in
// order, and the moment is the FIRST one whose night before was under 6 hours of logged sleep AND whose value the app's
// rule can state (`_shared/pr_value.ts`). The sleep check is the cheap read, so it runs first and a PR on a good night
// never costs a history load. The sleep date, the exercise name and the value text all come from that ONE row. None ->
// null (no moment, never a weight guessed from the row). One load per distinct exercise and one sleep read per night;
// a failed load logs its label (never a message) and skips that exercise.

import { resolveDay } from "../_shared/exercise_day.ts";
import { istDateStr } from "../_shared/ist_date.ts";
import { istDatePlus } from "../_shared/plateau_scan.ts";
import { type ExerciseValues, prNameKey, prReadLabelOf } from "../_shared/pr_value.ts";

export interface RecentPrRow {
  user_id?: string | null;
  exercise_id?: string | null;
  exercise_name?: string | null;
  workout_log_id?: string | null;
  completed_at?: string | null;
}

export type PrLoader = (userId: string, exerciseId: string) => Promise<ExerciseValues>;
/** The hours of sleep logged for an IST date, null when none (or unreadable). */
export type SleepHoursOn = (date: string) => Promise<number | null>;

export const BAD_SLEEP_HOURS = 6;

/**
 * The night before the PR: the IST date of `completed_at`, minus one day (the sleep log of the night of day - 1).
 * Null for an unreadable instant (it used to throw a RangeError out of `toISOString`).
 */
export function sleepNightOf(completedAt: string | null | undefined): string | null {
  const t = Date.parse(String(completedAt ?? ""));
  if (Number.isNaN(t)) return null;
  return istDatePlus(istDateStr(new Date(t)), -1);
}

export interface PrMoment<T> {
  row: T;
  /** The PR's value as the app states it ("82.5 kg", "20 reps", "1m 30s", "5.0 km"). */
  text: string;
  hours: number;
  message: string;
}

export function prMomentMessage(hours: number, exName: string, liftText: string): string {
  return `${hours.toFixed(1)}h of sleep last night and you still hit a PR on ${exName}: ${liftText}. Dum hai, Sailor. Carry on.`;
}

/** The first recent PR after a bad night whose value can be stated; null when none. */
export async function prAfterBadSleep<T extends RecentPrRow>(
  userId: string,
  prs: readonly T[],
  dayMap: Map<string, string>,
  load: PrLoader,
  sleepHoursOn: SleepHoursOn,
): Promise<PrMoment<T> | null> {
  const nights = new Map<string, number | null>();
  const loaded = new Map<string, ExerciseValues | null>();
  for (const row of prs) {
    const night = sleepNightOf(row.completed_at);
    if (night === null) continue;
    if (!nights.has(night)) nights.set(night, await sleepHoursOn(night));
    const hours = nights.get(night) ?? null;
    if (hours === null || !Number.isFinite(hours) || hours >= BAD_SLEEP_HOURS) continue;

    const exerciseId = row.exercise_id ?? row.exercise_name ?? "";
    const key = prNameKey(exerciseId);
    if (key === "") continue;
    if (!loaded.has(key)) {
      try {
        loaded.set(key, await load(userId, exerciseId));
      } catch (e) {
        console.warn(`[i-see-you] pr value load failed: ${prReadLabelOf(e)}`);
        loaded.set(key, null);
      }
    }
    const values = loaded.get(key);
    if (!values || !values.valuesAvailable) continue;
    const day = resolveDay(row, dayMap);
    const nameKey = prNameKey(row.exercise_name ?? row.exercise_id);
    const log = values.logs.find((l) => l.day === day && l.nameKey === nameKey);
    if (!log?.text) continue;
    const exName = row.exercise_name ?? row.exercise_id ?? "that lift";
    return { row, text: log.text, hours, message: prMomentMessage(hours, exName, log.text) };
  }
  return null;
}
