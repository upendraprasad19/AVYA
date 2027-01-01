import type { PartialDayInfo } from "../_shared/partial_day_count.ts";
import { targetReached } from "../_shared/target_reached.ts";

export interface StreakInput {
  streakDays: number;
  weight: number | null;
  targetWeight: number | null;
  /** The snapshot's `profile.primary_goal`, raw. Absent or not text: the rule's no-direction arm. */
  goal?: unknown;
}

export interface StreakMessage {
  title: string;
  message: string;
}

// OI-598: the push now reaches a 7-day streak, whose finished-weeks count can be 0, so no line prints weeks.
function standardVariants(days: number): string[] {
  return [
    `It's getting late. Your ${days}-day streak is waiting for today's workout.`,
    `${days} days of consistency so far. One workout keeps it alive.`,
    `You didn't come this far to only come this far. ${days} days and counting!`,
    `Your future self will thank you. Log a workout before midnight to keep your streak.`,
  ];
}

// Rule 25, OI-607: a push states only the user's own fact (their streak, their count). No statistic about other
// people: none is measured (pin `_shared/push_copy_claims_test.ts`).
export function pickStreakMessage(input: StreakInput): StreakMessage {
  const { streakDays, weight, targetWeight, goal } = input;

  if (streakDays === 7) {
    return { title: "1 week strong!", message: "You've hit 7 days straight — that's the hardest week done. Don't stop now!" };
  }
  if (streakDays === 14) {
    return { title: "2 weeks! You're building a habit.", message: "14 days of consistency. Keep going!" };
  }
  if (streakDays === 30) {
    return { title: "30-day warrior!", message: "A full month of training. Log today to keep it alive!" };
  }
  if (streakDays === 50) {
    return { title: "50 days. Legendary.", message: "Half a century of consistency. This streak is worth protecting — don't miss today!" };
  }
  if (streakDays === 100) {
    return { title: "100-DAY STREAK!", message: "Triple digits. You're officially unstoppable. One workout away from 101!" };
  }
  if (streakDays % 10 === 0 && streakDays > 10) {
    return {
      title: `${streakDays}-day milestone!`,
      message: `${streakDays} days of showing up. That's elite. Don't let today be the one you miss.`,
    };
  }
  // Never for a user whose target already counts as reached by the app's one rule (OI-638).
  if (weight && targetWeight && Math.abs(weight - targetWeight) < 2 && !targetReached(goal, weight, targetWeight)) {
    return { title: "Almost at your goal weight!", message: "You're within 2kg of your target. Don't miss today — every session counts now." };
  }

  const variants = standardVariants(streakDays);
  return { title: "Don't break your streak!", message: variants[streakDays % variants.length] };
}

/**
 * The family title always comes from pickStreakMessage. On a partial day
 * (some, not all planned exercises logged) the message becomes ONE count-only
 * line for every family; otherwise it is exactly pickStreakMessage's message
 * (coach workout parity 2, OI-492).
 */
export function selectStreakMessage(
  input: StreakInput & { partialDay?: PartialDayInfo | null },
): StreakMessage {
  const picked = pickStreakMessage(input);
  const pd = input.partialDay;
  if (pd && pd.left >= 1) {
    return {
      title: picked.title,
      message: `${pd.left} exercise${pd.left === 1 ? "" : "s"} left in ${pd.workoutName}. Finish and tap Complete to keep your ${input.streakDays}-day streak.`,
    };
  }
  return picked;
}
