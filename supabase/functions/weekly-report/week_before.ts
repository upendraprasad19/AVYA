// weekly-report/week_before.ts: AS6b-3 (plan docs/plans/athlete-state-as6b3-week-before.md).
//
// Two numbers of the 7 IST dates before the report's window, by the rules the window itself is counted by: planned
// sessions completed (`workoutAdherence`) and average protein over complete days (`nutritionWindow`). Each goes into
// the line that already holds this window's number. Pure: the handler widens its two reads (`weekReads`) and passes
// what they returned.

import { type Adherence, type CloudDay, workoutAdherence } from "../_shared/adherence.ts";
import { istDatesEnding } from "../_shared/exercise_day.ts";
import { nutritionWindow } from "../_shared/on_target.ts";
import type { ScheduleDayRow } from "../_shared/schedule_rows.ts";

/** Dark. Turning it on is a commit with its own two reviews, then a deploy. */
export const WEEK_BEFORE_ON = false;

export function isWeekBeforeOn(
  get: (name: string) => string | undefined = (n) => Deno.env.get(n),
  on: boolean = WEEK_BEFORE_ON,
): boolean {
  return on && get("DISABLE_WEEKLY_REPORT_COMPARISON") !== "true";
}

/**
 * Complete days needed in BOTH windows. The report's own number (coach-one-rule.md): the app draws no week against
 * week; its month arrow also asks for 3 days, and for a difference of 5 g, which a line that judges nothing does not.
 */
export const PROTEIN_MIN_DAYS = 3;

/** What the report's two reads ask for: the window's own 7 dates, or 14 with the comparison on. */
export function weekReads(now: Date, on: boolean): { from: string; days: number } {
  const days = on ? 14 : 7;
  return { from: istDatesEnding(days, now)[0], days };
}

/** Nothing in here may cost the report: a fault leaves the addition out. */
function orNothing(what: string, text: () => string): string {
  try {
    return text();
  } catch (e) {
    console.error(`[weekly-report] ${what} of the 7 days before failed: ${e instanceof Error ? e.name : "error"}`);
    return "";
  }
}

/**
 * " (the 7 days before: 3 of 4)" or "". The earlier window is the 14 dates less this window's 7, both counted by the
 * app's rule up to TODAY: that rule leaves out an unfinished last day, so asking it for the earlier window directly
 * would drop a session missed on that window's last day.
 */
export function sessionsBeforeText(
  inputs: { rows: ReadonlyMap<string, ScheduleDayRow>; cloud: ReadonlyMap<string, CloudDay> } | null,
  thisWeek: Adherence | null,
  anchorKey: string | null,
  now: Date,
): string {
  return orNothing("sessions", () => sessionsText(inputs, thisWeek, anchorKey, now));
}

function sessionsText(
  inputs: { rows: ReadonlyMap<string, ScheduleDayRow>; cloud: ReadonlyMap<string, CloudDay> } | null,
  thisWeek: Adherence | null,
  anchorKey: string | null,
  now: Date,
): string {
  if (inputs === null || thisWeek === null || !(thisWeek.planned > 0)) return "";
  const dates = istDatesEnding(14, now);
  if (anchorKey !== null && anchorKey > dates[0]) return ""; // the user's first days: half a window
  const both = workoutAdherence(inputs.rows, anchorKey, dates[0], dates[13], inputs.cloud);
  const completed = both.completed - thisWeek.completed;
  // A break or an illness is not "up from 0".
  if (completed < 1) return "";
  return ` (the 7 days before: ${completed} of ${both.planned - thisWeek.planned})`;
}

/** " (the 7 days before: 96g over 5 complete days)" or "". */
export function proteinBeforeText(
  reads: { nutritionRows: ReadonlyArray<unknown> | null; targetHistory: unknown; profileFailed: boolean },
  now: Date,
): string {
  return orNothing("protein", () => proteinText(reads, now));
}

function proteinText(
  reads: { nutritionRows: ReadonlyArray<unknown> | null; targetHistory: unknown; profileFailed: boolean },
  now: Date,
): string {
  const rows = reads.nutritionRows;
  if (rows === null) return "";
  const dates = istDatesEnding(14, now);
  const averages = (from: string, to: string) =>
    nutritionWindow(rows, reads.targetHistory, reads.profileFailed, from, to, dates[13]).averages;
  const before = averages(dates[0], dates[6]);
  if (
    before === null || before.protein === null || before.days < PROTEIN_MIN_DAYS ||
    (averages(dates[7], dates[13])?.days ?? 0) < PROTEIN_MIN_DAYS
  ) return "";
  return ` (the 7 days before: ${Math.round(before.protein)}g over ${before.days} complete days)`;
}
