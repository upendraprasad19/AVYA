/**
 * The app's ONE workout-adherence rule, ported for the server (OI-538 Landing 4e-ii-b; plan
 * docs/plans/2026-12-01-coach-parity-l4.md "4e-ii-b normative spec"; founder ruling (c): one rule for the coach, the
 * pushes and the app).
 *
 * App: `WorkoutRepository.getWorkoutAdherence` over `_eligibleDaysBack(days, includeTodayIfCompleted: true)`
 * (lib/features/train/repositories/workout_repository.dart) with `classifyScheduleDay`
 * (lib/core/utils/schedule_day_eligibility.dart) and the anchor `_earliestUserAnchorKey`:
 *   - each IST day of the window reads the row the strip reads (`rowAsShown` = `getScheduleForDate`);
 *   - a day with no row, a `rest` / `off` type, a `rest` / `moved` / `dropped` status, reason `pre_onboarding`, or a
 *     `logged` row that is not completed is not counted; a `completed` status is completed; anything else is due;
 *   - today counts only once it is completed;
 *   - a day before the anchor (the smaller of the onboarding instant's IST date and the earliest workout-log date) is
 *     not counted;
 *   - rate = floor(completed * 100 / planned), and NO rate when nothing was planned (never 0 %).
 *
 * Fixture shared with the Dart test: `_shared/testdata/adherence_fixture.json`.
 */

import { addDaysToKey, type ScheduleDayRow } from "./schedule_rows.ts";
import { dartTryParseIstDate, rowAsShown } from "./strip_day.ts";

export type ScheduleDayKind = "excluded" | "pending" | "completed";

const EXCLUDED_STATUSES: ReadonlySet<string> = new Set(["rest", "moved", "dropped"]);

/** `isTrainingDayType`: any type but `rest` / `off` (a null type is training). */
function isTrainingDayType(type: string | null): boolean {
  return type !== "rest" && type !== "off";
}

/** Port of `classifyScheduleDay`. Pure and total. */
export function classifyScheduleDay(row: ScheduleDayRow | null | undefined): ScheduleDayKind {
  if (!row) return "excluded";
  if (!isTrainingDayType(row.type)) return "excluded";
  if (row.status !== null && EXCLUDED_STATUSES.has(row.status)) return "excluded";
  if (row.reason === "pre_onboarding") return "excluded";
  if (row.status === "completed") return "completed";
  if (row.type === "logged") return "excluded";
  return "pending";
}

const DAY_SHAPE = /^\d{4}-\d{2}-\d{2}/;

/**
 * Port of `_earliestUserAnchorKey`: the smaller of the IST date of `onboardingCompletedAt` (Dart `DateTime.tryParse`)
 * and the first ten characters of `earliestLogDate` when it starts with a date shape; null when neither.
 */
export function anchorKeyOf(onboardingCompletedAt: unknown, earliestLogDate: unknown): string | null {
  let earliest: string | null = null;
  const consider = (key: string | null) => {
    if (key === null) return;
    if (earliest === null || key < earliest) earliest = key;
  };
  if (typeof onboardingCompletedAt === "string") consider(dartTryParseIstDate(onboardingCompletedAt));
  if (typeof earliestLogDate === "string" && earliestLogDate.length >= 10 && DAY_SHAPE.test(earliestLogDate)) {
    consider(earliestLogDate.substring(0, 10));
  }
  return earliest;
}

/** What the cloud's `scheduled_workouts` rows say about one asked day (from `loadDayVetoes(..., { withCompletedAt })`). */
export interface CloudDay {
  /** Every status read for the day (null for a null status); empty or absent = nothing read. */
  statuses: ReadonlyArray<string | null>;
  /** The `completed_at` of the same rows, in the same order. */
  completedAts: ReadonlyArray<string | null>;
}

const CLOUD_EXCLUDING: ReadonlySet<string> = new Set(["rest", "moved", "dropped"]);

const EMPTY_ROW: ScheduleDayRow = {
  type: null,
  status: null,
  completed_at: null,
  reason: null,
  workout_name: null,
  template_id: null,
};

