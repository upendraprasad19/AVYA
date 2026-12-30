// weekly-report/week_facts.ts: coach one-rule Batch 4, OI-592 (diagnose b4e592).
//
// The texts the weekly report prints for the week's adherence and for the user's stored numbers. Two rules:
//   1. Adherence is the app's (`_shared/adherence.ts` `workoutAdherence`, the port of `getWorkoutAdherence`): the
//      planned training days of the 7 IST dates ending today and how many of them were completed. The report used
//      to divide days trained by `days_per_week || 4`.
//   2. A stored number is quoted, or said to be not set, or said to be unavailable when its read failed. Never a
//      default (the report used to print TDEE 2000, weight 70, 4 plan days, phase 1 for a user with none stored).
// Pure, so every state is tested directly (`week_facts_test.ts`).

import type { Adherence } from "../_shared/adherence.ts";

/** The sibling wording of `nutrition_block.ts` for a failed read. */
export const UNAVAILABLE_TEXT = "unavailable (could not be read)";
export const NOT_SET_TEXT = "not set";
export const NONE_PLANNED_TEXT = "none planned in these 7 days";

/** "2 of 3", "none planned in these 7 days", or unavailable (`null`: a read failed or ran out of time). */
export function weekAdherenceText(a: Adherence | null): string {
  if (a === null) return UNAVAILABLE_TEXT;
  if (!(a.planned > 0)) return NONE_PLANNED_TEXT;
  return `${a.completed} of ${a.planned}`;
}

/** The rate the tone reads: the rule's own percent, `null` when nothing was planned or it is unavailable. */
export function adherencePctForTone(a: Adherence | null): number | null {
  if (a === null || !(a.planned > 0)) return null;
  return typeof a.ratePercent === "number" && Number.isFinite(a.ratePercent) ? a.ratePercent : null;
}

function finite(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

/** A stored quantity above 0 with its unit ("72.5 kg"; an empty unit prints the number alone). */
export function storedNumberText(value: unknown, unit: string, readFailed: boolean): string {
  if (readFailed) return UNAVAILABLE_TEXT;
  const n = finite(value);
  if (n === null || n <= 0) return NOT_SET_TEXT;
  return unit === "" ? `${n}` : `${n} ${unit}`;
}

/** A stored count, 0 included ("0" is a real count; no row or no value is "not set"). */
export function storedCountText(value: unknown, readFailed: boolean): string {
  if (readFailed) return UNAVAILABLE_TEXT;
  const n = finite(value);
  return n === null || n < 0 ? NOT_SET_TEXT : `${n}`;
}

/** A stored word through the caller's `format`; the two fixed texts are never formatted. */
export function storedWordText(value: unknown, readFailed: boolean, format: (v: string) => string): string {
  if (readFailed) return UNAVAILABLE_TEXT;
  if (typeof value !== "string" || value.trim() === "") return NOT_SET_TEXT;
  return format(value);
}

/**
 * The PROGRESS lines of the prompt. `weekLine` is `reportWeekLineFor`'s (a hold week for a Phase-I holder, else
 * "Current week: N"); that helper prints week 1 for a user with no stored week, so here a failed progress read says
 * unavailable and a missing stored week says not set (B-pass of PR 553, finding 1): never a default number.
 */
export function progressLines(
  progress: Record<string, unknown> | null | undefined,
  progressFailed: boolean,
  weekLine: string,
): string[] {
  let week = weekLine;
  if (progressFailed) {
    week = `Current week: ${UNAVAILABLE_TEXT}`;
  } else if (finite(progress?.current_week) === null && /^Current week: \d+$/.test(weekLine)) {
    week = `Current week: ${NOT_SET_TEXT}`;
  }
  return [
    `- Current phase: ${storedCountText(progress?.current_phase, progressFailed)}`,
    `- ${week}`,
    `- Streak weeks: ${storedCountText(progress?.current_streak_weeks, progressFailed)}`,
    `- Total workouts all time: ${storedCountText(progress?.total_workouts_done, progressFailed)}`,
  ];
}

export interface WeekWorkoutFacts {
  /** The exercise read failed or was cut by its page budget: the week's rows are not all here. */
  unavailable: boolean;
  daysTrained: number;
  totalSets: number;
  prNames: string[];
  avgRpe: string;
}

/** The four workout lines of the prompt that come from the exercise rows. */
export function weekWorkoutLines(f: WeekWorkoutFacts): string[] {
  if (f.unavailable) {
    return [
      `- Days trained: ${UNAVAILABLE_TEXT}`,
      `- Total sets completed: ${UNAVAILABLE_TEXT}`,
      `- PRs hit: ${UNAVAILABLE_TEXT}`,
      `- Average RPE: ${UNAVAILABLE_TEXT}`,
    ];
  }
  const n = f.prNames.length;
  return [
    `- Days trained: ${f.daysTrained}`,
    `- Total sets completed: ${f.totalSets}`,
    `- PRs hit: ${n}${n > 0 ? ` (${f.prNames.join(", ")})` : ""}`,
    // The app asks nobody how hard a workout was (OI-298): no number, no line, or the report writes about "N/A".
    ...(f.avgRpe === "N/A" ? [] : [`- Average RPE: ${f.avgRpe}`]),
  ];
}

/**
 * The response's workout tiles, or nothing when the exercise read is not whole: the app's report card hides the
 * tiles for a missing summary (old builds too), instead of showing a week of zeros.
 */
export function workoutSummaryOf(f: WeekWorkoutFacts): Record<string, unknown> | undefined {
  if (f.unavailable) return undefined;
  return { days_trained: f.daysTrained, total_sets: f.totalSets, prs_hit: f.prNames.length, avg_rpe: f.avgRpe };
}
