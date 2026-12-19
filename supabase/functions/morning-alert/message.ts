import { sanitizeIdentifier } from "../_shared/sanitize_for_prompt.ts";
import { istDayOfWeek } from "../_shared/ist_date.ts";
import { type MorningFacts, NO_FACTS } from "./today_facts.ts";
import { addDaysToKey } from "../_shared/schedule_rows.ts";
import { targetReached } from "../_shared/target_reached.ts";

const DAY_KEY = /^\d{4}-\d{2}-\d{2}$/;

/** A `YYYY-MM-DD` day that exists (round-trips: `2026-02-30` and `2026-12-99` do not). */
function isDayKey(d: unknown): d is string {
  return typeof d === "string" && DAY_KEY.test(d) && addDaysToKey(d, 0) === d;
}

/**
 * OI-538 Landing 4e-i-b2a-ii (S7): the PR the morning push may name, or null.
 *
 * Read from `pr_timeline_summary.recent_prs[0]`, which the day's key-by-key
 * snapshot merge replaces as ONE value, so the exercise, text and date always
 * come from the same push (an old build's entry has no `text`: no line). The PR
 * must be dated within the 7 days ending yesterday (IST); an absent or invalid
 * `yesterdayIST` gives no line.
 */
export function recentPrLine(
  snap: Record<string, unknown>,
  yesterdayIST?: string,
): { exercise: string; text: string } | null {
  if (!isDayKey(yesterdayIST)) return null;
  const summary = snap.pr_timeline_summary;
  // An array has no `recent_prs` (JSON cannot give it one): the next check refuses it.
  if (!summary || typeof summary !== "object") return null;
  const recent = (summary as Record<string, unknown>).recent_prs;
  if (!Array.isArray(recent)) return null;
  const first = recent[0];
  if (!first || typeof first !== "object" || Array.isArray(first)) return null;
  const entry = first as Record<string, unknown>;
  if (typeof entry.exercise !== "string" || typeof entry.text !== "string") return null;
  const exercise = sanitizeIdentifier(entry.exercise, { maxLen: 60, fallback: "" });
  const text = sanitizeIdentifier(entry.text, { maxLen: 40, fallback: "" });
  if (!exercise || !text) return null;
  const day = entry.set_date;
  if (!isDayKey(day)) return null;
  if (day < addDaysToKey(yesterdayIST, -6) || day > yesterdayIST) return null;
  return { exercise, text };
}

/**
 * Generate a FREE template-based morning alert (no AI cost).
 * Enhanced with milestone celebrations, PR shoutouts, and weight progress.
 *
 * OI-538 Landing 4c (C3): today's workout, the streak and yesterday's nutrition come from `facts`
 * (`today_facts.ts`: the app's week strip, the streak only when the walk agrees, yesterday judged against the target
 * in force), never from the snapshot, which is YESTERDAY's. The snapshot still supplies the lifetime workout count,
 * the latest PR and the weights.
 */
