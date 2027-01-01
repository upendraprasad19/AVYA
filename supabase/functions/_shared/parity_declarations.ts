// OI-538 Landing 3d-iii: the tool texts that name what the app sends.
// The tool files hold the ON text (the declarations the coach sees today);
// with DISABLE_COACH_PARITY_TEXT_RULES=true, runToolLoop calls
// applyParityDeclarations(decls, false), which maps each entry below back to
// its pre-3d-iii text (PARITY_TOOL_OLD in parity_text_legacy.ts, same ids)
// on the OUTPUT of toolToFunctionDeclaration. Every entry matches exactly
// once in both states (parity_text_rules_test.ts). No entry names
// scheduleTemplate, and the one logMealByText entry (OI-601) names a clause
// applyWriteClaimDescriptions does not rewrite (that function rewrites those
// two tools before the declarations are built).

import type { GeminiFunctionDeclaration, GeminiSchema } from "./tools/zodToGemini.ts";
import { PARITY_TOOL_OLD } from "./parity_text_legacy.ts";

/**
 * `path` is `description` (the declaration's description, the
 * "WHEN TO USE" hint included) or a dotted property path; an array hop is
 * implicit (`days.exercises.exerciseId` = parameters.properties.days.items
 * .properties.exercises.items.properties.exerciseId.description).
 */
export interface ParityToolText {
  id: string;
  tool: string;
  path: string;
  new: string;
}

