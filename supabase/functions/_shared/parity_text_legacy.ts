// OI-538 Landing 3d-iii: every OFF string of the parity text rules, in one
// module. The texts the coach reads today (ON) live where they are used
// (captain_manual.ts, ai_proxy_prompt_parts.ts, the tool files); this file
// holds only what DISABLE_COACH_PARITY_TEXT_RULES=true maps them back to, so
// the forcing test (test/contracts/server_text_snapshot_paths_test.dart),
// which checks every snapshot path the ON texts name, never reads an old,
// wrong path. Its only importers are captain_manual.ts,
// ai_proxy_prompt_parts.ts and parity_declarations.ts (pinned by
// parity_text_rules_test.ts; 3d-v adds its own).
//
// Every string here is the pre-3d-iii text byte for byte; the goldens in
// testdata/parity_texts_pre_3d_iii.json (captured at db5ca20c) prove it.

import { PRO_CHAT_DAILY_CAP, FREE_CHAT_DAILY_CAP } from "./ai_limits.ts";

/** The ONE reader of the switch: exactly "true" turns the parity texts off. */
export function isParityTextRulesDisabled(): boolean {
  return Deno.env.get("DISABLE_COACH_PARITY_TEXT_RULES") === "true";
}

/** The manual's pre-3d-iii strings, keyed like PARITY_MANUAL_NEW. */
export const PARITY_MANUAL_OLD = {
  price:
    `- PRO: ₹349/month or ₹2,999/year — dedicated coaching and higher limits (${PRO_CHAT_DAILY_CAP} messages/day). PRO is NOT unlimited: never say "unlimited".\n`,
  voice: "combined\n- Voice notes to coach\n- Morning brief",
  usage: "- Surface features they would actually use based on snapshot.usage stats\n",
  makeTheCall: `- Phrase: "Make the call when you're ready. I'm not selling."\n`,
  capNote:
    `- "Free tier — ${FREE_CHAT_DAILY_CAP} messages today, you're at 6. PRO raises that to ${PRO_CHAT_DAILY_CAP} a day, ₹349. Otherwise, what's the question?"\n`,
  protein: "protein delivery (snapshot.nutrition_trend_7d.protein_avg vs target)",
  inferFrom: "snapshot (cadence, weight_trend, today_workout, nutrition_trend_7d) and convert",
  todayNutrition:
    "PROVIDED IN YOUR SNAPSHOT under\n`meals_today`, `calories_consumed_today`, `protein_today`,\n`carbs_today`, `fat_today`. When",
  // A pure addition: OFF removes the new passage (its `old` is empty).
  whatTheAppSends: "",
} as const;

/** ai-proxy's pre-3d-iii anti-fabrication rule (Bug C), byte for byte. */
export const ANTI_FABRICATION_RULE_OLD = `
IMPORTANT — Anti-fabrication rule:
Do NOT invent statistics. NEVER cite percentages, averages, frequencies,
or trends about the user's missed workouts, skipped days, attendance
patterns, or behavior unless the snapshot's "recent_logs",
"coach_notices", "nutrition_trend_7d", or "meals_today" actually contains
data supporting that claim. If asked about behavior with insufficient
data, say so honestly: "I don't have enough data on your Monday pattern
yet" — never make up a number.
`;

/** The tool texts' pre-3d-iii strings, keyed like PARITY_TOOL_TEXTS' ids. */
export const PARITY_TOOL_OLD: Readonly<Record<string, string>> = {
  "logSet.exerciseId":
    "ID of the exercise being logged. From snapshot.today_workout.exercises[].id or snapshot.custom_exercises[].id.",
  "swapExercise.exerciseId":
    "ID of the exercise currently in today's workout to be replaced. Get this from the user's snapshot.today_workout.exercises[].id.",
  "swapExercise.newExerciseId":
    "ID of the replacement exercise. Must exist in the user's exercise library (built-in or custom). Get IDs from snapshot.today_workout.exercises or snapshot.custom_exercises.",
  "swapExercise.description":
    "Always reference real exercise IDs from the user's snapshot — never invent IDs.",
  "createCustomTemplate.exerciseId":
    "Exercise ID. Use the exact `exercise_id` from `snapshot.today_workout.exercises[]` OR `snapshot.custom_exercises[]` for user-created customs. Never invent IDs.",
  "createCustomTemplate.exerciseName":
    "Display name (must match the exerciseId's actual name in the user's library).",
  "createCustomTemplate.description":
    "Reference existing exercise IDs from `snapshot.today_workout.exercises[].exercise_id` or `snapshot.custom_exercises[].id` — never invent IDs.",
  "createCustomExercise.description":
    "Use after the user mentions an exercise that's NOT in their snapshot's exercise list or custom_exercises list",
  "suggestMeal.remainingKcal":
    "Calorie budget for this meal (50-3000 kcal). Get this from the user's snapshot.today_nutrition.remaining_calories or similar.",
  "getExerciseHistory.exerciseId":
    "Exercise name (e.g. 'Bench Press', 'Squat'). Use the EXACT name from snapshot.today_workout.exercises[].name or snapshot.personal_records keys.",
  "getExerciseHistory.description":
    "The user's snapshot has top-5 PRs only",
  "getNutritionHistory.description":
    "today's data is in your snapshot under meals_today / calories_consumed_today / protein_today.",
  "getNutritionHistory.selectionHints":
    "For today, read meals_today / calories_consumed_today / protein_today directly from snapshot.",
};
