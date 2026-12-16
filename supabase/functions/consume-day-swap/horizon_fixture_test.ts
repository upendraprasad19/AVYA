// OI-594 (rule 25): the server's horizon rule, validateWeekStart, over the fixture the app's
// DaySwapRules.swapHorizonOf is tested on (test/contracts/day_swap_horizon_parity_test.dart).
// The week of a fixture `date` is taken with the shared istMondayDateStr, never a second Monday rule.
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { MAX_WEEKS_AHEAD, validateWeekStart } from "./logic.ts";
import { istMondayDateStr } from "../_shared/ist_date.ts";

const fixture = JSON.parse(
  await Deno.readTextFile(new URL("../_shared/testdata/day_swap_horizon_fixture.json", import.meta.url)),
) as {
  max_weeks_ahead: number;
  cases: Array<{ now_iso: string; date: string; result: "past" | "ok" | "tooFar"; note: string }>;
};

Deno.test("the fixture states the server's limit", () => {
  assertEquals(fixture.max_weeks_ahead, MAX_WEEKS_AHEAD);
});

for (const c of fixture.cases) {
  Deno.test(`validateWeekStart horizon fixture: ${c.note} -> ${c.result}`, () => {
    const monday = istMondayDateStr(new Date(`${c.date}T12:00:00+05:30`));
    const r = validateWeekStart(monday, new Date(c.now_iso));
    const got = r.ok
      ? "ok"
      : r.error === "week_start_in_past"
      ? "past"
      : r.error === "week_start_too_far_ahead"
      ? "tooFar"
      : r.error;
    assertEquals(got, c.result);
  });
}
