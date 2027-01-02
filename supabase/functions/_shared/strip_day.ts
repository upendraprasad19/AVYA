/**
 * The app's week-strip day rule, ported for the server jobs (OI-538 Landing 4a, plan
 * docs/plans/2026-12-01-coach-parity-l4.md; founder ruling (c): the coach, the pushes and the app follow one rule).
 *
 * The app draws a day on Home's strip from the row `WorkoutScheduleService.getScheduleForDate` returns and
 * `calendarDayStatusOf` (lib/core/utils/calendar_day_status.dart). This file ports the three steps, in order:
 *
 *   1. `getScheduleRowForDate` (workout_schedule_read_service.dart): a `completed` row whose `completed_at` parses
 *      (Dart `DateTime.tryParse`) to an IST date EARLIER than the row's date reads as `planned` with no
 *      `completed_at` (a day completed early for a later date is not done yet);
 *   2. `getScheduleForDate`: a terminal row (`moved` / `dropped`) reads as absent;
 *   3. `calendarDayStatusOf` with `isPast = date < today`, `isToday = date == today` (IST date keys), and the
 *      training types of `PlanEngineFlags.isRestDayConsideringLogged` with its flag OFF (the shipped default):
 *      `workout` and `custom_template`.
 *
 * A training day of the strip is `completed`, `planned` or `missed` (`isStripTrainingDay`).
 *
 * One difference is stated, not hidden: the app parses a `completed_at` without a zone as DEVICE-local time and
 * then takes its IST date; the server reads it as IST wall time. They agree on a device set to IST (the app's
 * market); `test/contracts/server_push_day_rules_parity_test.dart` runs the Dart side with TZ=Asia/Kolkata.
 *
 * Fixture shared with the Dart test: `_shared/testdata/strip_day_fixture.json`.
 */

import type { ScheduleDayRow } from "./schedule_rows.ts";

export type CalendarDayStatus = "planned" | "completed" | "rest" | "missed" | "none";

/** The app's training types with `enable_logged_counts_as_phase_training_day` OFF (its shipped default). */
export const STRIP_TRAINING_TYPES: ReadonlySet<string> = new Set(["workout", "custom_template"]);

/**
 * A sick day (first month 3b): the app writes `reason: "sick"` on its row, a rest row when the day keeps the streak, else
 * the planned workout. Nobody is reminded of a workout, or of anything about the day, on it.
 */
export function isMutedDay(row: { reason?: string | null } | null | undefined): boolean {
  return row?.reason === "sick";
}

/** `WorkoutScheduleService.terminalScheduleStatuses`. */
export const TERMINAL_SCHEDULE_STATUSES: ReadonlySet<string> = new Set(["moved", "dropped"]);

const IST_OFFSET_MS = (5 * 60 + 30) * 60 * 1000;

// Dart SDK `DateTime._parseFormat` (lib/core/date_time.dart), byte for byte.
const DART_PARSE_FORMAT = new RegExp(
  "^([+-]?\\d{4,6})-?(\\d\\d)-?(\\d\\d)" +
    "(?:[ T](\\d\\d)(?::?(\\d\\d)(?::?(\\d\\d)(?:[.,](\\d+))?)?)?" +
    "( ?[zZ]| ?([-+])(\\d\\d)(?::?(\\d\\d))?)?)?$",
);

// Dart's DateTime range: +/- 8.64e15 ms from the epoch (the same as a JS Date).
const MAX_MS = 8.64e15;

/** Dart `n.toString().padLeft(w, '0')`, a negative number included (`-5` -> `00-5`). */
function pad(n: number, w: number): string {
  return String(n).padStart(w, "0");
}

/** `YYYY-MM-DD` of a UTC-field Date, as Dart `istDateStr` builds it. */
function dateKeyOfUtcFields(d: Date): string {
  return `${pad(d.getUTCFullYear(), 4)}-${pad(d.getUTCMonth() + 1, 2)}-${pad(d.getUTCDate(), 2)}`;
}

