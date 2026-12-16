// OI-597: the port of the app's days-left rule over the shared fixture (the Dart side,
// test/contracts/days_until_expiry_parity_test.dart, runs the app's own code on the SAME file).
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { daysUntilExpiryAt, expiryDaysText } from "./days_until_expiry.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/days_until_expiry_fixture.json", import.meta.url)),
) as { cases: Array<{ note: string; now_iso: string; end_iso: string; days: number; text: string }> };

Deno.test("the fixture covers 0, 1, 2 and 3 days and a past end", () => {
  const days = new Set(fixture.cases.map((c) => c.days));
  for (const d of [0, 1, 2, 3]) assert(days.has(d), `a ${d}-day case`);
  assert(fixture.cases.some((c) => Date.parse(c.end_iso) < Date.parse(c.now_iso)), "a past end");
});

for (const c of fixture.cases) {
  Deno.test(`daysUntilExpiryAt fixture: ${c.note} -> ${c.days}, "${c.text}"`, () => {
    const got = daysUntilExpiryAt(Date.parse(c.end_iso), Date.parse(c.now_iso));
    // Object.is: a sub-day past end must be +0, never -0 (Math.trunc alone gives -0).
    assert(Object.is(got, c.days), `got ${Object.is(got, -0) ? "-0" : got}, want ${c.days}`);
    assertEquals(expiryDaysText(got), c.text);
  });
}
