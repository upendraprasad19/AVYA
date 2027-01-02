// OI-608 (rule 25): the server's promo-price port against the fixture the app's Dart test reads too, plus a
// range guard that a later edit of the port cannot pass silently.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { discountedPaise } from "./promo_price.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/promo_price_fixture.json", import.meta.url)),
) as { cases: Array<{ base_paise: number; pct: number; paise: number; note: string }> };

Deno.test("promo_price_fixture.json has the plan prices and the half-paise cases", () => {
  assertEquals(fixture.cases.length >= 25, true);
  assertEquals(fixture.cases.some((c) => c.base_paise === 34900 && c.pct === 15 && c.paise === 29665), true);
  assertEquals(fixture.cases.some((c) => c.base_paise === 34901 && c.pct === 50 && c.paise === 17451), true);
});

for (const c of fixture.cases) {
  Deno.test(`discountedPaise: ${c.note} -> ${c.paise}`, () => {
    const got = discountedPaise(c.base_paise, c.pct);
    assertEquals(got, c.paise);
    assertEquals(Object.is(got, -0), false);
  });
}

Deno.test("range guard: equals the seven pre-OI-608 server copies for every stored discount and base", () => {
  // The expression every payment function wrote by hand before OI-608, kept here as the reference.
  const before = (b: number, p: number) => Math.round(b * (100 - p) / 100);
  let checked = 0;
  for (let p = 0; p <= 100; p++) {
    for (const b of [34900, 299900]) {
      assertEquals(discountedPaise(b, p), before(b, p), `base ${b} pct ${p}`);
      checked++;
    }
  }
  for (let p = 1; p <= 90; p++) {
    for (let b = 1; b <= 20000; b++) {
      if (discountedPaise(b, p) !== before(b, p)) {
        throw new Error(`base ${b} pct ${p}: ${discountedPaise(b, p)} != ${before(b, p)}`);
      }
      checked++;
    }
  }
  assertEquals(checked, 202 + 90 * 20000);
});
