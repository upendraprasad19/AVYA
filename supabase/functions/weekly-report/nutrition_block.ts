/**
 * The nutrition part of the weekly report, as ONE pure function (OI-538 Landing 4c, plan 4c "Compliance (decision 3)").
 *
 * Founder decision 3 (2026-12-01): "Nutrition on target" = on-target days over complete days. A day is judged by the
 * app's own rule (`_shared/on_target.ts`, a port of Nutrition History): the day's calories within 10 % of THAT day's
 * target (`user_profile.target_history`, the target in force on the day) and protein at least 90 %; a partial day
 * (under a quarter of the target, or under 300 kcal with no target) and today are never judged; a day with no target
 * is complete but not judged. Averages are over complete days only. Nothing is ever a fallback: no target is "not
 * set", a failed read is "unavailable", and no judged day is `null`, never 0.
 *
 * Before (defect C1): compliance was the share of LOGGED days within 90-110 % of the CURRENT `daily_calories` (a
 * partial day and today counted as misses; protein ignored), averages ran over every logged day, and the target fell
 * back to a TDEE estimate.
 */
import {
  completeDayAverages,
  dayTargetOf,
  type DayStatus,
  judgeDays,
  type JudgedDay,
  mealEntriesOfCloudRows,
  nutritionDays,
  onTargetShare,
  historyAsOf,
  parseTargetHistory,
} from "../_shared/on_target.ts";

/** One supabase-js answer: `data` and `error` as the client returned them. */
export interface ReadAnswer {
  data: unknown;
  error: unknown;
}

/**
 * The handler's two reads as `weeklyNutritionBlock`'s input (B-pass seat B F3): a failed nutrition read is `null` rows
 * ("unavailable", never an empty week), a failed profile read is `profileFailed` (no target can be known). Pure, so the
 * failure mapping is tested; the handler passes its own `{data, error}` pairs (pinned in index_test.ts).
 */
export function weeklyNutritionReadsOf(nutrition: ReadAnswer, profile: ReadAnswer): WeeklyNutritionReads {
  const rows = nutrition.error ? null : (Array.isArray(nutrition.data) ? nutrition.data : []);
  const prof = profile.data !== null && typeof profile.data === "object" ? profile.data as Record<string, unknown> : null;
  return {
    nutritionRows: rows,
    targetHistory: prof?.target_history,
    profileFailed: Boolean(profile.error),
  };
}

export interface WeeklyNutritionReads {
  /** The window's `nutrition_logs` rows; `null` when the read failed. */
  nutritionRows: ReadonlyArray<unknown> | null;
  /** `user_profile.target_history` as read. */
  targetHistory: unknown;
  /** The profile read failed (no target can be known). */
  profileFailed: boolean;
}

export type TargetState = "set" | "none" | "unavailable";

export interface WeeklyNutritionBlock {
  /** Days with any meal (partial days and today included); `null` when the logs could not be read. */
  daysLogged: number | null;
  /** Complete days of eating; `null` when it cannot be known (a failed read). */
  completeDays: number | null;
  avgCalories: number | null;
  avgProtein: number | null;
  avgCarbs: number | null;
  avgFat: number | null;
  /** Today's target (`targetFor(today)`), the one the report quotes; `null` unless `targetState` is "set". */
  calorieTarget: number | null;
  proteinTarget: number | null;
  targetState: TargetState;
  /** On-target days over judged days (complete days with a target); `null` when none or a read failed. */
  compliance: { onTarget: number; judged: number } | null;
  compliancePercent: number | null;
  /** `- Daily calorie target: ...` and `- Daily protein target: ...` values, e.g. "2000 kcal" / "not set". */
  calorieTargetText: string;
  proteinTargetText: string;
  /** The "THIS WEEK'S NUTRITION" section through the daily breakdown (no trailing newline). */
  weekSection: string;
}

const STATUS_LABEL: Record<DayStatus, string | null> = {
  notLogged: null,
  inProgress: "today, still in progress, not judged",
  partial: "partial day, not judged",
  logged: "complete day, no target to judge against",
  onTarget: "on target",
  lowProtein: "calories on target, protein under 90 % of target",
  under: "calories more than 10 % under target",
  over: "calories more than 10 % over target",
};

const r = (x: number | null): number | null => (x === null ? null : Math.round(x));

