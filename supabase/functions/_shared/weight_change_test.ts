// OI-538 Landing 4e-ii-a2-i: the server port of the app's weight-change rule over the shared fixture (the Dart side
// runs the same file in test/contracts/weight_change_rule_parity_test.dart).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { roundChange, weighIns, weightChangeOver, weightChangeText } from "./weight_change.ts";
import { fixtureText } from "./testdata/capture_weight_change_fixture.ts";

interface FixtureCase {
  name: string;
  rows: Array<{ date: unknown; weight_kg: unknown }>;
  from: string;
  to: string;
  keyLength: number;
  ins: Array<[string, number]>;
  expected: { change: number; anchorKey: string | null; fromKey: string } | null;
}
const fixtureRaw = await Deno.readTextFile(new URL("./testdata/weight_change_fixture.json", import.meta.url));
const fixture = JSON.parse(fixtureRaw) as {
  cases: FixtureCase[];
  text_cases: Array<{ x: number | null; round: number | null; text: string }>;
};

Deno.test("the committed fixture is exactly what capture_weight_change_fixture.ts writes (4e-ii-a2-ii-a)", () => {
  assertEquals(fixtureRaw, fixtureText());
});

Deno.test("the fixture holds every branch", () => {
  assert(fixture.cases.length >= 10);
  assert(fixture.cases.some((c) => c.expected === null));
  assert(fixture.cases.some((c) => c.expected?.anchorKey));
  assert(fixture.cases.some((c) => c.expected && c.expected.anchorKey === null));
});

for (const c of fixture.cases) {
  Deno.test(`weighIns + weightChangeOver: ${c.name}`, () => {
    const ins = weighIns(c.rows);
    assertEquals(ins, c.ins);
    const wc = weightChangeOver(ins, c.from, c.to, c.keyLength);
    if (c.expected === null) {
      assertEquals(wc, null);
    } else {
      assert(wc !== null);
      assert(Math.abs(wc.change - c.expected.change) < 1e-9, `${wc.change} vs ${c.expected.change}`);
      assertEquals(wc.anchorKey, c.expected.anchorKey);
      assertEquals(wc.fromKey, c.expected.fromKey);
    }
  });
}

for (const t of fixture.text_cases) {
  Deno.test(`roundChange / weightChangeText: ${t.x}`, () => {
    if (t.x === null) {
      assertEquals(weightChangeText(null), t.text);
      return;
    }
    assertEquals(roundChange(t.x), t.round);
    assert(!Object.is(roundChange(t.x), -0), "never -0");
    assertEquals(weightChangeText(t.x), t.text);
  });
}

Deno.test("TS only: NaN and Infinity weights are dropped (JSON cannot carry them; a server row is not pre-filtered)", () => {
  assertEquals(
    weighIns([
      { date: "2026-11-20", weight_kg: NaN },
      { date: "2026-11-21", weight_kg: Infinity },
      { date: "2026-11-22", weight_kg: 79 },
    ]),
    [["2026-11-22", 79]],
  );
});
