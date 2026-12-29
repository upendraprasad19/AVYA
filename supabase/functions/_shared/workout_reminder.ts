/**
 * The workout reminders' database functions and shared words (AS7, OI-708; the kind `morning` since first month 2a-2).
 * The rule, the picks, the claim and the release live in the database (migration 220 and its follow-up); this file only
 * calls them. `workout-window-closing` sends the kinds `early` and `evening`, `morning-alert` the kind `morning`.
 */
import type { PartialDayInfo } from "./partial_day_count.ts";

/**
 * On, unless the kill switch `DISABLE_WORKOUT_REMINDER_TIMING` is exactly lowercase `"true"`: then the 21:00 run is
 * again the one of before AS7 (docs/plans/athlete-state-as7-switch-on.md, section 4), and nothing goes earlier.
 */
export function workoutReminderTimingOn(
  killSwitch: string | undefined = Deno.env.get("DISABLE_WORKOUT_REMINDER_TIMING"),
): boolean {
  return killSwitch !== "true";
}

export type WorkoutReminderKind = "early" | "morning" | "evening";
export type ClaimResult = "ok" | "not_open" | "taken" | "error";

/** The error's code for the log; a request that never got through carries an empty one. */
function codeOf(error: { code?: string }): string {
  return error.code || "no_code";
}

/** Rows per page of a pick (the function returns at most 1000) and the most pages one run reads. */
const DUE_PAGE_SIZE = 1000;
const MAX_DUE_PAGES = 200;

/**
 * Users who may be due now, with their usual time in minutes, from the pick of the kind asked for. Pages by the rows
 * received until an empty page, all of them before the first claim of the run. A failed read is `failed`, never an
 * empty list.
 */
export async function pickDue(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  pick: "workout_reminder_due" | "workout_morning_due",
): Promise<{ usualMinute: Map<string, number>; failed: boolean }> {
  const usualMinute = new Map<string, number>();
  try {
    let received = 0;
    for (let page = 0; page < MAX_DUE_PAGES; page++) {
      const { data, error } = await supabase.rpc(pick, { p_offset: received, p_limit: DUE_PAGE_SIZE });
      if (error || !Array.isArray(data)) throw new Error(error ? codeOf(error) : "not_a_list");
      if (data.length === 0) return { usualMinute, failed: false };
      received += data.length;
      for (const row of data) usualMinute.set(row.user_id as string, row.usual_minute as number);
    }
    throw new Error("too_many_pages");
  } catch (e) {
    console.error(`[workout-reminder] due read failed: ${e instanceof Error ? e.message : "unknown"}`);
    return { usualMinute: new Map(), failed: true };
  }
}

/** The claim, directly before the push. Only `ok` may send; an error or an answer nobody knows sends nothing. */
export async function claimReminder(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  ask: { userId: string; day: string; mode: WorkoutReminderKind; morningOn: boolean; dryRun: boolean },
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
    console.error(`[workout-reminder] claim failed: ${error ? codeOf(error) : "unknown_answer"}`);
  } catch (e) {
    console.error(`[workout-reminder] claim failed: ${e instanceof Error ? e.name : "unknown"}`);
  }
  return "error";
}

/** Gives a claim back after a definite refusal of the push, so the next run can try again. Never throws. */
export async function releaseReminder(
  // deno-lint-ignore no-explicit-any
  supabase: any,
  ask: { userId: string; day: string; mode: WorkoutReminderKind },
): Promise<boolean> {
  try {
    // oi79-ok: returns one value, not rows
    const { data, error } = await supabase.rpc("workout_reminder_release", {
      p_user: ask.userId,
      p_day: ask.day,
      p_kind: ask.mode,
    });
    if (!error && data === true) return true;
    console.error(`[workout-reminder] release failed: ${error ? codeOf(error) : "no_row"}`);
  } catch (e) {
    console.error(`[workout-reminder] release failed: ${e instanceof Error ? e.name : "unknown"}`);
  }
  return false;
}

/** Minutes after midnight on a 12-hour clock: 1140 is `7:00 PM`. */
export function clock12(minute: number): string {
  const h = Math.floor(minute / 60);
  return `${h % 12 === 0 ? 12 : h % 12}:${String(minute % 60).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}

/** "<name> — 1 exercise left in <plan day>. Finish up and tap Complete.", or null when the day is not a partial one. */
export function partialDayLine(pd: PartialDayInfo | null, firstName: string | null): string | null {
  if (!pd || pd.left < 1) return null;
  const greeting = firstName ? `${firstName} — ` : "";
  return `${greeting}${pd.left} exercise${pd.left === 1 ? "" : "s"} left in ${pd.workoutName}. Finish up and tap Complete.`;
}
