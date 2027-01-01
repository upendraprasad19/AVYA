// OI-538 Landing 4b-ii-b: unmetGates against the app's fixture and against qualifies (rank_engine.ts).
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { GATES, LADDER, qualifies, type RankGate } from "./rank_engine.ts";
import { unmetGates, type UnmetGateState } from "./rank_gates.ts";

interface FixtureCase {
  name: string;
  code: string;
  synthetic?: boolean;
  weeks: number;
  streak: number;
  total_workouts: number;
  deployments: number;
  gap: number | null;
  completion: number | null;
  expect_unmet: string[];
}
const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/rank_unmet_gates_fixture.json", import.meta.url)),
) as { synthetic_gates: Record<string, RankGate>; cases: FixtureCase[] };

function stateOf(c: FixtureCase): UnmetGateState {
  return {
    weeksSinceSignup: c.weeks,
    streakDays: c.streak,
    totalWorkouts: c.total_workouts,
    deploymentsComplete: c.deployments,
    daysSinceLastWorkout: c.gap,
    completionRate: () => c.completion,
  };
}

Deno.test("unmetGates: every row of the app's fixture, in the app's order", () => {
  for (const c of fixture.cases) {
    const gates = c.synthetic ? fixture.synthetic_gates : undefined;
    assertEquals(unmetGates(c.code, stateOf(c), { gates }), c.expect_unmet, c.name);
  }
});

Deno.test("unmetGates: firstOnly returns the first open gate only", () => {
  for (const c of fixture.cases) {
    const gates = c.synthetic ? fixture.synthetic_gates : undefined;
    assertEquals(unmetGates(c.code, stateOf(c), { gates, firstOnly: true }), c.expect_unmet.slice(0, 1), c.name);
  }
});

const base: UnmetGateState = {
  weeksSinceSignup: 300,
  streakDays: 999,
  totalWorkouts: 999,
  deploymentsComplete: 9,
  daysSinceLastWorkout: 0,
  completionRate: () => 1,
};

Deno.test("unmetGates: NaN or undefined in a non-weeks comparison passes, as qualifies", () => {
  assertEquals(unmetGates("CPO", { ...base, streakDays: NaN }), []);
  assertEquals(unmetGates("CPO", { ...base, deploymentsComplete: NaN }), []);
  assertEquals(unmetGates("MCPO", { ...base, daysSinceLastWorkout: NaN }), []);
  assertEquals(unmetGates("MCPO", { ...base, daysSinceLastWorkout: undefined }), []);
  assertEquals(unmetGates("MCPO", { ...base, completionRate: () => NaN }), []);
  assertEquals(unmetGates("MCPO", { ...base, completionRate: () => undefined }), []);
  const synthetic = { SD1: { totalWorkoutsAtLeast: 10 } };
  assertEquals(unmetGates("SD1", { ...base, totalWorkouts: NaN }, { gates: synthetic }), []);
});

Deno.test("unmetGates: completion null or -1 is open; weeks not a finite number is open", () => {
  assertEquals(unmetGates("MCPO", { ...base, completionRate: () => null }), ["completion"]);
  assertEquals(unmetGates("MCPO", { ...base, completionRate: () => -1 }), ["completion"]);
  assertEquals(unmetGates("SD2", { ...base, weeksSinceSignup: NaN }), ["weeks"]);
  // deno-lint-ignore no-explicit-any
  assertEquals(unmetGates("SD1", { ...base, weeksSinceSignup: "5" as any }), ["weeks"]);
  // deno-lint-ignore no-explicit-any
  assertEquals(unmetGates("SD1", { ...base, weeksSinceSignup: null as any }), ["weeks"]);
  assertEquals(unmetGates("SD1", { ...base, weeksSinceSignup: Infinity }), ["weeks"]);
});

Deno.test("unmetGates: a gate field is set only when != null", () => {
  const gates = { SD1: { streakAtLeast: null as unknown as number, minWeeksSinceSignup: 1 } };
  assertEquals(unmetGates("SD1", { ...base, streakDays: 0 }, { gates }), []);
});

Deno.test("unmetGates: the completion window is the gate's own (default 26)", () => {
  const seen: number[] = [];
  unmetGates("Capt", { ...base, completionRate: (w) => (seen.push(w), 1) });
  unmetGates("SD1", { ...base, completionRate: (w) => (seen.push(w), 1) }, {
    gates: { SD1: { completionRateMinimum: 0.5 } },
  });
  assertEquals(seen, [104, 26]);
});

Deno.test("unmetGates agrees with qualifies over a grid on the real table", async () => {
  const weeksV = [NaN, 0, 1, 4, 12, 26, 52, 103, 104, 130, 156, 208, 260];
  const streakV = [0, 7, 13, 14, 30, 50, NaN];
  const depV = [0, 2, 3, NaN];
  const gapV: Array<number | null | undefined> = [null, undefined, 14, 15, NaN];
  const compV: Array<number | null | undefined> = [-1, null, undefined, NaN, 0.79, 0.8, 0.85];
  let n = 0;
  for (const r of LADDER) {
    for (const weeks of weeksV) {
      for (const streak of streakV) {
        for (const dep of depV) {
          for (const gap of gapV) {
            for (const comp of compV) {
              const s: UnmetGateState = {
                weeksSinceSignup: weeks,
                streakDays: streak,
                totalWorkouts: 0,
                deploymentsComplete: dep,
                daysSinceLastWorkout: gap,
                completionRate: () => comp,
              };
              const q = await qualifies(r.code, {
                streak,
                totalWorkouts: 0,
                weeksSinceSignup: weeks,
                deploymentsComplete: dep,
                lastWorkoutDaysAgo: gap ?? null,
                completionRateProvider: () => comp as number,
              });
              assertEquals(unmetGates(r.code, s).length === 0, q, `${r.code} ${weeks} ${streak} ${dep} ${gap} ${comp}`);
              n++;
            }
          }
        }
      }
    }
  }
  assertEquals(n > 10000, true);
  assertEquals(Object.keys(GATES).length, LADDER.length);
});

Deno.test("unmetGates: an unknown code is never qualified", () => {
  assertEquals(unmetGates("XX", base), ["unknown_rank"]);
});
