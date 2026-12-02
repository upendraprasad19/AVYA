// i-see-you-callout/pr_moment.ts — OI-538 Landing 4e-i-a (diagnose 4e1a7c).
//
// The "PR after bad sleep" callout names a PR by the app's own value text (`_shared/pr_value.ts`): the FIRST of the
// recent PRs (newest first, `recentLivePrs`) whose value can be read gives the moment; none valued -> null (no moment,
// never a weight guessed from the row). One load per distinct exercise, in order, stopping at the first valued.

import { resolveDay } from "../_shared/exercise_day.ts";
import { type ExerciseValues, prNameKey } from "../_shared/pr_value.ts";

export interface RecentPrRow {
  user_id?: string | null;
  exercise_id?: string | null;
  exercise_name?: string | null;
  workout_log_id?: string | null;
  completed_at?: string | null;
}

export type PrLoader = (userId: string, exerciseId: string) => Promise<ExerciseValues>;

/** The first recent PR with a value: the row and its text; null when none can be stated. */
export async function firstValuedPr<T extends RecentPrRow>(
  userId: string,
  prs: readonly T[],
  dayMap: Map<string, string>,
  load: PrLoader,
): Promise<{ row: T; text: string } | null> {
  const loaded = new Map<string, ExerciseValues | null>();
  for (const row of prs) {
    const exerciseId = row.exercise_id ?? row.exercise_name ?? "";
    const key = prNameKey(exerciseId);
    if (key === "") continue;
    if (!loaded.has(key)) {
      try {
        loaded.set(key, await load(userId, exerciseId));
      } catch {
        loaded.set(key, null);
      }
    }
    const values = loaded.get(key);
    if (!values || !values.valuesAvailable) continue;
    const day = resolveDay(row, dayMap);
    const nameKey = prNameKey(row.exercise_name ?? row.exercise_id);
    const log = values.logs.find((l) => l.day === day && l.nameKey === nameKey);
    if (log?.text) return { row, text: log.text };
  }
  return null;
}
