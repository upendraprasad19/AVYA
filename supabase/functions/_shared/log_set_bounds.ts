// OI-604 (root CLAUDE.md §4.4 rule 25, coach and app use one rule): the bounds of ONE logged set.
// Port of `logSetBoundsError` in lib/features/train/services/log_exercise_logic.dart. Both sides
// read _shared/testdata/log_set_bounds_fixture.json (Deno: log_set_bounds_test.ts; Dart:
// test/contracts/log_set_bounds_parity_test.dart). Never a second copy of these numbers.

export const LOG_REPS_MIN = 1;
export const LOG_REPS_MAX = 60;
export const LOG_WEIGHT_MAX_KG = 500;
export const LOG_SETS_MAX = 20;
export const LOG_SETS_MIN = 1;
/** OI-693: the writer's per-set ceilings (`kMaxSetDurationSec`, `kMaxSetDistanceKm`). */
export const LOG_DURATION_MAX_SEC = 21600;
export const LOG_DISTANCE_MAX_KM = 300;

export const WEIGHT_TOO_HIGH_MESSAGE = "Weight must be \u2264 500 kg per set. Typo?";
export const WEIGHT_NEGATIVE_MESSAGE = "Weight cannot be negative.";
export const REPS_TOO_HIGH_MESSAGE = `Reps must be \u2264 ${LOG_REPS_MAX} per set. Typo?`;
export const REPS_TOO_LOW_MESSAGE = `Reps must be at least ${LOG_REPS_MIN} per set.`;
export const SETS_TOO_MANY_MESSAGE = `A log holds at most ${LOG_SETS_MAX} sets.`;
export const SETS_TOO_FEW_MESSAGE = `A log needs at least ${LOG_SETS_MIN} set.`;
export const DURATION_NEGATIVE_MESSAGE = "Duration cannot be negative.";
export const DISTANCE_NEGATIVE_MESSAGE = "Distance cannot be negative.";
export const DURATION_TOO_LONG_MESSAGE = "Up to 6 hours per set.";
export const DISTANCE_TOO_FAR_MESSAGE = "Up to 300 km per set.";

const WEIGHT_BOUND_TYPES = new Set(["weight_reps", "weighted_bodyweight"]);
const REPS_BOUND_TYPES = new Set(["weight_reps", "bodyweight_reps", "weighted_bodyweight"]);

export interface LogSetBoundsInput {
  weightKg?: number | null;
  reps?: number | null;
  /** Seconds per set; checked for every type whenever given. */
  durationSec?: number | null;
  /** Kilometres per set; checked for every type whenever given. */
  distanceKm?: number | null;
  sets?: number | null;
  /** null or absent: the caller has no type (the coach tool), so weight and reps are both checked. */
  loggingType?: string | null;
}

/** The message of the first bound broken, or null. An absent argument is not checked. */
export function logSetBoundsError(input: LogSetBoundsInput): string | null {
  const type = input.loggingType ?? null;
  const weightApplies = type === null || WEIGHT_BOUND_TYPES.has(type);
  const repsApplies = type === null || REPS_BOUND_TYPES.has(type);
  const w = input.weightKg;
  if (w != null && weightApplies) {
    if (w < 0) return WEIGHT_NEGATIVE_MESSAGE;
    if (w > LOG_WEIGHT_MAX_KG) return WEIGHT_TOO_HIGH_MESSAGE;
  }
  const r = input.reps;
  if (r != null && repsApplies) {
    if (r < LOG_REPS_MIN) return REPS_TOO_LOW_MESSAGE;
    if (r > LOG_REPS_MAX) return REPS_TOO_HIGH_MESSAGE;
  }
  const d = input.durationSec;
  if (d != null) {
    if (d < 0) return DURATION_NEGATIVE_MESSAGE;
    if (d > LOG_DURATION_MAX_SEC) return DURATION_TOO_LONG_MESSAGE;
  }
  const km = input.distanceKm;
  if (km != null) {
    if (km < 0) return DISTANCE_NEGATIVE_MESSAGE;
    if (km > LOG_DISTANCE_MAX_KM) return DISTANCE_TOO_FAR_MESSAGE;
  }
  const s = input.sets;
  if (s != null) {
    if (s < LOG_SETS_MIN) return SETS_TOO_FEW_MESSAGE;
    if (s > LOG_SETS_MAX) return SETS_TOO_MANY_MESSAGE;
  }
  return null;
}
