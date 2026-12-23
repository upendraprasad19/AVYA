/**
 * AS7 (OI-708): the workout reminder about 30 minutes before the user's usual training time. The rule, the pick, the
 * claim and the release are database functions (`supabase/local/drafts/workout_reminder_sends.sql` until its migration);
 * this file only calls them. Plan: docs/plans/athlete-state-as7-server-reminder.md.
 */
/** Built, switched off. `true` is the flip, with its own two reviews and the founder's go (plan section 9). */
export const WORKOUT_REMINDER_TIMING_BUILT = false;

/** The switch: built, and the kill switch `DISABLE_WORKOUT_REMINDER_TIMING` is not exactly lowercase `"true"`. */
export function workoutReminderTimingOn(
  built: boolean = WORKOUT_REMINDER_TIMING_BUILT,
  killSwitch: string | undefined = Deno.env.get("DISABLE_WORKOUT_REMINDER_TIMING"),
): boolean {
  return built && killSwitch !== "true";
}

export type ReminderMode = "early" | "evening";
export type ClaimResult = "ok" | "not_open" | "taken" | "error";

/** The error's code for the log; a request that never got through carries an empty one. */
function codeOf(error: { code?: string }): string {
  return error.code || "no_code";
}

/** Rows per page of the pick (the function returns at most 1000) and the most pages one run reads. */
const DUE_PAGE_SIZE = 1000;
const MAX_DUE_PAGES = 200;

/**
 * Users who may be due for the early reminder now, with their usual time in minutes. Pages by the rows received until
 * an empty page, all of them before the first claim of the run. A failed read is `failed`, never an empty list.
 */
export async function dueUsers(
  // deno-lint-ignore no-explicit-any
  supabase: any,
): Promise<{ usualMinute: Map<string, number>; failed: boolean }> {
  const usualMinute = new Map<string, number>();
  try {
    let received = 0;
    for (let page = 0; page < MAX_DUE_PAGES; page++) {
      const { data, error } = await supabase.rpc("workout_reminder_due", { p_offset: received, p_limit: DUE_PAGE_SIZE });
      if (error || !Array.isArray(data)) throw new Error(error ? codeOf(error) : "not_a_list");
      if (data.length === 0) return { usualMinute, failed: false };
      received += data.length;
      for (const row of data) usualMinute.set(row.user_id as string, row.usual_minute as number);
    }
    throw new Error("too_many_pages");
  } catch (e) {
    console.error(`[workout-window-closing] due read failed: ${e instanceof Error ? e.message : "unknown"}`);
    return { usualMinute: new Map(), failed: true };
  }
}

/** The claim, directly before the push. Only `ok` may send; an error or an answer nobody knows sends nothing. */
export async function claimReminder(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  ask: { userId: string; day: string; mode: ReminderMode; morningOn: boolean; dryRun: boolean },
): Promise<ClaimResult> {
  try {
    // oi79-ok: returns one value, not rows
    const { data, error } = await supabase.rpc("workout_reminder_claim", {
      p_user: ask.userId,
      p_day: ask.day,
      p_kind: ask.mode,
      p_morning_on: ask.morningOn,
      p_dry: ask.dryRun,
    });
    if (!error && (data === "ok" || data === "not_open" || data === "taken")) return data;
    console.error(`[workout-window-closing] claim failed: ${error ? codeOf(error) : "unknown_answer"}`);
  } catch (e) {
    console.error(`[workout-window-closing] claim failed: ${e instanceof Error ? e.name : "unknown"}`);
  }
  return "error";
}

/** Gives a claim back after a definite refusal of the push, so the next run can try again. Never throws. */
export async function releaseReminder(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  ask: { userId: string; day: string; mode: ReminderMode },
): Promise<boolean> {
  try {
    // oi79-ok: returns one value, not rows
    const { data, error } = await supabase.rpc("workout_reminder_release", {
      p_user: ask.userId,
      p_day: ask.day,
      p_kind: ask.mode,
    });
    if (!error && data === true) return true;
    console.error(`[workout-window-closing] release failed: ${error ? codeOf(error) : "no_row"}`);
  } catch (e) {
    console.error(`[workout-window-closing] release failed: ${e instanceof Error ? e.name : "unknown"}`);
  }
  return false;
}
