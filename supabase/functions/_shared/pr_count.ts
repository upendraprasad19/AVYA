/**
 * How many PRs a set of exercise-log rows holds, counted the way the app counts them (rule 25, OI-602).
 *
 * App: `prFlagsOf` (lib/features/train/services/exercise_pr_flags.dart) flags one row per exercise name, workout day
 * and unit (OI-761), and every PR count the app shows is one per name and day (`countPrDays`: the coach snapshot's
 * `total_prs`, the badges). The cloud flag `workout_log_exercises.is_pr` is that rule's answer, stamped by the exercise-log push.
 *
 * So the count is the number of DISTINCT (name key, day) pairs among the flagged rows, also where the cloud holds two
 * flagged rows of one name and day.
 * A flagged row with no resolved day is not counted (the app never flags an undated row).
 *
 * Fixture shared with the Dart test: `_shared/testdata/pr_count_fixture.json`.
 */
export interface PrCountRow {
  isPr: boolean;
  /** `prNameKey` of the row's exercise name. */
  nameKey: string;
  /** The row's resolved workout day (`yyyy-MM-dd`), null when it has none. */
  day: string | null;
}

export function countPrRows(rows: Iterable<PrCountRow>): number {
  const seen = new Set<string>();
  for (const r of rows) {
    if (!r.isPr || r.day === null) continue;
    seen.add(`${r.day}\u0000${r.nameKey}`);
  }
  return seen.size;
}