/**
 * The app's local row for a day the week row may not know yet (the week rows are pushed only with a plan push; the
 * fan-out pushes a day's status at once). Applied BEFORE `rowAsShown`, only to the days whose week row reads due and
 * to today:
 *   0. a week row whose own status is `moved` / `dropped`: kept (it reads absent; never turned into a completion);
 *   1. every cloud row reads `completed` and the week row's own status is not `completed`: the week row (or an empty
 *      training row) completed, with the first cloud `completed_at` that falls on an IST day before `dateKey` (so
 *      `rowAsShown` demotes it, as the app does a day completed early), else none (completed);
 *   2. every cloud status is `rest`, `moved` or `dropped`: the week row with that status (not counted);
 *   3. else the week row.
 * Never louder than the app: a cloud completion is counted only where the app's own row would read completed.
 */
export function overlayVetoes(
  row: ScheduleDayRow | null | undefined,
  dateKey: string,
  cloud: CloudDay | undefined,
): ScheduleDayRow | null {
  const base = row ?? null;
  if (!cloud || cloud.statuses.length === 0) return base;
  const s = cloud.statuses;
  // A week row moved or dropped away from this day is not the app's row for it (round 4, 66-F3): kept as is.
  if (base !== null && base.status !== null && (base.status === "moved" || base.status === "dropped")) return base;
  if (s.every((x) => x === "completed") && base?.status !== "completed") {
    let early: string | null = null;
    for (const c of cloud.completedAts) {
      if (typeof c !== "string") continue;
      const k = dartTryParseIstDate(c);
      if (k !== null && k < dateKey) {
        early = c;
        break;
      }
    }
    return { ...(base ?? EMPTY_ROW), status: "completed", completed_at: early };
  }
  if (s.every((x) => x !== null && CLOUD_EXCLUDING.has(x))) {
    return { ...(base ?? EMPTY_ROW), status: s[0] };
  }
  return base;
}

export interface Adherence {
  planned: number;
  completed: number;
  /** Absent when `planned` is 0. */
  ratePercent?: number;
}

/**
 * The days whose cloud statuses the overlay needs: every date `fromIST .. todayIST` whose week row reads due after
 * `rowAsShown`, plus today. At most the window's length.
 */
export function daysToAsk(
  rows: ReadonlyMap<string, ScheduleDayRow> | undefined,
  fromIST: string,
  todayIST: string,
): string[] {
  const out: string[] = [];
  for (let d = fromIST; d <= todayIST; d = addDaysToKey(d, 1)) {
    if (d === todayIST || classifyScheduleDay(rowAsShown(rows?.get(d), d)) === "pending") out.push(d);
  }
  return out;
}

/**
 * Port of `getWorkoutAdherence` over the IST dates `fromIST .. todayIST` (the app's `days` = the number of dates
 * before today). `rows`: IST date key -> the stored week-row day (extra keys are ignored). `cloud` (optional): the
 * asked days' cloud rows (`daysToAsk`), applied through `overlayVetoes` to those days only.
 */
export function workoutAdherence(
  rows: ReadonlyMap<string, ScheduleDayRow> | undefined,
  anchorKey: string | null,
  fromIST: string,
  todayIST: string,
  cloud?: ReadonlyMap<string, CloudDay>,
): Adherence {
  let planned = 0;
  let completed = 0;
  for (let d = fromIST; d <= todayIST; d = addDaysToKey(d, 1)) {
    const raw = rows?.get(d);
    let kind = classifyScheduleDay(rowAsShown(raw, d));
    if (cloud !== undefined && (kind === "pending" || d === todayIST)) {
      kind = classifyScheduleDay(rowAsShown(overlayVetoes(raw, d, cloud.get(d)), d));
    }
    if (kind === "excluded") continue;
    if (d === todayIST && kind !== "completed") continue;
    if (anchorKey !== null && d < anchorKey) continue;
    planned++;
    if (kind === "completed") completed++;
  }
  return planned > 0 ? { planned, completed, ratePercent: Math.floor((completed * 100) / planned) } : { planned, completed };
}
