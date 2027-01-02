// First month 6: what the digest says about who comes back. The counting: test/sql/founder_first_month_counts_local.sh.
import { assert, assertEquals, assertStringIncludes, assertThrows } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { firstMonthCountsOf, firstMonthLines } from "./first_month_counts.ts";
import { buildDigestText, gatherDigestInput } from "./founder_digest_content.ts";

const counts = {
  joined: 12, next_day: 4, signed_up: 10, older_app: 0, time_set: 7, push_on: 6, first_workout: 3, first_meal: 5,
  fortnight: 9, three_workouts: 1, month_joined: 9, month_here: 1, next_unknown: 0, month_unknown: 0, marked: 5,
  missed: { no_time: 4, too_tired: 2, forgot: 1, no_gym: 1, other: 2 },
};

/** A database that answers this function with `reply` and everything else with nothing. */
// deno-lint-ignore no-explicit-any
function db(reply: { data: unknown; error: unknown }): any {
  // deno-lint-ignore no-explicit-any
  const b: any = new Proxy({}, {
    get: (_t, k) => k === "then" ? (r: (v: unknown) => void) => r({ data: [], error: null, count: 0 }) : () => b,
  });
  return {
    from: () => b,
    rpc: (fn: string) => Promise.resolve(fn === "founder_first_month_counts" ? reply : { data: [], error: null }),
  };
}
const textOf = async (reply: { data: unknown; error: unknown }) =>
  buildDigestText(await gatherDigestInput(db(reply), new Date("2027-01-31T02:30:00Z")));

Deno.test("the agreed lines", () => {
  assertEquals(firstMonthLines(firstMonthCountsOf(counts)), [
    "Joined last week: 12. Back next day: 4. First workout: 3.",
    "Joined 4 weeks ago: 9. Still here: 1.",
    "Of those who joined last week:",
    "finished sign-up 10 · set a workout time 7 · allowed notifications 6 · first workout 3 · first meal 5",
    "3 workouts in 14 days: 1 of 9 who joined 2 to 3 weeks ago",
    "Missed, last 7 days: No time 4, Too tired 2, Forgot 1, No gym 1, Sick 0, Hurt 0, Other 2.",
  ]);
});

Deno.test("what cannot be known yet is left out, an older app is said", () => {
  const lines = firstMonthLines(firstMonthCountsOf({ ...counts, next_day: null, month_joined: null, month_here: null, older_app: 2 }));
  assertEquals(lines[0], "Joined last week: 12. First workout: 3.");
  assert(!lines.join("\n").includes("4 weeks ago"));
  assert(lines.includes("(2 on an older app: time and notifications not known)"));
  const older = firstMonthLines(firstMonthCountsOf({ ...counts, next_unknown: 3, month_unknown: 2 }));
  assertEquals(older[0], "Joined last week: 12. Back next day: 4 (3 not known: older app). First workout: 3.");
  assertEquals(older[1], "Joined 4 weeks ago: 9. Still here: 1 (2 not known: older app).");
});

Deno.test("an empty list of test accounts is said", () => {
  assertEquals(firstMonthLines(firstMonthCountsOf({ ...counts, marked: 0 })).at(-1), "No test account is marked: testers are counted too.");
});

Deno.test("a missing number is unreadable, never zero", () => {
  for (const key of Object.keys(counts)) {
    const { [key]: _, ...rest } = counts as Record<string, unknown>;
    assertThrows(() => firstMonthCountsOf(rest), Error, key);
  }
  for (const bad of [null, "x", { ...counts, joined: "12" }, { ...counts, joined: null }, { ...counts, missed: { sick: "1" } }]) {
    assertThrows(() => firstMonthCountsOf(bad));
  }
});

Deno.test("in the digest: the block, or that it could not be read, and the rest either way", async () => {
  const text = await textOf({ data: counts, error: null });
  assertStringIncludes(text, "<b>Who comes back</b>\nJoined last week: 12. Back next day: 4. First workout: 3.\n");
  for (const reply of [{ data: null, error: { message: "timeout" } }, { data: null, error: null }]) {
    const broken = await textOf(reply);
    assert(/Who comes back<\/b>\n[^\n]*unreadable/.test(broken), broken);
    assert(!broken.includes("Joined last week"));
    assertStringIncludes(broken, "<b>Account totals</b>");
  }
});
