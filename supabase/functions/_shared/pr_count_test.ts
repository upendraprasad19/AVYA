// OI-602 (rule 25): the PR count is the app's, one per exercise name per day. Fixture shared with
// test/contracts/server_pr_count_parity_test.dart, which proves `expected_flags` are `prFlagsOf`'s own answers.
import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { countPrRows } from "./pr_count.ts";
import { prNameKey } from "./pr_value.ts";

interface Case {
  name: string;
  rows: Array<{ exercise_name: string; date?: string }>;
  expected_flags: boolean[];
  expected_count: number;
}
const fixture = JSON.parse(
  await Deno.readTextFile(new URL("./testdata/pr_count_fixture.json", import.meta.url)),
) as { cases: Case[] };

for (const c of fixture.cases) {
  Deno.test(`countPrRows: ${c.name}`, () => {
    assertEquals(c.rows.length, c.expected_flags.length);
    const n = countPrRows(c.rows.map((r, i) => ({
      isPr: c.expected_flags[i],
      nameKey: prNameKey(r.exercise_name),
      day: r.date ?? null,
    })));
    assertEquals(n, c.expected_count);
  });
}

Deno.test("countPrRows: two flagged rows of ONE name on one day count once; two names count twice", () => {
  const row = (name: string, day: string | null, isPr = true) => ({ isPr, nameKey: prNameKey(name), day });
  assertEquals(countPrRows([row("Bench", "2026-12-01"), row(" bench", "2026-12-01")]), 1);
  assertEquals(countPrRows([row("Bench", "2026-12-01"), row("Squat", "2026-12-01")]), 2);
  assertEquals(countPrRows([row("Bench", "2026-12-01"), row("Bench", "2026-12-02")]), 2);
  assertEquals(countPrRows([row("Bench", null), row("Bench", "2026-12-02", false)]), 0);
});
