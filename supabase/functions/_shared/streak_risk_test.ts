// OI-598: the port of the app's "streak at risk" rule over the shared fixture (the Dart side,
// test/contracts/streak_risk_parity_test.dart, runs the app's own rule on the SAME file).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { STREAK_RISK_MIN_DAYS, streakRiskEligible } from "./streak_risk.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/streak_risk_fixture.json", import.meta.url)),
) as { min_days: number; cases: Array<{ days: number; eligible: boolean }> };

Deno.test("the fixture's threshold is the port's, and it holds both sides of it", () => {
  assertEquals(fixture.min_days, STREAK_RISK_MIN_DAYS);
  assert(fixture.cases.some((c) => c.days === fixture.min_days && c.eligible));
  assert(fixture.cases.some((c) => c.days === fixture.min_days - 1 && !c.eligible));
});

for (const c of fixture.cases) {
  Deno.test(`streakRiskEligible fixture: ${c.days} days -> ${c.eligible}`, () => {
    assertEquals(streakRiskEligible(c.days), c.eligible);
  });
}

Deno.test("an unreadable streak is never warned", () => {
  assertEquals(streakRiskEligible(Number.NaN), false);
});