export const PARITY_TOOL_TEXTS: ReadonlyArray<ParityToolText> = [
  // OI-693: the tool takes a duration and a distance. Sentence-level rows (the rest of each text is unchanged).
  { id: "logSet.description", tool: "logSet", path: "description", new:
    "Log a completed exercise (sets × reps × weight, or a duration and/or a distance for a timed or cardio exercise)." },
  { id: "logSet.reps", tool: "logSet", path: "reps", new:
    "Repetitions per set; omit for a timed or cardio log." },
  { id: "logSet.exerciseId", tool: "logSet", path: "exerciseId", new:
    "The exercise being logged: its exact name as the snapshot shows it (a planned exercise: current_plan_summary.weekly_sessions[].exercises[].name; a custom exercise: custom_exercises[].name), or a custom exercise's id." },
  { id: "swapExercise.exerciseId", tool: "swapExercise", path: "exerciseId", new:
    "The exercise in today's workout to replace: its exact name as the snapshot shows it (today's planned exercises are current_plan_summary.weekly_sessions[].exercises[].name, in the session whose dates include today)." },
  { id: "swapExercise.newExerciseId", tool: "swapExercise", path: "newExerciseId", new:
    "The replacement exercise: its exact name (a library exercise the user names, or custom_exercises[].name), or a custom exercise's id. It must exist in the user's exercise library (built-in or custom)." },
  { id: "swapExercise.description", tool: "swapExercise", path: "description", new:
    "Name each exercise exactly as the snapshot shows it, or as the user named a library exercise — never invent one." },
  // Web check O9: named by what it trains.
  { id: "createCustomTemplate.name", tool: "createCustomTemplate", path: "name", new:
    "Name of the split, by what it trains (e.g. 'Upper Body Strength', 'Push Pull Legs'), never the user's name, a date or 'Custom'; if the user gives a name, use theirs." },
  { id: "createCustomTemplate.exerciseId", tool: "createCustomTemplate", path: "days.exercises.exerciseId", new:
    "The exercise: its exact name as the snapshot shows it (planned: `current_plan_summary.weekly_sessions[].exercises[].name`; custom: `custom_exercises[].name`) or a library exercise the user named, or a custom exercise's id. Never invent one." },
  { id: "createCustomTemplate.exerciseName", tool: "createCustomTemplate", path: "days.exercises.exerciseName", new:
    "Display name: the exercise's exact name." },
  // OI-538 Landing 3d-v: one confirming question, never the (a)..(d) checklist
  // (the chat suffix bans a checklist; the manual bans asking what the app knows).
  { id: "createCustomTemplate.askOnce", tool: "createCustomTemplate", path: "description", new:
    "Before calling, confirm in ONE short question what you will build: the equipment and days per week the snapshot shows, plus the session length and focus if the user has not said them (for example 'Gym, 4 days a week; how long per session?'). If the user has said, or the snapshot shows, all four, call it without asking. Never a list of separate questions." },
  { id: "createCustomTemplate.description", tool: "createCustomTemplate", path: "description", new:
    "Name each exercise exactly as the snapshot shows it (planned: `current_plan_summary.weekly_sessions[].exercises[].name`; custom: `custom_exercises[].name` or its id) or as the user named a library exercise — never invent one." },
  { id: "createCustomExercise.description", tool: "createCustomExercise", path: "description", new:
    "Use when the user wants an exercise that is not in custom_exercises and that the app does not have (a swap or log by that name was refused as not in the exercise library, or the user says the app lacks it)" },
  { id: "suggestMeal.remainingKcal", tool: "suggestMeal", path: "remainingKcal", new:
    "Calorie budget for this meal (50-3000 kcal): snapshot.daily_targets.calories minus snapshot.today_nutrition.calories_logged. When snapshot.targets_are_default is true there is no target: ask, or use the user's own number. If the result is under 50, the user has reached the target: say so instead of calling this tool." },
  { id: "getExerciseHistory.exerciseId", tool: "getExerciseHistory", path: "exerciseId", new:
    "Exercise name (e.g. 'Bench Press', 'Squat'). Use the EXACT name as the snapshot shows it: planned exercises in current_plan_summary.weekly_sessions[].exercises[].name, logged today in today_workout.exercises[].name, or personal_records[].exercise." },
  { id: "getExerciseHistory.description", tool: "getExerciseHistory", path: "description", new:
    "The user's snapshot lists up to 8 PRs, one value each" },
  { id: "getNutritionHistory.description", tool: "getNutritionHistory", path: "description", new:
    "today's data is in your snapshot under meals_today and today_nutrition (calories_logged, protein_g, carbs_g, fat_g)." },
  { id: "getNutritionHistory.selectionHints", tool: "getNutritionHistory", path: "description", new:
    "For today, read meals_today and today_nutrition directly from the snapshot." },  // OI-538 Landing 4c: the History status per day and averages over complete days (the app's rule).
  { id: "getNutritionHistory.completeDays", tool: "getNutritionHistory", path: "description", new:
    "Returns nutrition data for a PAST date range, judged as the app's Nutrition History judges it: each day's status (onTarget, lowProtein, under, over, logged, partial) and averages over complete days only. Quote those averages, never a sum divided by logged days." },
  // OI-538 Landing 4e-ii-b: the app's adherence (planned training days, completed, floor rate, absent at 0 planned).
  { id: "getProgressSummary.adherence", tool: "getProgressSummary", path: "description", new:
    "planned training days in the period and how many were completed, with adherence_pct (the app's own count: rest days, moved or dropped days, days before the user joined, and today until it is done are not counted; no adherence_pct means nothing was planned, never 0 %; adherence_unavailable means it could not be read, so say so), workout_days_logged (days the user logged any workout, planned or not)" },
  { id: "getProgressSummary.completeDays", tool: "getProgressSummary", path: "description", new:
    "total volume lifted (sum of weight × reps over every set; call it approximate when volume_estimated is true; when volume_unavailable is true say it could not be read, never 0), weight change (weight_change_text: the last weigh-in in the period minus the last one before it, or first to last when there is none, as Nutrition History computes it; weight_change_since names the earlier day: say that day when you quote the change; a dash means no change can be stated), average calories over complete days only (as the app's Nutrition History judges them; quote that, never a sum divided by logged days), days nutrition was logged" },
  { id: "getNutritionHistory.aggregation", tool: "getNutritionHistory", path: "aggregation", new:
    "per_day returns one row per logged date with totals, the day's status and items (items only for ranges up to 31 days; longer ranges return per-day totals without items); total returns a single aggregate over the range. Both return the averages over complete days and how many complete days hit the target." },
  // OI-538 Landing 4b-ii-b: the ladder with each rung's gates, no time estimate (the snapshot holds the next rank's).
  { id: "getPromotionStatus.description", tool: "getPromotionStatus", path: "description", new:
    "Returns the whole rank ladder: each rung's gates with the user's own current values, which rungs are achieved, and the next rank's name. It gives NO time estimate: the next rank's time, open gates and binding constraint are in the snapshot (next_rank, eta_next_promotion), and the app gives a time for no other rank. Call when the user asks about ranks beyond the next one, e.g. 'how do I reach Lt Cdr?', 'what does Captain take?', 'show me the full ladder'. For the next rank alone, read the snapshot." },
  { id: "getPromotionStatus.scenarioCadence", tool: "getPromotionStatus", path: "scenario_cadence", new:
    "Ignored. Rank times do not depend on training cadence: the app gives a time only for the next rank, in the snapshot." },
  // OI-538 Landing 4e-i-a: each PR valued as the app values it (`_shared/pr_value.ts`), never a weight alone.
  { id: "getPRTimeline.description", tool: "getPRTimeline", path: "description", new:
    "Returns up to 50 PRs newest-first, each valued as the app values it (kg for a weighted lift; reps, time or km by the exercise's type; a ready text), the best in the range, the all-time PR the app shows (pr_text, pr_date) and a trend note." },
  { id: "getExerciseHistory.values", tool: "getExerciseHistory", path: "description", new:
    "Returns each session's best weight, total reps across all sets, set count, PR flag and its value as the app values it (kg, reps, time or km by type; a ready text), the best in the window, the all-time PR the app shows (pr_text, pr_date), and the weight change for a weighted lift (total_volume_kg = sum of weight × reps over the session's sets; approximate when volume_estimated is true; null when the values could not be read)." },
  // OI-538 Landing 4e-iii: the app's own cues (`_shared/exercise_cues.ts`), found by the app's name or alias only.
  { id: "getFormCues.description", tool: "getFormCues", path: "description", new:
    "Returns the app's own form cues for a named exercise: coaching cues, common mistakes, breathing cue and warm-up (what the app's form panel shows), plus instructions, target muscles, difficulty level, and logging type. Call when the user asks how to do an exercise, requests a form check, asks 'what should I focus on for X', or asks about technique, breathing, or mistakes to avoid. When matched_via is 'alias', tell the user which exercise's cues you are giving (exercise_name). When breathing_cue or warmup_protocol is null, none is saved: do not invent one." },
  // OI-403: the app's injury swap reads the library's injury tags too.
  { id: "modifyWorkoutForInjury.description", tool: "modifyWorkoutForInjury", path: "description", new:
    "swaps exercises that load the affected body part, and those marked unsafe for that injury, for safe substitutes" },
  // OI-767: "mera knee pain bhool jao" opened the card that changes the workouts.
  { id: "modifyWorkoutForInjury.whenNot", tool: "modifyWorkoutForInjury", path: "description", new:
    "'pulled my hamstring'). NOT when they only ask you to forget an injury or a pain, or say that it is over." },
  // OI-600: the app's injury swap planner does not read severity, so the text says it changes no swap.
  { id: "modifyWorkoutForInjury.severity", tool: "modifyWorkoutForInjury", path: "severity", new:
    "How bad the user says it is. It does NOT change the swaps: mild, moderate and severe get the same swap list, so never say otherwise. When severe, also tell the user to rest that area and see a doctor before training it." },
  { id: "getFormCues.exercise_name", tool: "getFormCues", path: "exercise_name", new:
    "The exercise's name as the app shows it, or another name the library lists for it (e.g. 'Bench Press', 'Romanian Deadlift', 'Pull Up'). Use the name from the user's workout if available." },
  // OI-601: suggestMeal exists (PRO), so the text no longer says it is "coming later". This row and
  // applyWriteClaimDescriptions never touch the same span of the description (parity_text_rules_test.ts).
  { id: "logMealByText.suggestMeal", tool: "logMealByText", path: "description", new:
    "(the suggestMeal tool answers that, when it is offered)" },
  // OI-604: a name is 1 to 60 characters, the app's rule (_shared/custom_name_rules.ts).
  { id: "createCustomExercise.name", tool: "createCustomExercise", path: "name", new:
    "Display name for the new exercise. 1-60 chars." },
];