export function weeklyNutritionBlock(
  reads: WeeklyNutritionReads,
  weekDates: ReadonlyArray<string>,
  todayIST: string,
  /** AS6b-3: what follows this window's protein average (`proteinBeforeText`; "" = nothing). */
  proteinBefore = "",
): WeeklyNutritionBlock {
  const from = weekDates[0];
  const targets = reads.profileFailed ? [] : historyAsOf(parseTargetHistory(reads.targetHistory), todayIST);
  const targetState: TargetState = reads.profileFailed
    ? "unavailable"
    : dayTargetOf(todayIST, targets) === null
    ? "none"
    : "set";
  const today = targetState === "set" ? dayTargetOf(todayIST, targets) : null;
  const calorieTarget = today ? today.calories : null;
  const proteinTarget = today ? today.protein : null;
  const missing = targetState === "unavailable" ? "unavailable (could not be read)" : "not set";
  const calorieTargetText = calorieTarget === null ? missing : `${calorieTarget} kcal`;
  const proteinTargetText = proteinTarget === null ? missing : `${proteinTarget}g`;

  if (reads.nutritionRows === null) {
    return {
      daysLogged: null,
      completeDays: null,
      avgCalories: null,
      avgProtein: null,
      avgCarbs: null,
      avgFat: null,
      calorieTarget,
      proteinTarget,
      targetState,
      compliance: null,
      compliancePercent: null,
      calorieTargetText,
      proteinTargetText,
      weekSection: "**THIS WEEK'S NUTRITION (last 7 days):**\n" +
        "- The food log could not be read this time. Do not comment on this week's eating or give a compliance number.",
    };
  }

  const days = nutritionDays(mealEntriesOfCloudRows(reads.nutritionRows), from, todayIST);
  // A failed profile read: no day can be judged and "complete" cannot be told from "partial" (the partial share
  // depends on the target), so the day statuses are not computed against a guessed target.
  const judged: JudgedDay[] = reads.profileFailed ? [] : judgeDays(days, targets, todayIST);
  const daysLogged = days.filter((d) => d.logged).length;
  const avg = reads.profileFailed ? null : completeDayAverages(judged);
  const compliance = reads.profileFailed ? null : onTargetShare(judged);
  const compliancePercent = compliance === null ? null : Math.round((compliance.onTarget / compliance.judged) * 100);

  const lines: string[] = ["**THIS WEEK'S NUTRITION (last 7 days):**", `- Days logged: ${daysLogged}/7`];
  if (avg === null) {
    lines.push(
      "- Complete days, averages and on-target days: unavailable (the nutrition targets could not be read). " +
        "Do not judge this week's eating against a target.",
    );
  } else {
    lines.push(
      `- Complete days of eating: ${avg.days} (a day under a quarter of its calorie target, or under 300 kcal with no ` +
        "target, and today are not complete; only complete days are averaged or judged)",
    );
    if (avg.days === 0) {
      lines.push("- Averages: none yet (no complete day this week)");
    } else {
      const t = (v: number | null, unit: string) => (v === null ? "" : ` (today's target: ${v}${unit})`);
      lines.push(`- Average daily calories over complete days: ${r(avg.calories)} kcal${t(calorieTarget, " kcal")}`);
      lines.push(
        `- Average daily protein over complete days: ${r(avg.protein)}g${t(proteinTarget, "g")}${proteinBefore}`,
      );
      lines.push(`- Average daily carbs over complete days: ${r(avg.carbs)}g`);
      lines.push(`- Average daily fat over complete days: ${r(avg.fat)}g`);
    }
    if (compliance === null) {
      lines.push(
        targetState === "none" && !judged.some((j) => j.target !== null)
          ? "- Nutrition on target: not judged (no calorie target set). Do not give a compliance number."
          : "- Nutrition on target: not judged yet (no complete day with a target). Do not give a compliance number.",
      );
    } else {
      lines.push(
        `- Nutrition on target: ${compliance.onTarget} of ${compliance.judged} judged days (on target = calories within ` +
          "10 % of that day's target AND protein at least 90 % of it)",
      );
      lines.push(`- Compliance rate: ${compliancePercent}%`);
    }
  }
  lines.push("", "**Daily breakdown:**");
  const rows = (judged.length ? judged : days.map((d) => ({ day: d, target: null, status: null }))).filter((j) =>
    j.day.logged
  );
  if (rows.length === 0) lines.push("  (no meals logged)");
  for (const j of rows) {
    const d = j.day;
    const label = j.status === null ? null : STATUS_LABEL[j.status];
    lines.push(
      `  ${d.date}: ${r(d.calories)} kcal, ${r(d.protein)}g protein, ${r(d.carbs)}g carbs, ${r(d.fat)}g fat` +
        (label ? ` (${label})` : ""),
    );
  }

  return {
    daysLogged,
    completeDays: avg === null ? null : avg.days,
    avgCalories: avg === null ? null : r(avg.calories),
    avgProtein: avg === null ? null : r(avg.protein),
    avgCarbs: avg === null ? null : r(avg.carbs),
    avgFat: avg === null ? null : r(avg.fat),
    calorieTarget,
    proteinTarget,
    targetState,
    compliance,
    compliancePercent,
    calorieTargetText,
    proteinTargetText,
    weekSection: lines.join("\n"),
  };
}
