/**
 * AS7 (OI-708): the workout reminder about 30 minutes before the user's usual training time. The rule, the pick, the
 * claim and the release are database functions; the calls live in `_shared/workout_reminder.ts`, shared with
 * `morning-alert`. Plan: docs/plans/athlete-state-as7-server-reminder.md.
 */
import { pickDue } from "../_shared/workout_reminder.ts";

export { claimReminder, type ClaimResult, releaseReminder, workoutReminderTimingOn } from "../_shared/workout_reminder.ts";

export type ReminderMode = "early" | "evening";

/** Users who may be due for the early reminder now, with their usual time in minutes. */
export function dueUsers(
  // deno-lint-ignore no-explicit-any
  supabase: any,
): Promise<{ usualMinute: Map<string, number>; failed: boolean }> {
  return pickDue(supabase, "workout_reminder_due");
}
