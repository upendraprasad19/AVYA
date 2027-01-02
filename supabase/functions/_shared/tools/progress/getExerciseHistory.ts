import { z } from "npm:zod@3.25.76";
import type { ToolContext, ToolDefinition } from "../types.ts";
import { countLabel } from "../../count_label.ts";
import { istDatesEnding } from "../../exercise_day.ts";
import { numOrNull, intOrNull, bestOf, loadExerciseValues, mixedUnitsNote, type PrBest, prNameKey, type ValuedLog } from "../../pr_value.ts";
import { prJourneyNote } from "../../pr_journey.ts";
import { appPrFields } from "./getPRTimeline.ts";
import { volumeOfLog } from "../../set_rows.ts";
import { isAssistedLift, leastHelpKg } from "../../assisted_lift.ts";

// OI-538 Landing 4e-i-a (diagnose 4e1a7c): the sessions are the logs the app holds after its restore (one per workout
// day and name, `_shared/pr_value.ts`), each valued by the app's PR rule (kg, reps, time or km by type), never as a
// weight alone.

const schema = z.object({
  exerciseId: z.string().min(1).describe(
    "Exercise name (e.g. 'Bench Press', 'Squat'). Use the EXACT name as the snapshot shows it: planned exercises in current_plan_summary.weekly_sessions[].exercises[].name, logged today in today_workout.exercises[].name, or personal_records[].exercise.",
  ),
  weeks: z.number().int().min(1).max(52).describe(
    "How many weeks back to fetch (1-52). Use 4 for monthly progression, 12 for quarterly, 52 for yearly.",
  ),
});

type Args = z.infer<typeof schema>;

interface HistoryEntry {
  date: string; // YYYY-MM-DD
  weight_kg: number | null; // an assisted lift: the least help of its sets, null when they are not known
  total_reps: number; // cumulative reps across ALL sets of the session
  sets: number;
  is_pr: boolean;
  // OI-538 4e-ii-a1: the app's volume rule (sum of weight x reps over the session's sets, `volumeOfLog`); null when
  // the values could not be read (`pr_values_unavailable`).
  total_volume_kg: number | null;
  volume_estimated?: true; // no set rows: the summary row's weight x total reps
  value: number | null; // the session's PR value as the app values it, in `unit`
  unit: string | null; // kg | reps | sec | km
  text: string | null; // the app's own text for it
}

interface ExerciseHistoryResponse {
  exercise_id: string;
  weeks: number;
  total_sessions: number;
  pr_count: number;
  best_weight_kg: number | null; // weighted lifts only
  best_volume_kg: number | null;
  current_weight_kg: number | null; // Most recent log, weighted lifts only
  weight_change_kg: number | null; // Most recent - oldest, weighted lifts only
  /** The best session in the window (every session, flagged or not). */
  best_in_window_value: number | null;
  best_in_window_unit: string | null;
  best_in_window_text: string | null;
  best_in_window_date: string | null;
  /** The all-time PR the app shows for this exercise (Home's PR card). */
  pr_value: number | null;
  pr_unit: string | null;
  pr_text: string | null;
  pr_date: string | null;
  pr_values_unavailable?: true;
  history: HistoryEntry[]; // Chronological, oldest first
  notes: string[];
}

const ASSISTED_NOTE =
  "weight_kg on this lift is the machine's help in the hardest set: less help is harder, so a falling number is progress. It has no personal record.";

const WEIGHT_TYPES = new Set(["weight_reps", "weighted_bodyweight"]);

function isLoad(l: ValuedLog): boolean {
  const type = l.log.logging_type;
  return typeof type === "string" && WEIGHT_TYPES.has(type);
}

function windowBest(b: PrBest | null) {
  return {
    best_in_window_value: b?.value ?? null,
    best_in_window_unit: b?.unit ?? null,
    best_in_window_text: b?.text ?? null,
    best_in_window_date: b?.day ?? null,
  };
}

function volumeFields(log: Parameters<typeof volumeOfLog>[0], available: boolean) {
  if (!available) return { total_volume_kg: null };
  const v = volumeOfLog(log);
  return { total_volume_kg: Math.round(v.kg), ...(v.estimated ? { volume_estimated: true as const } : {}) };
}

