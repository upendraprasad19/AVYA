// supabase/functions/_shared/pr_value.ts
//
// The app's personal-record value rule on the server (OI-538 Landing 4e-i-a, diagnose 4e1a7c; founder ruling (c):
// coach, pushes and app use one rule). Every server number for a PR comes from the exercise logs the APP holds after
// restoring the same cloud rows (`restoredExerciseLogs`, `_shared/plateau_scan.ts`), valued by the app's own rule.
//
// Ported, each from the app file named:
// - `workout_read_service.dart`: `bestPerSetWeight` / `bestPerSetReps` / `bestPerSetDuration` (the per-set max over
//   `sets` when above 0; reps and duration fall back to the top level only for a single-set row:
//   `set_number ?? sets_completed ?? 1` <= 1; weight always falls back to the top level), `perSetList` (the longer of
//   `sets` and `sets_detail`; a restored row carries `sets` only), `aggregateDistanceKm` (the sum of the POSITIVE
//   per-set km when above 0, else the top level, to 0.001).
// - `exercise_pr_series.dart`: `cardioExercisesWithKm` (exercise-wide: any cardio log of the name with km),
//   `exercisePrUnitOf` (one unit per exercise, that of its latest valued row; a row in another unit has no value),
//   `exercisePrValueOfRow`, `exercisePrRowReplaces` (strictly greater wins; on an equal value a resolved day beats an
//   unresolved one and the earlier day wins).
// - `workout_repository.dart`: `ExercisePR.defaultUnitFor`, `ExercisePR.formattedValue` (switches on the UNIT),
//   `loadAllExercisePRs` for one name (every log valued, not only flagged ones).
// - `cardio_format.dart`: `formatSetDuration`, `formatDistance`.
// Dart `(x as num?)?.toInt()` is `intOrNull` (null for an absent or non-number value, else truncated); Dart
// `toStringAsFixed` and JS `toFixed` round the exact binary value the same way. ONE fixture,
// `testdata/pr_value_fixture.json`, is run by `pr_value_test.ts` and by the app's own code in
// `test/contracts/server_pr_value_parity_test.dart`.
//
// Stated differences (diagnose 4e1a7c): the reads match the exercise by `ilike` on the escaped name (case-insensitive
// exact) where the app keys `trim().toLowerCase()` of `exercise_name`, so a stored name with outer spaces or a `*`
// is not found, and a legacy row whose `exercise_name` differs from its `exercise_id` is outside the read; the server
// values what the push stored, so a row held only on the device that logged it (the push clamps reps and set
// durations) can read differently there; a multi-set reps or timed row whose set rows were never pushed is `null`, as
// on a restored device.

import { isAssistedLift } from "./assisted_lift.ts";
import { buildDayMap, chunkIds } from "./exercise_day.ts";
import { istDateStr } from "./ist_date.ts";
import { escapeLike } from "./like_escape.ts";
import { fetchPagesBounded } from "./paged_fetch_bounded.ts";
import { restoredExerciseLogs, type RestoredLog, SET_COLUMNS, type SummaryRow } from "./plateau_scan.ts";
import type { CloudSetRow } from "./set_rows.ts";

// ---------------------------------------------------------------------------------------------------------------
// Casts (Dart `(x as num?)?.toDouble()` / `?.toInt()`): null for an absent or non-number value.

export function numOrNull(v: unknown): number | null {
  return typeof v === "number" && Number.isFinite(v) ? v : null;
}

export function intOrNull(v: unknown): number | null {
  const n = numOrNull(v);
  return n === null ? null : Math.trunc(n);
}

/** A per-set entry, as the app's readers see one (`s is Map`). */
type SetLike = Record<string, unknown>;
/** An exercise log (a `RestoredLog` or a local-shaped row). */
type LogLike = Record<string, unknown>;

function setsOf(v: unknown): SetLike[] {
  return Array.isArray(v) ? v.filter((s): s is SetLike => s !== null && typeof s === "object" && !Array.isArray(s)) : [];
}