/** The schema node a dotted property path names (null when absent). */
export function parityPathNode(decl: GeminiFunctionDeclaration, path: string): GeminiSchema | null {
  let node: GeminiSchema | undefined = decl.parameters;
  for (const seg of path.split(".")) {
    if (node?.type === "ARRAY") node = node.items;
    node = node?.properties?.[seg];
    if (!node) return null;
  }
  return node ?? null;
}

/**
 * The declarations with the parity texts ON (unchanged: the tool files hold
 * the ON text) or OFF (each entry's text mapped back, on a copy). An entry
 * whose text is not found is left alone; the test asserts every entry
 * matches exactly once.
 */
export function applyParityDeclarations(
  decls: GeminiFunctionDeclaration[],
  on: boolean,
): GeminiFunctionDeclaration[] {
  if (on) return decls;
  return decls.map((d) => {
    const rows = PARITY_TOOL_TEXTS.filter((r) => r.tool === d.name);
    if (rows.length === 0) return d;
    const copy = structuredClone(d);
    for (const r of rows) {
      const old = PARITY_TOOL_OLD[r.id];
      if (r.path === "description") {
        copy.description = copy.description.split(r.new).join(old);
      } else {
        const node = parityPathNode(copy, r.path);
        if (node?.description) node.description = node.description.split(r.new).join(old);
      }
    }
    return copy;
  });
}