async function handler(
  ctx: ToolContext,
  args: Args,
): Promise<ExerciseHistoryResponse> {
  const { sb, userId } = ctx;
  // Window = exactly `weeks * 7` IST dates ending today (B3), compared with each log's workout day.
  const dates = new Set(istDatesEnding(args.weeks * 7));
  const values = await loadExerciseValues(sb, userId, args.exerciseId);
  const data = values.logs
    .filter((l) => dates.has(l.day))
    .sort((x, y) => x.day < y.day ? -1 : x.day > y.day ? 1 : x.createdAt.localeCompare(y.createdAt));
  const unavailable = values.valuesAvailable ? {} : { pr_values_unavailable: true as const };
  const unavailableNote = "The session values could not be read just now: value, unit, text and volume are left empty.";

  // OI-603 (rule 25): the app's journey line, over ALL of the exercise's history (never the asked window), "now" the
  // standing PR. Null with no PR, fewer than two days, or values that could not be read.
  const journey = values.valuesAvailable ? prJourneyNote(values.logs, prNameKey(args.exerciseId), values.pr) : null;

  if (data.length === 0) {
    return {
      exercise_id: args.exerciseId,
      weeks: args.weeks,
      total_sessions: 0,
      pr_count: 0,
      best_weight_kg: null,
      best_volume_kg: null,
      current_weight_kg: null,
      weight_change_kg: null,
      ...windowBest(null),
      ...appPrFields(values.pr),
      ...unavailable,
      history: [],
      // B-pass B4: a cut read cannot say there is none; it says the history could not be read in full.
      notes: values.truncated
        ? [`The read limit was reached before every log of "${args.exerciseId}" was read: sessions in this window may exist that are not listed. Do not tell the user there are none.`]
        : [
          // OI-603: the app shows the journey line whatever range is picked. With a journey the exercise HAS history,
          // so the "check the spelling" advice would contradict it (B-pass F5).
          journey
            ? `No sessions of "${args.exerciseId}" in the last ${countLabel(args.weeks, "week")}; it was logged before that.`
            : `No history for "${args.exerciseId}" in the last ${countLabel(args.weeks, "week")}. Check the spelling against current_plan_summary.weekly_sessions[].exercises[].name or snapshot.personal_records[].exercise.`,
          ...(values.valuesAvailable ? [] : [unavailableNote]),
          ...(journey ? [journey] : []),
        ],
    };
  }

  const loadType = isLoad(data[data.length - 1]);
  // OI-731: the kilos of an assisted machine are its help, so neither the most nor a rise is progress.
  const assisted = loadType && isAssistedLift(args.exerciseId);
  const weighted = loadType && !assisted;
  const history: HistoryEntry[] = data.map((l) => {
    const w = assisted ? leastHelpKg(l.log.sets) : numOrNull(l.log.weight_kg) ?? 0;
    const reps = intOrNull(l.log.reps_completed) ?? 0;
    return {
      date: l.day,
      weight_kg: w,
      total_reps: reps,
      sets: l.setCount,
      is_pr: l.isPr,
      // OI-538 4e-ii-a1: the app's rule, the sum of weight x reps over the session's sets; a session with no set rows
      // falls back to weight x total reps, marked estimated; values that could not be read give null.
      ...volumeFields(l.log, values.valuesAvailable),
      value: l.value?.value ?? null,
      unit: l.value?.unit ?? null,
      text: l.text,
    };
  });

  const prCount = history.filter((h) => h.is_pr).length;
  // OI-761: a session of another type (reps, a hold) has no load, and its 0 kg is no start to count a rise from.
  const loads = history.filter((_, i) => isLoad(data[i]));
  const bestWeight = Math.max(...loads.map((h) => h.weight_kg ?? 0));
  const volumes = history.map((h) => h.total_volume_kg).filter((v): v is number => v !== null);
  const bestVolume = volumes.length > 0 ? Math.max(...volumes) : null;
  const currentWeight = history[history.length - 1].weight_kg;
  const weightChange = Number(((currentWeight ?? 0) - (loads[0]?.weight_kg ?? 0)).toFixed(2));
  const best = bestOf(data);

  const notes: string[] = [];
  if (!values.valuesAvailable) notes.push(unavailableNote);
  if (values.truncated) {
    notes.push("History was truncated at the read limit; some sessions may be missing (the read is not in date order).");
  }
  if (history.length === 1) {
    notes.push(
      `Only one logged session for "${args.exerciseId}" in this window — limited progression signal.`,
    );
  }
  const mixed = mixedUnitsNote(data);
  if (mixed) notes.push(mixed);
  if (journey) notes.push(journey);
  if (assisted) notes.push(ASSISTED_NOTE);

  return {
    exercise_id: args.exerciseId,
    weeks: args.weeks,
    total_sessions: history.length,
    pr_count: prCount,
    best_weight_kg: weighted ? bestWeight : null,
    best_volume_kg: bestVolume,
    current_weight_kg: loadType ? currentWeight : null,
    weight_change_kg: weighted ? weightChange : null,
    ...windowBest(best),
    ...appPrFields(values.pr),
    ...unavailable,
    history,
    notes,
  };
}

export const getExerciseHistoryTool: ToolDefinition<
  Args,
  ExerciseHistoryResponse
> = {
  name: "getExerciseHistory",
  family: "progress",
  kind: "read",
  // Free since OI-538 Landing 4e-iii (founder decision 1: exercise history is free).
  tier: "free",
  description:
    "Fetch the chronological progression of one specific exercise over the last N weeks (1-52). Returns each session's best weight, total reps across all sets, set count, PR flag and its value as the app values it (kg, reps, time or km by type; a ready text), the best in the window, the all-time PR the app shows (pr_text, pr_date), and the weight change for a weighted lift (total_volume_kg = sum of weight × reps over the session's sets; approximate when volume_estimated is true; null when the values could not be read). Use when the user asks 'how is my bench progressing?', 'show my squat over 3 months', 'what's my PR history on deadlift'. The user's snapshot lists up to 8 PRs, one value each — call this for full progression of a single lift.",
  schema,
  maxLatencyMs: 4000,
  handler,
};
