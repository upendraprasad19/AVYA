// supabase/functions/_shared/tools/progress/getPRTimeline.ts
//
// Captain coach tool: returns dated PR progression for a specific exercise.
// Closes audit P1 G-10 (PR timing) + temporal-query stress test S3.x.
//
// Source: APK Test #4 Plan C / C7. OI-538 Landing 4e-i-a (diagnose 4e1a7c): each PR is valued by the app's rule over
// the logs the app holds after its restore (`_shared/pr_value.ts`), never as a weight.

import { z } from "npm:zod@3.25.76";
import { ISO_DATE, isRealCalendarDate, REAL_DATE_MESSAGE } from "../iso_date.ts";
import type { ToolContext, ToolDefinition } from "../types.ts";
import { istDateStr } from "../../ist_date.ts";
import { bestOf, loadExerciseValues, type PrBest, type ValuedLog } from "../../pr_value.ts";

/** PRs returned at most; `pr_count` still counts every live PR in range. */
const MAX_PRS = 50;

const schema = z.object({
  exerciseId: z.string().min(1).describe(
    "Exercise name (e.g. 'Bench Press', 'Deadlift'). Matched case-insensitively against workout_log_exercises.exercise_id.",
  ),
  from: z
    .string()
    .regex(ISO_DATE, "must be YYYY-MM-DD")
    .refine(isRealCalendarDate, { message: REAL_DATE_MESSAGE })
    .optional()
    .describe(
      "Optional IST date (YYYY-MM-DD). Earliest workout DAY to include. Default: beginning of time (all history).",
    ),
  to: z
    .string()
    .regex(ISO_DATE, "must be YYYY-MM-DD")
    .refine(isRealCalendarDate, { message: REAL_DATE_MESSAGE })
    .optional()
    .describe(
      "Optional IST date (YYYY-MM-DD). Latest workout DAY to include. Default: today.",
    ),
});

type Args = z.infer<typeof schema>;

/** One PR event, valued as the app values it (OI-538 4e-i-a: `_shared/pr_value.ts`). */
interface PREvent {
  date: string; // YYYY-MM-DD, the workout day
  value: number | null; // in `unit`; null when the row has no positive value or values are unavailable
  unit: string | null; // kg | reps | sec | km
  text: string | null; // the app's own text ("82.5 kg", "20 reps", "1m 30s", "12.5 min", "5.0 km")
  sets: number; // completed sets
}

interface GetPRTimelineResponse {
  exercise_id: string;
  from: string | null;
  to: string | null;
  pr_count: number;
  first_pr_date: string | null;
  latest_pr_date: string | null;
  /** The best of every PR in the range (not only the 50 listed). */
  best_in_range_value: number | null;
  best_in_range_unit: string | null;
  best_in_range_text: string | null;
  best_in_range_date: string | null;
  /** The all-time PR the app shows for this exercise (Home's PR card). */
  pr_value: number | null;
  pr_unit: string | null;
  pr_text: string | null;
  pr_date: string | null;
  pr_values_unavailable?: true;
  truncated: boolean; // true when more than 50 PRs exist (only the 50 most recent are listed) or the read was cut
  prs: PREvent[]; // Most recent first
  notes: string[];
}

/**
 * One note on the trend over `events` (chronological) in `unit` only: first -> latest, up / down / unchanged; none
 * with fewer than two valued events in that unit. Shared with getExerciseHistory.
 */
export function progressionNote(events: Array<{ date: string; value: { value: number; unit: string } | null; text: string | null }>, unit: string | null): string | null {
  if (unit === null) return null;
  const valued = events.filter((e) => e.value !== null && e.value.unit === unit);
  if (valued.length < 2) return null;
  const first = valued[0];
  const latest = valued[valued.length - 1];
  const a = first.value!.value;
  const b = latest.value!.value;
  const dir = b > a ? "up" : b < a ? "down" : "unchanged";
  return `Progression: ${first.text} (${first.date}) to ${latest.text} (${latest.date}), ${dir}.`;
}

function rangeBest(b: PrBest | null) {
  return {
    best_in_range_value: b?.value ?? null,
    best_in_range_unit: b?.unit ?? null,
    best_in_range_text: b?.text ?? null,
    best_in_range_date: b?.day ?? null,
  };
}

/** The app's all-time PR (`loadAllExercisePRs`) as response fields; shared with getExerciseHistory. */
export function appPrFields(b: PrBest | null) {
  return { pr_value: b?.value ?? null, pr_unit: b?.unit ?? null, pr_text: b?.text ?? null, pr_date: b?.day ?? null };
}