/**
 * The IST date key of `text` as the app computes it: Dart `DateTime.tryParse(text)` then `istDateStr`.
 * Out-of-range fields roll over as Dart's do (`2026-02-30` is March 2). A value with no zone is IST wall time
 * (see the file comment); with `Z` or an offset it is an instant. `null` where Dart's `tryParse` returns null.
 */
export function dartTryParseIstDate(text: string): string | null {
  const m = DART_PARSE_FORMAT.exec(text);
  if (!m) return null;
  const years = parseInt(m[1], 10);
  const month = parseInt(m[2], 10);
  const day = parseInt(m[3], 10);
  const hour = m[4] ? parseInt(m[4], 10) : 0;
  let minute = m[5] ? parseInt(m[5], 10) : 0;
  const second = m[6] ? parseInt(m[6], 10) : 0;
  // Dart keeps the first 6 fraction digits (micro); milliseconds are the first 3.
  const millisecond = m[7] ? parseInt(m[7].slice(0, 3).padEnd(3, "0"), 10) : 0;
  const hasZone = m[8] !== undefined;
  if (hasZone && m[9] !== undefined) {
    const sign = m[9] === "-" ? -1 : 1;
    const diff = parseInt(m[10], 10) * 60 + (m[11] ? parseInt(m[11], 10) : 0);
    minute -= sign * diff;
  }
  const d = new Date(0);
  d.setUTCFullYear(years, month - 1, day);
  d.setUTCHours(hour, minute, second, millisecond);
  let ms = d.getTime();
  if (!Number.isFinite(ms)) return null;
  // A zoned value is an instant: its IST date is the date of instant + 5:30. A zone-less value already holds the
  // IST wall fields; its range check is on the instant it denotes (wall - 5:30), as Dart checks the local value.
  if (hasZone) {
    if (Math.abs(ms) > MAX_MS) return null;
    ms += IST_OFFSET_MS;
  } else if (Math.abs(ms - IST_OFFSET_MS) > MAX_MS) {
    return null;
  }
  const out = new Date(ms);
  if (!Number.isFinite(out.getTime())) return null;
  return dateKeyOfUtcFields(out);
}

/**
 * The row the app's strip reads for `dateKey` (`getScheduleForDate`): `null` for no row and for a terminal row; a
 * `completed` row completed on an earlier IST date comes back as `planned` with `completed_at: null`.
 */
export function rowAsShown(row: ScheduleDayRow | null | undefined, dateKey: string): ScheduleDayRow | null {
  if (!row) return null;
  let shown = row;
  if (row.status === "completed" && typeof row.completed_at === "string") {
    const doneKey = dartTryParseIstDate(row.completed_at);
    if (doneKey !== null && doneKey < dateKey) {
      shown = { ...row, status: "planned", completed_at: null };
    }
  }
  if (shown.status !== null && TERMINAL_SCHEDULE_STATUSES.has(shown.status)) return null;
  return shown;
}

/** `calendarDayStatusOf` (calendar_day_status.dart), with the flag-OFF training types. */
export function calendarDayStatusOf(
  row: ScheduleDayRow | null | undefined,
  opts: { isPast: boolean; isToday: boolean },
): CalendarDayStatus {
  const type = row?.type ?? "none";
  const status = row?.status ?? "none";
  if (status === "completed") return "completed";
  const isTrainingType = STRIP_TRAINING_TYPES.has(type);
  if (isTrainingType && status !== "rest" && opts.isPast && !opts.isToday) return "missed";
  if (isTrainingType && status === "planned") return "planned";
  if (type === "rest" || status === "rest") return "rest";
  return "none";
}

/** `isStripTrainingDay`: a day the strip draws as a training day. */
export function isStripTrainingDay(status: CalendarDayStatus): boolean {
  return status === "completed" || status === "planned" || status === "missed";
}

/** The status Home's strip draws for the stored row of `dateKey` on the IST day `todayIST` (both `YYYY-MM-DD`). */
export function stripDayStatusOf(
  row: ScheduleDayRow | null | undefined,
  dateKey: string,
  todayIST: string,
): CalendarDayStatus {
  return calendarDayStatusOf(rowAsShown(row, dateKey), {
    isPast: dateKey < todayIST,
    isToday: dateKey === todayIST,
  });
}
