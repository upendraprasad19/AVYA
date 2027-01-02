// OI-638 unit 2: the server port of the app's "target weight reached" rule over the shared fixture (the Dart side,
// test/contracts/server_target_reached_parity_test.dart, checks the app against the SAME expectations).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  roundHalfAwayFromZero,
  TARGET_REACHED_WINDOW_KG,
  targetReached,
  weightGapTenths,
} from "./target_reached.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/target_reached_fixture.json", import.meta.url)),
) as {
  window_kg: number;
  cases: Array<{ goal: string; latest: number; target: number; reached: boolean }>;
  gaps: Array<{ current: number; target: number; tenths: number }>;
};

Deno.test("the fixture holds both answers for every goal it names, and the halves", () => {
  assertEquals(fixture.window_kg, TARGET_REACHED_WINDOW_KG);
  const goals = new Set(fixture.cases.map((c) => c.goal));
  for (const g of ["lose_fat", "build_muscle", "general_fitness", "strength", "", "lose_weight"]) {
    assert(goals.has(g), g);
    assert(fixture.cases.some((c) => c.goal === g && c.reached), `${g}: a reached case`);
    assert(fixture.cases.some((c) => c.goal === g && !c.reached), `${g}: a not-reached case`);
  }
  // At least one gap whose raw value is a negative half: the input that tells Dart's round from Math.round.
  assert(fixture.gaps.some((g) => (g.target - g.current) * 10 === -2.5));
  assert(fixture.gaps.some((g) => (g.target - g.current) * 10 === -7.5));
});

for (const c of fixture.cases) {
  Deno.test(`targetReached fixture: '${c.goal}' latest ${c.latest} target ${c.target} -> ${c.reached}`, () => {
    assertEquals(targetReached(c.goal, c.latest, c.target), c.reached);
  });
}

for (const g of fixture.gaps) {
  Deno.test(`weightGapTenths fixture: ${g.current} against ${g.target} -> ${g.tenths}`, () => {
    assertEquals(weightGapTenths(g.current, g.target), g.tenths);
  });
}

Deno.test("roundHalfAwayFromZero is Dart's round, not Math.round", () => {
  assertEquals(roundHalfAwayFromZero(-2.5), -3);
  assertEquals(roundHalfAwayFromZero(2.5), 3);
  assertEquals(roundHalfAwayFromZero(-7.5), -8);
  assertEquals(roundHalfAwayFromZero(-2.4), -2);
  assertEquals(roundHalfAwayFromZero(0), 0);
});

Deno.test("inputs JSON cannot hold: never reached, never a throw", () => {
  for (const goal of ["lose_fat", "build_muscle", "", null, undefined, 7]) {
    assertEquals(targetReached(goal, NaN, 78), false);
    assertEquals(targetReached(goal, Infinity, 78), false);
    assertEquals(targetReached(goal, 78, NaN), false);
    assertEquals(targetReached(goal, 78, Infinity), false);
    assertEquals(targetReached(goal, "78", 78), false);
    assertEquals(targetReached(goal, 78, "78"), false);
    assertEquals(targetReached(goal, null, 78), false);
    assertEquals(targetReached(goal, 78, undefined), false);
  }
});

Deno.test("a goal that is not text has no direction", () => {
  for (const goal of [null, undefined, 7, {}]) {
    assertEquals(targetReached(goal, 78.5, 78), true);
    assertEquals(targetReached(goal, 77.5, 78), true);
    assertEquals(targetReached(goal, 70, 78), false);
    assertEquals(targetReached(goal, 78.6, 78), false);
  }
});
