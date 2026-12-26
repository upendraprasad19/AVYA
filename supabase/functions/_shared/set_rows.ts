// supabase/functions/_shared/set_rows.ts
//
// The app's per-set join at restore (OI-538 Landing 4d-ii, diagnose 7b3e9d), ported so a server reader sees the
// same sets the app's Hive row holds:
// - `rankedSetRows` = `exlog_restore_rules.dart` `rankedSetRows`: sort by `set_number`, keep the first `count`
//   (a rank cut, never a `set_number <= count` filter); `count <= 0` keeps all.
// - `appSetOf` = the mapping `_restoreExerciseLogs` (`sync_workout.dart`) writes into the Hive row's `sets`
//   (`duration_secs` becomes `duration_seconds`; absent values stay absent).
// Used by `_shared/plateau_scan.ts` (4d) and the 4e readers.

export interface CloudSetRow {
  workout_log_id?: string | null;
  exercise_id?: string | null;
  set_number?: unknown;
  weight_kg?: unknown;
  reps?: unknown;
  duration_secs?: unknown;
  distance_km?: unknown;
}

export interface AppSet {
  set_number: number;
  weight_kg?: number;
  reps?: number;
  duration_seconds?: number;
  distance_km?: number;
}

/** Dart `(v as num?)?.toInt() ?? 0` for a JSON value: a number truncates, anything else is 0. */
export function setNumberOf(row: { set_number?: unknown }): number {
  const v = row.set_number;
  return typeof v === "number" && Number.isFinite(v) ? Math.trunc(v) : 0;
}

/** `rankedSetRows` (exlog_restore_rules.dart): sorted by set_number, the first `count`; `count <= 0` = all. */
export function rankedSetRows<T extends { set_number?: unknown }>(sets: T[], count: number): T[] {
  const sorted = [...sets].sort((a, b) => setNumberOf(a) - setNumberOf(b));
  if (count <= 0 || sorted.length <= count) return sorted;
  return sorted.slice(0, count);
}

/** One cloud set row as the restore writes it into the Hive row's `sets` list. */
export function appSetOf(s: CloudSetRow): AppSet {
  const out: AppSet = { set_number: setNumberOf(s) };
  if (typeof s.weight_kg === "number") out.weight_kg = s.weight_kg;
  if (typeof s.reps === "number") out.reps = Math.trunc(s.reps);
  if (typeof s.duration_secs === "number") out.duration_seconds = Math.trunc(s.duration_secs);
  if (typeof s.distance_km === "number") out.distance_km = s.distance_km;
  return out;
}

/** The join key the restore groups set rows by: `<workout_log_id>|<exercise_id>`, a null side read as "". */
export function setGroupKeyOf(s: CloudSetRow): string {
  return `${s.workout_log_id ?? ""}|${s.exercise_id ?? ""}`;
}

/**
 * OI-538 Landing 4e-ii-a1: the app's volume of a set list (`volumeOfSetMaps`, lib/core/utils/exercise_volume.dart):
 * the sum of `weight_kg x reps`, a missing weight or reps counting 0. `appSetOf` already keeps only a number weight
 * and truncated reps (the Dart casts). Held to the Dart answers by `testdata/volume_fixture.json`.
 */
export function volumeOfSets(sets: AppSet[]): number {
  let v = 0;
  for (const s of sets) v += (s.weight_kg ?? 0) * (s.reps ?? 0);
  return v;
}

/** The fields of a restored log (`plateau_scan.ts` `RestoredLog`) the volume rule reads. */
export interface VolumeLogLike {
  sets?: AppSet[];
  weight_kg?: unknown;
  reps_completed?: unknown;
}

/**
 * One restored log's volume, the app's `exlogRowVolume` for a restored row: its sets' sum when it has sets (exact);
 * else `weight_kg x reps_completed` when both are numbers > 0 (a restored row with no set rows stores no `volume_kg`),
 * marked `estimated` (the summary row's max weight x cumulative reps, not a per-set sum), else an exact 0. The casts are inline
 * (no import of `pr_value.ts`, which imports `plateau_scan.ts`, which imports this file).
 */
export function volumeOfLog(log: VolumeLogLike): { kg: number; estimated: boolean } {
  if (Array.isArray(log.sets) && log.sets.length > 0) return { kg: volumeOfSets(log.sets), estimated: false };
  const w = typeof log.weight_kg === "number" && Number.isFinite(log.weight_kg) ? log.weight_kg : 0;
  const r = typeof log.reps_completed === "number" && Number.isFinite(log.reps_completed)
    ? Math.trunc(log.reps_completed)
    : 0;
  // B-pass A-F4: estimated only when the summary's weight x reps gave a number; no load is an exact 0 (the app too).
  return w > 0 && r > 0 ? { kg: w * r, estimated: true } : { kg: 0, estimated: false };
}