/** `perSetList`: the longer of `sets` and `sets_detail` (equal lengths: `sets`). */
export function perSetList(log: LogLike): SetLike[] {
  const a = setsOf(log.sets);
  const b = setsOf(log.sets_detail);
  return a.length >= b.length ? a : b;
}

function setCountOf(log: LogLike): number {
  return intOrNull(log.set_number) ?? intOrNull(log.sets_completed) ?? 1;
}

/** `bestPerSetReps`. */
export function bestPerSetReps(log: LogLike): number {
  const sets = log.sets;
  if (Array.isArray(sets) && sets.length > 0) {
    let best = 0;
    for (const s of setsOf(sets)) {
      const r = intOrNull(s.reps) ?? 0;
      if (r > best) best = r;
    }
    if (best > 0) return best;
  }
  if (setCountOf(log) <= 1) return intOrNull(log.reps_completed) ?? 0;
  return 0;
}

/** `bestPerSetDuration` (per set `duration_sec`, else `duration_seconds`). */
export function bestPerSetDuration(log: LogLike): number {
  const sets = log.sets;
  if (Array.isArray(sets) && sets.length > 0) {
    let best = 0;
    for (const s of setsOf(sets)) {
      const d = intOrNull(s.duration_sec) ?? intOrNull(s.duration_seconds) ?? 0;
      if (d > best) best = d;
    }
    if (best > 0) return best;
  }
  if (setCountOf(log) <= 1) return intOrNull(log.duration_seconds) ?? 0;
  return 0;
}

/** `bestPerSetWeight` (always falls back to the top level). */
export function bestPerSetWeight(log: LogLike): number {
  const sets = log.sets;
  if (Array.isArray(sets) && sets.length > 0) {
    let best = 0;
    for (const s of setsOf(sets)) {
      const w = numOrNull(s.weight_kg) ?? 0;
      if (w > best) best = w;
    }
    if (best > 0) return best;
  }
  return numOrNull(log.weight_kg) ?? 0;
}

/** `aggregateDistanceKm`: the positive per-set km summed when above 0, else the top level; to 0.001. */
export function aggregateDistanceKm(log: LogLike): number {
  let sum = 0;
  for (const s of perSetList(log)) {
    const km = numOrNull(s.distance_km) ?? 0;
    if (km > 0) sum += km;
  }
  if (sum > 0) return Math.round(sum * 1000) / 1000;
  const top = numOrNull(log.distance_km) ?? 0;
  if (top > 0) return Math.round(top * 1000) / 1000;
  return 0;
}

// ---------------------------------------------------------------------------------------------------------------
// The value of one log.

/** `exercisePrNameKey`. */
export function prNameKey(name: unknown): string {
  return (typeof name === "string" ? name : "").trim().toLowerCase();
}

/** `ExercisePR.defaultUnitFor`. */
export function defaultUnitFor(loggingType: string): string {
  switch (loggingType) {
    case "bodyweight_reps":
      return "reps";
    case "timed":
      return "sec";
    case "cardio":
    case "distance":
      return "km";
    default:
      return "kg";
  }
}

/** `cardioExercisesWithKm`: the name keys of the cardio exercises with ANY km logged. */
export function cardioExercisesWithKm(logs: Iterable<LogLike>): Set<string> {
  const out = new Set<string>();
  for (const log of logs) {
    if (log.logging_type !== "cardio") continue;
    const n = prNameKey(log.exercise_name);
    if (n !== "" && aggregateDistanceKm(log) > 0) out.add(n);
  }
  return out;
}

export interface PrRowValue {
  value: number;
  loggingType: string;
  /** The unit `value` is in: `statedUnit`, else the type's default. */
  unit: string;
  statedUnit: string | null;
}

/** `exercisePrValueOfRow`: null when the row has no positive value, and for an assisted lift (OI-731: its kilos are the
 * machine's help). A missing type is `weight_reps`. */
