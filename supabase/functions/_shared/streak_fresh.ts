/**
 * Is the stored streak still the one the app would show today? (OI-538 Landing 4a, plan
 * docs/plans/2026-12-01-coach-parity-l4.md, defect A2.)
 *
 * The 8 pm `streak-guardian` push quotes `user_progress.current_streak_days`, which the app writes when a workout is
 * finished (`workout_completion_bookkeeping.dart`). Between that day (`last_workout_date`) and today the app's streak
 * walk (`WorkoutRepository._calculateStreak`, lib/features/train/repositories/workout_repository.dart:~500-575)
 * may have broken the chain, spent a freeze, or counted another completed day. This guard answers `true` only when
 * every day after the stored value was computed is one the walk skips with no decision, so the stored value is
 * exactly what the walk returns today. It can be quieter than the app, never louder.
 *
 * `rawDays` holds the STORED rows (date key -> row), as `schedule_day_rows` returns them: the walk reads raw rows
 * (no completed-early demotion, moved / dropped visible), so this file does not use `rowAsShown`.
 *
 * True when:
 *   1. the `last_workout_date` row is `completed`, or type `rest` / `off`, or status `moved` / `dropped`, or (hermes
 *      fold H-1) the week row has no row for that day or reads it `planned` / null-status AND
 *      `lastDayCompletedInCloud` is set (the caller read the user's own `scheduled_workouts` row for that day as
 *      `completed`: the week row lags a completion until the next plan push; a `skipped` or other status is never
 *      overridden) (the stored
 *      value was computed with that day at `i == 0`, where a blank or a not-done day is tolerated; at `i > 0` the walk
 *      decides on it);
 *   2. every IST day strictly between `last_workout_date` and today has a row whose type is `rest` / `off` or whose
 *      status is `moved` / `dropped` (the walk's two `continue`s that need no decision).
 * False also when today's raw row is `completed` but was not finished today (a completed-early row: the walk counts
 * it, the stored value does not, and the strip still reads it `planned`). False otherwise: a blank day (a mid gap ends the chain, a trailing gap is skipped: the guard cannot tell them apart
 * without every later row, so both are false), a `completed` day (the walk counts it, the stored value lags), a
 * missed day (freeze or break), `REST`, `logged`, a rest hybrid (type `workout`, status `rest`), a span over
 * `STREAK_FRESH_MAX_SPAN_DAYS`, a null or malformed `last_workout_date`, one after today, or no rows (a failed read).
 *
 * Residual, named: the walk's freeze CUTOFF (`a7d2e6`) lets a missed day of the current IST week wait while that
 * week's credit is due. If the stored value was computed in that state and today falls in a later week, today's walk
 * decides that day and can end lower. The bookkeeping writes the stored value only after the restore settled, and the
 * weekly refill commits right after it settles, so the credit is rarely still due then; not detectable from these rows.
 * Residual, named (4a B-pass seat B F2): the bookkeeping writes `last_workout_date` on every completion but
 * `current_streak_days` only once the restore has settled; a workout finished before that leaves the stored value of
 * the previous completion with a newer date, so the push can quote a lower number than Home until the next app open
 * (`reckonStreakDecayAndPersist`) rewrites it. Not detectable from these rows.
 *
 * Fixture shared with the Dart test: `_shared/testdata/streak_fresh_fixture.json`.
 */

import type { ScheduleDayRow } from "./schedule_rows.ts";
import { addDaysToKey } from "./schedule_rows.ts";
import { dartTryParseIstDate } from "./strip_day.ts";

/** Days from `last_workout_date` to today the guard will look across (the read stays inside 70 days). */
export const STREAK_FRESH_MAX_SPAN_DAYS = 56;

const DATE_KEY = /^\d{4}-\d{2}-\d{2}$/;

function isSkippedWithNoDecision(row: ScheduleDayRow | undefined): boolean {
  if (!row) return false;
  return row.type === "rest" || row.type === "off" || row.status === "moved" || row.status === "dropped";
}

/**
 * The `last_workout_date` row is one the week row may still lag on (absent, or `planned` / null status and not a
 * no-decision day): only then does `lastDayCompletedInCloud` matter. Exported so a caller asks the cloud status for
 * exactly these users (OI-538 Landing 4b-i, the rank cron).
 */
export function lastDayIsStaleCopy(lastRow: ScheduleDayRow | undefined): boolean {
  return !lastRow || ((lastRow.status === "planned" || lastRow.status === null) && !isSkippedWithNoDecision(lastRow));
}

/** Whole days from `from` to `to` (both `YYYY-MM-DD`). */
export function daysBetweenKeys(from: string, to: string): number {
  const a = Date.parse(`${from}T00:00:00Z`);
  const b = Date.parse(`${to}T00:00:00Z`);
  return Math.round((b - a) / 86_400_000);
}

export function streakIsCurrent(
  lastWorkoutDate: string | null | undefined,
  todayIST: string,
  rawDays: Map<string, ScheduleDayRow> | null | undefined,
  opts: { lastDayCompletedInCloud?: boolean } = {},
): boolean {
  if (typeof lastWorkoutDate !== "string") return false;
  const last = lastWorkoutDate.slice(0, 10);
  if (!DATE_KEY.test(last) || !DATE_KEY.test(todayIST)) return false;
  if (last > todayIST) return false;
  const span = daysBetweenKeys(last, todayIST);
  if (!Number.isFinite(span) || span > STREAK_FRESH_MAX_SPAN_DAYS) return false;
  if (!rawDays) return false;
  // Today's RAW row completed: the walk counts it at i == 0. The stored value includes it only when that workout was
  // finished TODAY (then `last_workout_date` is today and `completed_at` reads today). A completed-early row (finished
  // on an earlier day; the strip still draws it as planned) was not counted by the stored value (4a B-pass seat B F1).
  const todayRow = rawDays.get(todayIST);
  if (todayRow?.status === "completed") {
    const doneOn = typeof todayRow.completed_at === "string" ? dartTryParseIstDate(todayRow.completed_at) : null;
    if (last !== todayIST || doneOn !== todayIST) return false;
  }

  const lastRow = rawDays.get(last);
  const staleCopy = lastDayIsStaleCopy(lastRow);
  if (!(staleCopy && opts.lastDayCompletedInCloud === true)) {
    if (!lastRow) return false;
    if (lastRow.status !== "completed" && !isSkippedWithNoDecision(lastRow)) return false;
  }

  for (let d = addDaysToKey(last, 1); d < todayIST; d = addDaysToKey(d, 1)) {
    if (!isSkippedWithNoDecision(rawDays.get(d))) return false;
  }
  return true;
}