export function generateFreeAlert(
  name: string,
  snapshotJson: Record<string, unknown> | null,
  facts: MorningFacts = NO_FACTS,
  yesterdayIST?: string,
): string {
  const firstName = sanitizeIdentifier(name?.split(" ")[0], {
    fallback: "Champion",
    maxLen: 32,
  });
  const snap = snapshotJson ?? {};
  const streakDays = facts.streakDays ?? 0;
  const todayWorkout = facts.today?.kind === "workout" ? facts.today.name : null;
  const restDay = facts.today?.kind === "rest";
  const totalWorkouts = (snap.total_workouts_done as number) ?? 0;
  const recentPR = recentPrLine(snap, yesterdayIST);
  const weight = snap.current_weight_kg as number | null;
  const targetWeight = snap.target_weight_kg as number | null;
  // The goal lives only inside the snapshot's `profile` block (the app's builder writes no top-level alias).
  const goal = (snap.profile as { primary_goal?: unknown } | null | undefined)?.primary_goal;

  // Check for milestone events first — these take priority. Rule 25, OI-607: each states only the user's own
  // fact; no statistic about other people (pin `_shared/push_copy_claims_test.ts`).
  // Streak milestones
  if (streakDays === 7) {
    return `${firstName}, you just hit 7 DAYS straight! First week complete — that's the hardest one. ${todayWorkout ? `${todayWorkout} is up today.` : "Keep the momentum!"} Let's make it 14!`;
  }
  if (streakDays === 30) {
    return `30 DAYS, ${firstName}! A full month of consistency. ${todayWorkout ? `${todayWorkout} today — let's go!` : "What a milestone!"}`;
  }
  if (streakDays === 50) {
    return `FIFTY DAYS, ${firstName}! Half a century of showing up for yourself. ${todayWorkout ? `${todayWorkout} is scheduled.` : "Legendary consistency."} You're built different.`;
  }
  if (streakDays === 100) {
    return `${firstName}, 100 DAYS! Triple digits. ${todayWorkout ? `Day 101 starts with ${todayWorkout}.` : "Unstoppable."}`;
  }

  // Workout count milestones
  if (totalWorkouts === 10) {
    return `Good morning ${firstName}! You've completed 10 workouts total — double digits! ${todayWorkout ? `${todayWorkout} is up next.` : "Keep building!"} Every session counts.`;
  }
  if (totalWorkouts === 50) {
    return `${firstName}, 50 workouts logged! That's serious dedication. ${todayWorkout ? `${todayWorkout} today.` : "You're crushing it."} Here's to the next 50!`;
  }
  if (totalWorkouts === 100) {
    return `100 WORKOUTS, ${firstName}! You've put in the work and it shows. ${todayWorkout ? `${todayWorkout} makes it 101.` : "Triple-digit warrior!"} Incredible.`;
  }

  // PR celebration
  if (recentPR) {
    return `Good morning ${firstName}! You hit a new PR on ${recentPR.exercise} (${recentPR.text}) recently! Momentum is real. ${todayWorkout ? `${todayWorkout} today — keep pushing.` : "Ride that wave!"}`;
  }

  // Weight milestone — close to target. Never for a user whose target already counts as reached by the app's one
  // rule (OI-638, `_shared/target_reached.ts`): they fall through to the lines below.
  if (weight && targetWeight && Math.abs(weight - targetWeight) < 2 && !targetReached(goal, weight, targetWeight)) {
    return `${firstName}, you're within 2kg of your goal weight! So close. ${todayWorkout ? `${todayWorkout} is scheduled today.` : "Every session brings you closer."} Keep going!`;
  }

  // Yesterday's nutrition win: the app's on-target rule (founder decision 3), not "within 100 kcal".
  if (facts.yesterdayOnTarget) {
    return `Good morning ${firstName}! Yesterday you were on target. ${todayWorkout ? `${todayWorkout} today.` : "Keep that precision going!"} Consistency wins.`;
  }

  // Default: standard greeting with workout + streak + motivational line
  let message = `Good morning ${firstName}!`;

  if (todayWorkout) {
    message += ` ${todayWorkout} is scheduled today.`;
  } else if (restDay) {
    message += ` Rest day today.`;
  } else {
    message += ` Ready to crush your goals today?`;
  }

  if (streakDays > 0) {
    message += ` ${streakDays}-day streak going strong!`;
  }

  const dayOfWeek = istDayOfWeek();
  const motivationalLines = [
    "Make today count!",
    "Consistency beats perfection.",
    "One workout at a time.",
    "Your future self will thank you.",
    "Small steps, big results.",
    "Show up for yourself today.",
    "Every rep matters.",
  ];
  message += ` ${motivationalLines[dayOfWeek]}`;

  return message;
}

/**
 * Bug #18 — PRO-light fallback. Used when a PRO user has no `user_daily_snapshots`
 * row for yesterday (e.g. they haven't been active enough for `pushSnapshot()` to fire).
 * Without this branch, PRO users would silently fall through to the generic free copy
 * — which is what Upen experienced. Personalised on name + primary_goal only, no AI cost.
 */
export function generateProLightAlert(name: string, primaryGoal: string | null): string {
  const firstName = sanitizeIdentifier(name?.split(" ")[0], {
    fallback: "Champion",
    maxLen: 32,
  });
  const goal = (primaryGoal ?? "").toLowerCase();

  if (goal === "build_muscle" || goal.includes("muscle")) {
    return `Good morning ${firstName}! Muscle is built one rep at a time — and today's another rep on the journey. Train hard, eat enough, and recover well. Let's get after it.`;
  }
  if (goal === "lose_fat" || goal.includes("fat") || goal.includes("loss")) {
    return `Good morning ${firstName}! Fat loss is won at the dinner table and the gym both. Stay disciplined with your calories today and move your body — small daily wins compound fast.`;
  }
  if (goal === "strength" || goal.includes("strong")) {
    return `Good morning ${firstName}! Strength is a long game. Focus on quality reps, log every set, and chase progressive overload. Today is another deposit in the bank.`;
  }
  if (goal.includes("endurance") || goal.includes("cardio")) {
    return `Good morning ${firstName}! Endurance is built mile by mile. Keep showing up, keep moving, and your aerobic base will thank you. Make today count.`;
  }
  if (goal === "general_fitness" || goal.includes("general") || goal.includes("fit")) {
    return `Good morning ${firstName}! Fitness isn't a destination — it's a daily habit. Move your body today, eat well, hydrate, and rest. You've got this.`;
  }

  // Generic fallback (still better than free copy because it uses the name)
  return `Good morning ${firstName}! Today is another opportunity to show up for the goals you set. Train smart, eat well, and trust the process. Let's go.`;
}
