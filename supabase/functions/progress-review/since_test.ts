import { assertEquals } from "https://deno.land/std@0.224.0/testing/asserts.ts";
import { addDaysToKey } from "../_shared/schedule_rows.ts";
import type { Finding } from "./contract.ts";
import { SINCE, sinceOf, type StoredReview } from "./since.ts";

const TODAY = "2027-06-10";
const f = (code: string, values: Record<string, unknown> = {}): Finding => ({ code, values });
const set = (kg: number, reps = 5) => ({ kg, reps });
const lift = (code: string, name: string, from: unknown, to: unknown) => f(code, { lift: name, from, to });
const food = (good_days: number, window_days = 28) => f(good_days > 14 ? "logging_good" : "logging_thin", { good_days, window_days });

/** A review stored `ago` days before today, at noon in India. */
const stored = (ago: number, ...findings: Finding[]): StoredReview => ({
  created_at: `${addDaysToKey(TODAY, -ago)}T06:30:00+00:00`,
  review: { findings: findings.map((x, i) => ({ id: `f${i + 1}`, kind: "win", ...x })) },
});
const says = (now: Finding[], ...earlier: StoredReview[]) => {
  const since = sinceOf(now, earlier, TODAY);
  return since && [since.day, ...since.lines.map((l) => [l.code, l.values])];
};
const codes = (now: Finding[], then: Finding[]) => sinceOf(now, [stored(100, ...then)], TODAY)?.lines.map((l) => l.code) ?? [];

Deno.test("a lift, protein and the food log: then and now, each with the sentence of its code", () => {
  const since = sinceOf(
    [lift("lift_up", "Squat", set(95), set(100)), f("protein_even"), food(22)],
    [stored(100, food(6), f("protein_short", { slot: "lunch" }), lift("lift_steady", "squat", set(75), set(80)))],
    TODAY,
  );
  assertEquals(since, {
    day: "2027-03-02",
    lines: [
      { code: "since_lift", text: SINCE.since_lift, values: { lift: "Squat", before: set(80), now: set(100) } },
      { code: "since_protein_enough", text: SINCE.since_protein_enough, values: {} },
      { code: "since_logging", text: SINCE.since_logging, values: { before_days: 6, window_days: 28, good_days: 22 } },
    ],
  });
});

Deno.test("what got worse is said the same way", () => {
  assertEquals(
    says([lift("lift_down", "Squat", set(95), set(80)), f("protein_short", { slot: "dinner" }), food(3)], stored(60, lift("lift_up", "Squat", set(95), set(100)), f("protein_even"), food(20))),
    [
      "2027-04-11",
      ["since_lift", { lift: "Squat", before: set(100), now: set(80) }],
      ["since_protein_short", {}],
      ["since_logging", { before_days: 20, window_days: 28, good_days: 3 }],
    ],
  );
});

Deno.test("a lift: only one that is in both, with repetitions, and not what its own line says", () => {
  const now = lift("lift_up", "Squat", set(95), set(100));
  const then = (to: unknown, name = "Squat") => [lift("lift_up", name, set(1), to)];
  assertEquals(codes([now], then(set(80))), ["since_lift"]);
  assertEquals(codes([now], then(set(80), "Front Squat")), []);
  assertEquals(codes([now], then(set(100))), [], "the same set");
  assertEquals(codes([now], then(set(100, 4))), ["since_lift"], "one repetition more");
  assertEquals(codes([now], then(set(95))), [], "the review's own line starts there");
  assertEquals(codes([now], then(set(95, 6))), ["since_lift"]);
  assertEquals(codes([now], then(set(80, 0))), []);
  assertEquals(codes([lift("lift_up", "Squat", set(95), set(100, 0))], then(set(80))), []);
  // From a set without repetitions: that is no set the comparison could repeat.
  assertEquals(codes([lift("lift_up", "Squat", set(80, 0), set(100))], then(set(80))), ["since_lift"]);
  const three = ["A", "B", "C"].map((n) => lift("lift_up", n, set(95), set(100)));
  assertEquals(
    says(three, stored(100, ...["C", "A"].map((n) => lift("lift_down", n, set(1), set(80)))))?.slice(1).map((l) => (l[1] as { lift: string }).lift),
    ["A", "C"],
    "in the order of the review it stands in",
  );
});

