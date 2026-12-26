/**
 * The app's ONE rule of "the target weight is reached", ported for the server (OI-638 unit 2, plan
 * docs/plans/oi638-server-lines.md; founder decision 2026-12-07: "one rule: within 0.5 kg").
 *
 * App rule: lib/features/onboarding/target_weight_check.dart `targetReached` / `weightGapTenths`. The latest
 * weigh-in is within 0.5 kg short of the target, or anywhere past it, in the goal's direction: a Cut (`lose_fat`)
 * at or under the target plus the window, a Build (`build_muscle`) at or over the target minus it. Any other goal
 * key has no direction: within the window on either side. Inclusive, in integer tenths of a kg.
 *
 * Pinned to the app by supabase/functions/_shared/testdata/target_reached_fixture.json, which
 * `_shared/target_reached_test.ts` and test/contracts/server_target_reached_parity_test.dart both read.
 *
 * The inputs are typed `unknown`: the callers hand over raw snapshot JSON. A weight that is not a finite number,
 * or a target that is not above 0, is never reached; a goal that is not a string has no direction.
 */

/** How close to the target counts as reached, in kg. */
export const TARGET_REACHED_WINDOW_KG = 0.5;

/** Dart's `double.round()`: half away from zero (`Math.round` sends -2.5 to -2). Finite input only. */
export function roundHalfAwayFromZero(x: number): number {
  return x < 0 ? -Math.round(-x) : Math.round(x);
}

/** The gap `target - current` in integer tenths of a kg. Negative = `current` is above `target`. */
export function weightGapTenths(current: number, target: number): number {
  return roundHalfAwayFromZero((target - current) * 10);
}

export function targetReached(goal: unknown, latest: unknown, target: unknown): boolean {
  if (typeof latest !== "number" || typeof target !== "number") return false;
  if (!Number.isFinite(latest) || !Number.isFinite(target) || target <= 0) return false;
  const gap = weightGapTenths(latest, target);
  const window = roundHalfAwayFromZero(TARGET_REACHED_WINDOW_KG * 10);
  if (goal === "lose_fat") return gap >= -window;
  if (goal === "build_muscle") return gap <= window;
  return Math.abs(gap) <= window;
}
