// The Saturday "in streak" callout of i-see-you-callout, moved out of index.ts (which serves at module scope) so it can
// be imported and tested behaviourally (OI-538 Landing 4a B-pass seat C F6). Behaviour is unchanged: Saturday in IST,
// the deep-streak gate (>= 14 distinct completed IST days among the last 28, streak_gate.ts), a workout logged today.
// deno-lint-ignore-file no-explicit-any
import { readDeepStreak } from "./streak_gate.ts";

/** The Saturday callout's text: it names its own gate (`hasDeepStreak`, streak_gate.ts). */
export const SATURDAY_IN_STREAK_TEXT =
  "Saturday session, 14+ training days in the last four weeks. The discipline is holding, Sailor. Carry on.";

export interface SaturdayMoment {
  type: "saturday_in_streak";
  text: string;
}

export interface SaturdayOptions {
  /** The run's clock (ms since the epoch); absent = now. */
  nowMs?: number;
  /** The deep-streak gate; absent = `readDeepStreak`. */
  readDeep?: typeof readDeepStreak;
}

export async function checkFirstInStreakSaturday(
  supabase: any,
  userId: string,
  opts: SaturdayOptions = {},
): Promise<SaturdayMoment | null> {
  const nowMs = opts.nowMs ?? Date.now();
  const readDeep = opts.readDeep ?? readDeepStreak;
  // Today must be Saturday in IST
  const istNow = new Date(nowMs + 5.5 * 60 * 60 * 1000);
  if (istNow.getUTCDay() !== 6) return null; // 6 = Saturday

  // Deep streak = at least 14 DISTINCT completed IST days among the last 28
  // IST dates (the copy says exactly that since OI-538 Landing 4a; the gate
  // used to count rows). See streak_gate.ts.
  if (!(await readDeep(supabase, userId, new Date(nowMs)))) return null;

  // Confirm a workout was actually logged today (IST)
  const todayIST = istNow.toISOString().substring(0, 10);
  const tomorrowIST = new Date(istNow.getTime() + 24 * 60 * 60 * 1000)
    .toISOString()
    .substring(0, 10);

  const { count: todayCount } = await supabase
    .from("workout_logs")
    .select("*", { count: "exact", head: true })
    .eq("user_id", userId)
    .gte("logged_at", todayIST + "T00:00:00+05:30")
    .lt("logged_at", tomorrowIST + "T00:00:00+05:30");

  if ((todayCount ?? 0) === 0) return null; // no workout today, skip

  return {
    type: "saturday_in_streak",
    // OI-538 Landing 4a (A4): the copy states its own gate (>= 14 distinct training days among the last 28 IST
    // dates), not a streak the app's walk need not support. Pinned in saturday_test.ts.
    text: SATURDAY_IN_STREAK_TEXT,
  };
}