async function handler(
  ctx: ToolContext,
  args: Args,
): Promise<GetPRTimelineResponse> {
  const { sb, userId } = ctx;
  const name = args.exerciseId.trim();

  // Per docs/architecture/ai.md: exercise_id is the stable identity (= exercise_name). The exercise's logs over all
  // history, as the app holds them after its restore (one per workout day and name), valued by the app's rule.
  // `from` / `to` are IST dates compared with each log's workout day (an edited old log keeps its own date).
  const values = await loadExerciseValues(sb, userId, name);
  const to = args.to ?? istDateStr();
  const live: ValuedLog[] = values.logs
    .filter((l) => l.isPr && (!args.from || l.day >= args.from) && l.day <= to)
    .sort((a, z) => a.day !== z.day ? (a.day < z.day ? 1 : -1) : z.createdAt.localeCompare(a.createdAt));

  const unavailable = values.valuesAvailable ? {} : { pr_values_unavailable: true as const };
  const unavailableNote = "The PR values could not be read just now: dates and set counts are listed without values.";

  if (live.length === 0) {
    return {
      exercise_id: name,
      from: args.from ?? null,
      to: args.to ?? null,
      pr_count: 0,
      first_pr_date: null,
      latest_pr_date: null,
      ...rangeBest(null),
      ...appPrFields(values.pr),
      ...unavailable,
      truncated: values.truncated,
      prs: [],
      // B-pass B4: a cut read cannot say there are none; it says the history could not be read in full.
      notes: values.truncated
        ? [`The read limit was reached before every log of "${name}" was read: PRs may exist that are not listed. Do not tell the user there are none.`]
        : [
          `No PR records found for "${name}"${args.from || args.to ? " in the specified date range" : ""}. Check the exercise name against snapshot.personal_records[].exercise or try getExerciseHistory to see all logged sets.`,
          ...(values.valuesAvailable ? [] : [unavailableNote]),
        ],
    };
  }

  const toEvent = (l: ValuedLog): PREvent => ({
    date: l.day,
    value: l.value?.value ?? null,
    unit: l.value?.unit ?? null,
    text: l.text,
    sets: l.setCount,
  });
  const allCount = live.length;
  const allFirst = live[live.length - 1].day;
  const prs: PREvent[] = live.slice(0, MAX_PRS).map(toEvent);
  const truncated = allCount > MAX_PRS || values.truncated;
  const best = bestOf(live);

  const notes: string[] = [];
  if (!values.valuesAvailable) notes.push(unavailableNote);
  if (truncated) {
    notes.push(
      `Showing the ${prs.length} most recent of ${allCount} PRs${values.truncated ? " (read limit reached; some history may be missing)" : ""}; pr_count and first_pr_date cover every PR found.`,
    );
  }
  if (allCount === 1) {
    notes.push(`Only one PR on record for "${name}". Not enough data for trend analysis.`);
  }
  const trend = progressionNote(
    [...live].reverse().map((l) => ({ date: l.day, value: l.value, text: l.text })),
    best?.unit ?? null,
  );
  if (trend) notes.push(trend);

  return {
    exercise_id: name,
    from: args.from ?? null,
    to: args.to ?? null,
    pr_count: allCount,
    first_pr_date: allFirst,
    latest_pr_date: prs[0].date,
    ...rangeBest(best),
    ...appPrFields(values.pr),
    ...unavailable,
    truncated,
    prs,
    notes,
  };
}

export const getPRTimelineTool: ToolDefinition<Args, GetPRTimelineResponse> = {
  name: "getPRTimeline",
  family: "progress",
  kind: "read",
  tier: "free",
  description:
    "Returns the dated personal-record (PR) progression for a specific exercise. Call when the user asks about PR history, 'when did I last hit a PR', 'show my deadlift PRs over the last year', 'what was my bench PR in March'. Lists only PR rows. Supports optional from/to workout-day range (IST, YYYY-MM-DD). Returns up to 50 PRs newest-first, each valued as the app values it (kg for a weighted lift; reps, time or km by the exercise's type; a ready text), the best in the range, the all-time PR the app shows (pr_text, pr_date) and a trend note. Use getExerciseHistory for all logged sessions including non-PRs.",
  schema,
  maxLatencyMs: 4000,
  handler,
};
