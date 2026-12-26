// AS6d-1: the server port of the Progress Review's safety rule. The Dart side reads the same fixture:
// test/contracts/review_safety_parity_test.dart.
//   ~/.deno/bin/deno test --no-check --allow-read --node-modules-dir=none supabase/functions/_shared/review_safety_test.ts
import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { ageYearsOn } from "./age_years.ts";
import { goalChangeDay, reviewSafetyFlags } from "./review_safety.ts";
import { buildFixture } from "./testdata/capture_review_safety_fixture.ts";
import { type WeighIn, weighIns } from "./weight_change.ts";
import { weightMovementOf, weightTrend } from "./weight_trend.ts";

const text = await Deno.readTextFile(new URL("./testdata/review_safety_fixture.json", import.meta.url));
const fixture = JSON.parse(text) as ReturnType<typeof buildFixture>;
const rows = (weigh: [string, unknown][]): WeighIn[] => weighIns(weigh.map(([date, weight_kg]) => ({ date, weight_kg })));

Deno.test("the committed fixture is what its script writes", () => {
  assertEquals(text, JSON.stringify(buildFixture(), null, 1) + "\n");
});

for (const c of fixture.cases) {
  Deno.test(`flags: ${c.name}`, () => {
    assertEquals(reviewSafetyFlags(c.profile, rows(c.weigh), fixture.today, c.since).sort(), [...c.expected].sort());
  });
}

const ADULT = fixture.cases[0].profile;
for (const c of fixture.trends) {
  Deno.test(`trend: ${c.name}`, () => {
    const t = weightTrend(rows(c.weigh), fixture.today, c.since);
    assertEquals([t?.kgPerWeek ?? null, weightMovementOf(t)], [c.kgPerWeek, c.movement]);
    assertEquals(reviewSafetyFlags(ADULT, rows(c.weigh), fixture.today, c.since), c.rapidLoss ? ["rapid_loss"] : []);
  });
}

for (const [at, day] of fixture.days) {
  Deno.test(`the day of ${JSON.stringify(at)}`, () => assertEquals(goalChangeDay(at), day));
}

Deno.test("29 February: 18 on 1 March of a year without one, on the day itself in one with it", () => {
  assertEquals([ageYearsOn("2008-02-29", "2026-02-28"), ageYearsOn("2008-02-29", "2026-03-01")], [17, 18]);
  assertEquals([ageYearsOn("2008-02-29", "2028-02-28"), ageYearsOn("2008-02-29", "2028-02-29")], [19, 20]);
});

Deno.test("a day key that is none: nothing is known", () => {
  assertEquals(reviewSafetyFlags({ ...ADULT, date_of_birth: "2015-01-01" }, [], "today"), ["age_unknown", "safety_unknown"]);
});
