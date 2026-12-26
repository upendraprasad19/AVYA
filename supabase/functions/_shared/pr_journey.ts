/**
 * The one-line journey of an exercise, as the app's PR trend sheet prints it (rule 25, OI-603).
 *
 * App: `prJourneyLine(series, pr)` (lib/features/home/widgets/pr_trend_sheet.dart) over the FULL series
 * (`buildExercisePrSeries`, lib/features/train/services/exercise_pr_series.dart): the best value per workout day, in
 * the PR's unit, oldest first. Fewer than two days: no trend. Else
 *   `First log <d MMM>: <first day's best> · now <the standing PR>`
 * "now" is the PR itself (the record that stands), never the last day lifted. Both values are printed by the PR's
 * own formatter (`prValueLabel(value, pr)`): the PR's logging type and unit, never the first log's own.
 *
 * Never over a date window: the coach's tools used to compare the first and the latest event of the asked window and
 * say "down" after a dip while the app showed the record had risen.
 *
 * Fixture shared with the Dart test: `_shared/testdata/pr_journey_fixture.json`.
 */
import { formatPrValue, type PrBest, type ValuedLog } from "./pr_value.ts";

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

/** `prDayLabel`: `12 Nov` for `2026-11-12`; the input back when it is not a date. */
export function prDayLabel(day: string): string {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(day);
  if (!m) return day;
  const month = Number(m[2]);
  if (month < 1 || month > 12) return day;
  return `${Number(m[3])} ${MONTHS[month - 1]}`;
}

/**
 * The journey line for the exercise `nameKey` over `logs` (EVERY restored log of the exercise, all history, valued),
 * with `pr` its all-time PR. Null when there is no PR or fewer than two days with a value in the PR's unit.
 */
export function prJourneyNote(logs: ValuedLog[], nameKey: string, pr: PrBest | null): string | null {
  if (pr === null) return null;
  const bestOfDay = new Map<string, number>();
  for (const l of logs) {
    if (l.nameKey !== nameKey || l.value === null || l.value.unit !== pr.unit) continue;
    const cur = bestOfDay.get(l.day);
    if (cur === undefined || l.value.value > cur) bestOfDay.set(l.day, l.value.value);
  }
  if (bestOfDay.size < 2) return null;
  let firstDay: string | null = null;
  for (const day of bestOfDay.keys()) {
    if (firstDay === null || day < firstDay) firstDay = day;
  }
  const first = formatPrValue({ value: bestOfDay.get(firstDay!)!, loggingType: pr.loggingType, unit: pr.unit });
  return `First log ${prDayLabel(firstDay!)}: ${first} · now ${pr.text}`;
}
