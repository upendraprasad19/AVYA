// OI-538 Landing 4b-ii-b (plan docs/plans/2026-12-01-coach-parity-l4.md "4b-ii-b"): the rank rule's open gates, the
// TS twin of the app's `RankService._unmetGates` (lib/core/services/rank_service.dart). Same names, same order: the
// rung's weeks, `streak`, `total_workouts`, the gate's weeks, `deployments`, `gap`, `completion` (`weeks` listed once,
// at the first of its two checks that fails); an unknown code is `['unknown_rank']` (never empty, which would read as
// qualified). Agrees with `qualifies` (rank_engine.ts): `qualifies(code, s)` is true exactly when this returns [].
// Shared fixture: testdata/rank_unmet_gates_fixture.json (also read by test/contracts/server_rank_rules_parity_test.dart).

import { GATES, LADDER, type RankGate } from "./rank_engine.ts";

export type RankGateName = "weeks" | "streak" | "total_workouts" | "deployments" | "gap" | "completion";

export interface UnmetGateState {
  weeksSinceSignup: number;
  streakDays: number;
  totalWorkouts: number;
  deploymentsComplete: number;
  /** `daysSinceLastWorkoutIst` (ruling e); null or undefined passes the gap gate. */
  daysSinceLastWorkout: number | null | undefined;
  /** The rate over a gate's window: null = could not be read (open, as `qualifies`: `null < min`); undefined passes. */
  completionRate: (windowWeeks: number) => number | null | undefined;
}

export function unmetGates(
  code: string,
  s: UnmetGateState,
  opts: { firstOnly?: boolean; gates?: Record<string, RankGate> } = {},
): Array<RankGateName | "unknown_rank"> {
  const entry = LADDER.find((r) => r.code === code);
  if (!entry) return ["unknown_rank"];
  const firstOnly = opts.firstOnly === true;
  const out: RankGateName[] = [];
  const add = (g: RankGateName): boolean => {
    if (!out.includes(g)) out.push(g);
    return firstOnly;
  };
  // A gate field counts as set only when `!= null` (a fixture `null` is unset).
  const set = (v: number | null | undefined): v is number => v != null;
  const weeks = s.weeksSinceSignup;
  // Weeks that are not a finite number never pass (as `qualifies` returns false).
  const weeksBad = typeof weeks !== "number" || !Number.isFinite(weeks);
  if ((weeksBad || weeks < entry.minWeeks) && add("weeks")) return out;
  const gate: RankGate = (opts.gates ?? GATES)[code] ?? {};
  if (set(gate.streakAtLeast) && s.streakDays < gate.streakAtLeast && add("streak")) return out;
  if (set(gate.totalWorkoutsAtLeast) && s.totalWorkouts < gate.totalWorkoutsAtLeast && add("total_workouts")) {
    return out;
  }
  if (set(gate.minWeeksSinceSignup) && (weeksBad || weeks < gate.minWeeksSinceSignup) && add("weeks")) return out;
  if (
    set(gate.deploymentsCompleteAtLeast) && s.deploymentsComplete < gate.deploymentsCompleteAtLeast &&
    add("deployments")
  ) {
    return out;
  }
  const gap = s.daysSinceLastWorkout;
  if (set(gate.maxGapDays) && gap != null && gap > gate.maxGapDays && add("gap")) return out;
  if (set(gate.completionRateMinimum)) {
    const rate = s.completionRate(gate.completionRateWindowWeeks ?? 26);
    if (rate === null || (typeof rate === "number" && rate < gate.completionRateMinimum)) add("completion");
  }
  return out;
}