export function prValueOfRow(log: LogLike, opts: { cardioHasKm: boolean }): PrRowValue | null {
  const t = log.logging_type;
  // Dart `log['logging_type'] as String? ?? 'weight_reps'`: a non-string, non-null type throws there; a restored or
  // pushed row always carries a string or null.
  const loggingType = typeof t === "string" ? t : "weight_reps";
  let value: number;
  let unit: string | null = null;
  switch (loggingType) {
    case "weight_reps":
    case "weighted_bodyweight":
      if (isAssistedLift(log.exercise_name)) return null;
      value = bestPerSetWeight(log);
      break;
    case "bodyweight_reps":
      value = bestPerSetReps(log);
      break;
    case "timed":
      value = bestPerSetDuration(log);
      break;
    case "cardio":
      if (opts.cardioHasKm) {
        value = aggregateDistanceKm(log);
        unit = "km";
      } else {
        value = bestPerSetDuration(log);
        unit = "sec";
      }
      break;
    case "distance":
      value = aggregateDistanceKm(log);
      unit = "km";
      break;
    default:
      value = numOrNull(log.weight_kg) ?? 0;
  }
  if (!(value > 0)) return null;
  return { value, loggingType, unit: unit ?? defaultUnitFor(loggingType), statedUnit: unit };
}

/** `exercisePrRowReplaces`. `day` null = an unresolved day. */
export function prRowReplaces(
  a: { value: number; day: string | null },
  best: { value: number; day: string | null },
): boolean {
  if (a.value > best.value) return true;
  if (a.value < best.value) return false;
  if (a.day === null) return false;
  if (best.day === null) return true;
  return a.day < best.day;
}

// ---------------------------------------------------------------------------------------------------------------
// The text of a value.

/** `formatSetDuration` (cardio and distance durations, decimal minutes). */
export function formatSetDuration(secs: number, space = " "): string {
  if (secs < 60) return `${secs}s`;
  let t = (secs / 60).toFixed(1);
  if (t.endsWith(".0")) t = t.substring(0, t.length - 2);
  return `${t}${space}min`;
}

/** `formatDistance`: metres under 1 km (rounded first), else one decimal. */
export function formatDistance(km: number, space = " "): string {
  const m = Math.round(km * 1000);
  if (m < 1000) return `${m}${space}m`;
  return `${km.toFixed(1)}${space}km`;
}