Deno.test("protein: only when it changed; a review without a word about it says nothing", () => {
  const [even, short] = [f("protein_even"), f("protein_short", { slot: "lunch" })];
  assertEquals([codes([even], [even]), codes([short], [short]), codes([even], []), codes([], [even])], [[], [], [], []]);
  assertEquals([codes([even], [short]), codes([short], [even])], [["since_protein_enough"], ["since_protein_short"]]);
});

Deno.test("the food log: four days more or less, over the same number of days", () => {
  for (const [then, now, comes] of [[10, 14, true], [14, 10, true], [10, 13, false], [13, 10, false], [10, 10, false]] as const) {
    assertEquals(codes([food(now)], [food(then)]).length, comes ? 1 : 0, `${then} ${now}`);
  }
  assertEquals(codes([food(20)], [food(5, 21)]), []);
  assertEquals(codes([food(20)], []), []);
});

Deno.test("from 56 to 370 days ago, by the day in India", () => {
  const now = [f("protein_even")], then = f("protein_short", { slot: "lunch" });
  const day = (ago: number) => says(now, stored(ago, then))?.[0] ?? null;
  assertEquals([day(55), day(56), day(370), day(371)], [null, "2027-04-15", "2026-06-05", null]);
  const at = (created_at: string) => says(now, { ...stored(0, then), created_at })?.[0] ?? null;
  assertEquals(at("2027-04-15T18:29:59+00:00"), "2027-04-15");
  assertEquals(at("2027-04-15T18:30:00+00:00"), null, "midnight in India: 55 days ago");
});

Deno.test("a lift's own line and the card never speak of the same days", () => {
  // The best set of the four weeks before is 95 now and was 92.5 at the review of five weeks ago: a day's difference.
  const now = [lift("lift_up", "Squat", set(95), set(100))];
  for (const ago of [28, 33, 55]) assertEquals(says(now, stored(ago, lift("lift_up", "Squat", set(90), set(92.5)))), null, `${ago}`);
  assertEquals(says(now, stored(56, lift("lift_up", "Squat", set(90), set(92.5))))?.length, 2);
});

Deno.test("of several: the oldest of the right age that differs, however much a later one would say, whatever their order", () => {
  const now = [lift("lift_up", "Squat", set(95), set(100)), f("protein_even")];
  const [short, squat] = [f("protein_short", { slot: "lunch" }), (kg: number) => lift("lift_up", "Squat", set(1), set(kg))];
  const same = stored(360, f("protein_even")), old = stored(300, short), both = stored(90, short, squat(90)), near = stored(5, short, squat(1));
  const gone = stored(400, short, squat(50));
  for (const all of [[near, both, old, same, gone], [gone, same, old, both, near], [both, gone, near, old, same]]) {
    assertEquals(says(now, ...all)?.[0], "2026-08-14");
  }
  assertEquals(says(now, near, both, same)?.[0], "2027-03-12", "the older one says nothing: the next");
  assertEquals(says(now), null);
  assertEquals(says(now, stored(100, f("goal_held"))), null);
});

Deno.test("a stored review of another shape gives no line and no error", () => {
  const now = [lift("lift_up", "Squat", set(95), set(100)), f("protein_even"), food(20)];
  const of = (review: unknown) => says(now, { created_at: "2027-03-02T06:30:00+00:00", review: review as StoredReview["review"] });
  for (
    const findings of [
      undefined, null, "x", {}, [null], ["x"], [{}], [{ code: "lift_up" }], [{ code: "lift_up", values: null }], [{ code: 7, values: {} }],
      [{ code: "a_new_code", values: { lift: "Squat", to: set(80) } }], [{ code: "constructor", values: {} }],
      [{ code: "lift_up", values: {} }], [{ code: "lift_up", values: { lift: "Squat", to: { kg: "80", reps: 5 } } }],
      [{ code: "lift_up", values: { lift: "Squat", to: { kg: 0, reps: 5 } } }], [{ code: "lift_up", values: { lift: "Squat", to: 80 } }],
      [{ code: "logging_thin", values: { window_days: 28 } }], [{ code: "logging_thin", values: { good_days: "3", window_days: 28 } }],
    ]
  ) assertEquals(of({ findings }), null, JSON.stringify(findings));
  assertEquals(of(null), null);
});
