// weekly-report/week_before.ts: AS6b-3 (plan docs/plans/athlete-state-as6b3-week-before.md).
//
// Two numbers of the 7 IST dates before the report's window, by the rules the window itself is counted by: planned
// sessions completed (`workoutAdherence`) and average protein over complete days (`nutritionWindow`). The model never
// sees them: `withOwnLines` puts them into its finished text. Told both weeks and asked not to compare, it still wrote
// "protein intake trending down" and made the earlier number a target (live check of 2026-12-25, OI-754). Pure: the
// handler widens its two reads (`weekReads`) and passes what they returned.

import { type Adherence, type CloudDay, workoutAdherence } from "../_shared/adherence.ts";
import { istDatesEnding } from "../_shared/exercise_day.ts";
import { nutritionWindow } from "../_shared/on_target.ts";
import type { ScheduleDayRow } from "../_shared/schedule_rows.ts";

/**
 * Complete days needed in BOTH windows. The report's own number (coach-one-rule.md): the app draws no week against
 * week; its month arrow also asks for 3 days, and for a difference of 5 g, which a line that judges nothing does not.
 */
export const PROTEIN_MIN_DAYS = 3;

/** What the report's two reads ask for: the window's own 7 dates and the 7 before them. */
export function weekReads(now: Date): { from: string; days: number } {
  return { from: istDatesEnding(14, now)[0], days: 14 };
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
 * "3 of 4 planned sessions" or "". The earlier window is the 14 dates less this window's 7, both counted by the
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
  return `${completed} of ${both.planned - thisWeek.planned} planned sessions`;
}

/** "96g protein a day over 5 complete days" or "". */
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
  return `${Math.round(before.protein)}g protein a day over ${before.days} complete days`;
}

/** "— The 7 days before: 3 of 4 planned sessions, 96g protein a day over 5 complete days." or "". */
export function weekBeforeLine(sessions: string, protein: string): string {
  const parts = [sessions, protein].filter((part) => part !== "");
  return parts.length === 0 ? "" : `— The 7 days before: ${parts.join(", ")}.`;
}

/**
 * The model's finished text with the two lines the code answers for. The headline: asked to copy a date, the model has
 * left out the weekday, and written another one and another month. The 7 days before: after the line about nutrition,
 * the last of the week's verdict; without such a line, before the closing one.
 */
export function withOwnLines(text: string, headline: string, before: string): string {
  const lines = text.trim().split("\n");
  lines[0] = lines[0].replace(/^\W*sunday brief\b[^.]*(?:\.|$)(?:\s*stand to\b\.?)?/i, () => headline);
  if (before === "") return lines.join("\n");
  const nutrition = lines.findIndex((line) => /^\W*nutrition\b/i.test(line));
  lines.splice(nutrition >= 0 ? nutrition + 1 : Math.max(1, lines.length - 1), 0, before);
  return lines.join("\n");
}