/** `ExercisePR.formattedValue`. */
export function formatPrValue(v: { value: number; loggingType: string; unit: string }): string {
  switch (v.unit) {
    case "reps": {
      const n = Math.trunc(v.value);
      return `${n} ${n === 1 ? "rep" : "reps"}`; // countLabel
    }
    case "sec": {
      const secs = Math.trunc(v.value);
      if (v.loggingType === "cardio" || v.loggingType === "distance") return formatSetDuration(secs);
      if (secs >= 60) {
        const m = Math.trunc(secs / 60);
        const s = secs % 60;
        return s > 0 ? `${m}m ${s}s` : `${m}m`;
      }
      return `${secs}s`;
    }
    case "km":
      return formatDistance(v.value);
    default: {
      const kg = v.value;
      return Number.isInteger(kg) ? `${Math.trunc(kg)} kg` : `${kg.toFixed(1)} kg`;
    }
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Logs of one exercise, valued.

export interface ValuedLog {
  /** The workout day (`yyyy-MM-dd`), always resolved by the restore's rule. */
  day: string;
  nameKey: string;
  isPr: boolean;
  /** `set_number`, else 1. */
  setCount: number;
  /** The write time the restore stamps (`completed_at`), "" when none. */
  createdAt: string;
  log: RestoredLog;
  value: PrRowValue | null;
  text: string | null;
}

export interface PrBest {
  value: number;
  unit: string;
  loggingType: string;
  text: string;
  day: string;
}

/** `exercisePrUnitOf` (OI-761): the unit of the latest dated row with a value (two units on that day, or only undated
 * rows: the first by name, so the order of the rows never decides); null when none. */
export function prUnitOf(valued: Iterable<{ value: PrRowValue | null; day: string | null }>): string | null {
  let unit: string | null = null;
  let unitDay = "";
  for (const { value, day: d } of valued) {
    if (value === null) continue;
    const day = d ?? "";
    if (unit === null || day > unitDay || (day === unitDay && value.unit < unit)) {
      unit = value.unit;
      unitDay = day;
    }
  }
  return unit;
}

/** Values every log (`cardioHasKm` over all of them, as the app's box), each in its own unit. */
export function valueLogs(logs: RestoredLog[]): ValuedLog[] {
  const withKm = cardioExercisesWithKm(logs as unknown as LogLike[]);
  return logs.map((log) => {
    const nameKey = prNameKey(log.exercise_name);
    const value = prValueOfRow(log as unknown as LogLike, { cardioHasKm: withKm.has(nameKey) });
    return {
      day: log.date,
      nameKey,
      isPr: log.is_pr === true,
      setCount: intOrNull(log.set_number) ?? 1,
      createdAt: typeof log.created_at === "string" ? log.created_at : "",
      log,
      value,
      text: value === null ? null : formatPrValue(value),
    };
  });
}

/** The best of ONE exercise's `logs` in their latest unit (`prUnitOf`: kilos are never compared with reps), by
 * `exercisePrRowReplaces` (the first log in order wins a full tie). */
export function bestOf(logs: ValuedLog[]): PrBest | null {
  const unit = prUnitOf(logs);
  let best: ValuedLog | null = null;
  for (const l of logs) {
    if (l.value === null || l.value.unit !== unit) continue;
    if (best === null || prRowReplaces({ value: l.value.value, day: l.day }, { value: best.value!.value, day: best.day })) {
      best = l;
    }
  }
  if (best === null || best.value === null) return null;
  return { value: best.value.value, unit: best.value.unit, loggingType: best.value.loggingType, text: best.text!, day: best.day };
}

/** A note for the coach when `logs` (one exercise) are counted in more than one unit; null otherwise. */
export function mixedUnitsNote(logs: ValuedLog[]): string | null {
  const units = new Set(logs.flatMap((l) => l.value === null ? [] : [l.value.unit]));
  if (units.size < 2) return null;
  return `These sessions are in different units (${[...units].sort().join(", ")}): never compare one unit with another. The best of these is given in the latest one, ${prUnitOf(logs)}; a PR is one among the sessions in its own unit.`;
}

/** `loadAllExercisePRs` for one name key: every log of the key valued, the best kept (an empty key: none). */
export function exercisePr(logs: ValuedLog[], nameKey: string): PrBest | null {
  if (nameKey === "") return null;
  return bestOf(logs.filter((l) => l.nameKey === nameKey));
}

// ---------------------------------------------------------------------------------------------------------------
// The reads.

/** The app's sync-domain restore reads rows written on or after this instant (`_kSyncDomainRestoreSince`). */
export const RESTORE_SINCE = "2020-01-01T00:00:00Z";
const SET_CHUNKS_IN_FLIGHT = 4;

// deno-lint-ignore no-explicit-any
type Db = any;

export interface ExerciseValues {
  /** Every restored log of the exercise, valued (values null when `valuesAvailable` is false). */
  logs: ValuedLog[];
  /** The app's all-time PR for the asked name (`loadAllExercisePRs`), null when none or unavailable. */
  pr: PrBest | null;
  /** False when the summary read was cut or a set read failed or was cut: no value is given, never a fallback. */
  valuesAvailable: boolean;
  /** The summary read was cut at its page budget. */
  truncated: boolean;
}

/** The label of a failed read, never its message (`paged_fetch_bounded[<label>]: ...`). */
export function prReadLabelOf(e: unknown): string {
  if (!(e instanceof Error)) return "error";
  return /^paged_fetch(?:_bounded)?\[(pr_value:[\w:#-]+)\]:/.exec(e.message)?.[1] ?? e.name;
}

/** At most `limit` calls in flight; the first throw stops every worker from starting another call (B-pass A6). */
export async function inPool<T, R>(items: T[], limit: number, fn: (t: T, i: number) => Promise<R>): Promise<R[]> {
  const out = new Array<R>(items.length);
  let next = 0;
  let failed = false;
  const worker = async () => {
    while (!failed && next < items.length) {
      const i = next++;
      try {
        out[i] = await fn(items[i], i);
      } catch (e) {
        failed = true;
        throw e;
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return out;
}

/**
 * The exercise's logs over all history as the app holds them after its restore, valued by the app's rule. A summary
 * read that THROWS throws (the caller's failure path); a cut summary read, or a set read that throws or is cut,
 * returns the logs with every value null and `valuesAvailable: false`.
 */
export async function loadExerciseValues(
  db: Db,
  userId: string,
  name: string,
  opts: { now?: Date; maxPages?: number } = {},
): Promise<ExerciseValues> {
  const now = opts.now ?? new Date();
  const maxPages = opts.maxPages ?? 10;
  // The app keys a name by `trim().toLowerCase()`: an asked name with outer spaces reads the same rows (B-pass A5).
  const pattern = escapeLike(name.trim());
  const summaries = await fetchPagesBounded<SummaryRow>(
    (withCount) =>
      db.from("workout_log_exercises")
        // plateau_scan.ts `SUMMARY_COLUMNS` plus the four the PR rule reads (pinned equal in pr_value_load_test.ts).
        .select(
          "id, workout_log_id, exercise_id, exercise_name, set_number, reps, weight_kg, completed_at, created_at, deleted_at, logging_type, duration_seconds, distance_km, is_pr",
          withCount ? { count: "exact" } : undefined,
        )
        .eq("user_id", userId)
        .ilike("exercise_id", pattern)
        .is("deleted_at", null)
        .gte("completed_at", RESTORE_SINCE),
    { orderBy: [{ column: "id" }], maxPages, label: "pr_value:summaries" },
  );

  let sets: CloudSetRow[] = [];
  let setsOk = !summaries.truncated;
  if (setsOk) {
    const ids = [
      ...new Set(summaries.rows.map((r) => r.workout_log_id).filter((x): x is string => typeof x === "string" && x !== "")),
    ];
    try {
      const parts = await inPool(chunkIds(ids), SET_CHUNKS_IN_FLIGHT, (chunk, i) =>
        fetchPagesBounded<CloudSetRow>(
          (withCount) =>
            db.from("workout_log_sets")
              .select(SET_COLUMNS, withCount ? { count: "exact" } : undefined)
              .eq("user_id", userId)
              .in("workout_log_id", chunk)
              .ilike("exercise_id", pattern)
              .gte("completed_at", RESTORE_SINCE),
          { orderBy: [{ column: "id" }], maxPages, label: `pr_value:sets#${i}` },
        ));
      if (parts.some((p) => p.truncated)) setsOk = false;
      else sets = parts.flatMap((p) => p.rows);
    } catch (e) {
      console.error(`[pr_value] set read failed: ${prReadLabelOf(e)}`);
      setsOk = false;
    }
  }

  const dayMap = await buildDayMap(now);
  const restored = restoredExerciseLogs(summaries.rows, setsOk ? sets : [], dayMap, istDateStr(now));
  if (!setsOk) {
    const logs: ValuedLog[] = restored.map((log) => ({
      day: log.date,
      nameKey: prNameKey(log.exercise_name),
      isPr: log.is_pr === true,
      setCount: intOrNull(log.set_number) ?? 1,
      createdAt: typeof log.created_at === "string" ? log.created_at : "",
      log,
      value: null,
      text: null,
    }));
    return { logs, pr: null, valuesAvailable: false, truncated: summaries.truncated };
  }
  const logs = valueLogs(restored);
  return { logs, pr: exercisePr(logs, prNameKey(name)), valuesAvailable: true, truncated: false };
}
