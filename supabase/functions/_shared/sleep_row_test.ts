// OI-727, rule 25: the port of the app's row rule, over the fixture the app's own test reads as well.
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { sleepHoursOfRow } from "./sleep_row.ts";

const fixture = JSON.parse(await Deno.readTextFile(new URL("./testdata/sleep_row_fixture.json", import.meta.url))) as {
  rows: Array<{ row: unknown; hours: number | null; note: string }>;
};

Deno.test("sleepHoursOfRow states the fixture's hours, row by row", () => {
  assert(fixture.rows.length >= 25);
  assert(fixture.rows.some((c) => c.hours === null) && fixture.rows.some((c) => c.hours !== null));
  for (const c of fixture.rows) assertEquals(sleepHoursOfRow(c.row), c.hours, c.note);
});

Deno.test("sleepHoursOfRow: what JSON cannot hold is no night either", () => {
  for (const v of [Number.NaN, Number.POSITIVE_INFINITY, Number.NEGATIVE_INFINITY, undefined]) {
    assertEquals(sleepHoursOfRow({ duration_hrs: v }), null, String(v));
  }
  assertEquals(sleepHoursOfRow(undefined), null);
});
