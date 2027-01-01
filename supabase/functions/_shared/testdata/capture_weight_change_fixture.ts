/**
 * Writes weight_change_fixture.json: the cases the ONE weight-change rule is held to by both languages
 * (`_shared/weight_change_test.ts`, test/contracts/weight_change_rule_parity_test.dart). It imports NOTHING from the
 * rule: every expected value is written out here (a change is the same IEEE subtraction the rule does).
 *
 *   ~/.deno/bin/deno run --allow-write=supabase/functions/_shared/testdata supabase/functions/_shared/testdata/capture_weight_change_fixture.ts
 *
 * `weight_change_test.ts` checks that `buildFixture()` equals the committed file, so a hand edit of the JSON fails.
 */

type Row = { date: unknown; weight_kg: unknown };
const R = (date: unknown, weight_kg: unknown): Row => ({ date, weight_kg });

interface Case {
  name: string;
  rows: Row[];
  from: string;
  to: string;
  keyLength: number;
  ins: [string, number][];
  expected: { change: number; anchorKey: string | null; fromKey: string } | null;
}

export function buildFixture() {
  const cases: Case[] = [];
  const c = (
    name: string,
    rows: Row[],
    from: string,
    to: string,
    keyLength: number,
    ins: [string, number][],
    change: [number, string | null, string] | null,
  ) =>
    cases.push({
      name,
      rows,
      from,
      to,
      keyLength,
      ins,
      expected: change === null ? null : { change: change[0], anchorKey: change[1], fromKey: change[2] },
    });

  c("anchor: the last inside minus the last weigh-in before the period",
    [R("2026-11-01", 80.0), R("2026-11-20", 79.0), R("2026-11-28", 78.6)], "2026-11-15", "2026-11-30", 10,
    [["2026-11-01", 80.0], ["2026-11-20", 79.0], ["2026-11-28", 78.6]], [78.6 - 80.0, "2026-11-01", "2026-11-01"]);
  c("no anchor, two inside: first to last",
    [R("2026-11-20", 79.0), R("2026-11-28", 78.6)], "2026-11-15", "2026-11-30", 10,
    [["2026-11-20", 79.0], ["2026-11-28", 78.6]], [78.6 - 79.0, null, "2026-11-20"]);
  c("no anchor, one inside: null",
    [R("2026-11-20", 79.0)], "2026-11-15", "2026-11-30", 10, [["2026-11-20", 79.0]], null);
  c("none inside: null (an earlier weigh-in alone states nothing)",
    [R("2026-11-01", 80.0)], "2026-11-15", "2026-11-30", 10, [["2026-11-01", 80.0]], null);
  c("the anchor may be of any age",
    [R("2025-05-01", 90.0), R("2026-11-20", 79.0)], "2026-11-15", "2026-11-30", 10,
    [["2025-05-01", 90.0], ["2026-11-20", 79.0]], [79.0 - 90.0, "2025-05-01", "2025-05-01"]);
  c("same day: the last in input order wins",
    [R("2026-11-20", 79.0), R("2026-11-20", 78.0), R("2026-11-28", 77.5)], "2026-11-15", "2026-11-30", 10,
    [["2026-11-20", 78.0], ["2026-11-28", 77.5]], [77.5 - 78.0, null, "2026-11-20"]);
  c("unreadable rows are dropped: a malformed, short or non-calendar date; a weight 0, negative, text or null",
    [
      R("garbage-date", 70.0), R("2026-11", 71.0), R("2026-02-30", 72.0), R("2026-11-16", 0), R("2026-11-17", -5.0),
      R("2026-11-18", "72"), R("2026-11-19", null), R("2026-11-20", 79.0), R("2026-11-28", 78.0),
    ],
    "2026-11-15", "2026-11-30", 10, [["2026-11-20", 79.0], ["2026-11-28", 78.0]], [78.0 - 79.0, null, "2026-11-20"]);
  c("a longer date counts by its first ten characters and, written later, wins its day",
    [R("2026-11-20", 79.0), R("2026-11-28", 78.5), R("2026-11-28T10:00:00", 78.2)], "2026-11-15", "2026-11-30", 10,
    [["2026-11-20", 79.0], ["2026-11-28", 78.2]], [78.2 - 79.0, null, "2026-11-20"]);
  c("month keys: an anchor two months back",
    [R("2026-01-05", 80.0), R("2026-01-25", 79.0), R("2026-03-20", 78.0)], "2026-03", "2026-03", 7,
    [["2026-01-05", 80.0], ["2026-01-25", 79.0], ["2026-03-20", 78.0]], [78.0 - 79.0, "2026-01-25", "2026-01-25"]);
  c("month keys: no anchor, two inside the month",
    [R("2026-01-05", 80.0), R("2026-01-25", 79.0), R("2026-03-20", 78.0)], "2026-01", "2026-01", 7,
    [["2026-01-05", 80.0], ["2026-01-25", 79.0], ["2026-03-20", 78.0]], [79.0 - 80.0, null, "2026-01-05"]);
  c("rows out of date order: sorted by day (B-pass B-F2)",
    [R("2026-11-28", 78.6), R("2026-11-01", 80.0), R("2026-11-20", 79.0)], "2026-11-15", "2026-11-30", 10,
    [["2026-11-01", 80.0], ["2026-11-20", 79.0], ["2026-11-28", 78.6]], [78.6 - 80.0, "2026-11-01", "2026-11-01"]);
  c("day keys: weigh-ins ON from and ON to count, the day before from is the anchor, a day after to is ignored (B-pass B-F2)",
    [R("2026-11-14", 81.0), R("2026-11-15", 80.5), R("2026-11-30", 79.5), R("2026-12-01", 70.0)],
    "2026-11-15", "2026-11-30", 10,
    [["2026-11-14", 81.0], ["2026-11-15", 80.5], ["2026-11-30", 79.5], ["2026-12-01", 70.0]],
    [79.5 - 81.0, "2026-11-14", "2026-11-14"]);
  c("day keys, no anchor: a weigh-in ON from is the first inside (B-pass B-F2)",
    [R("2026-11-15", 80.5), R("2026-11-30", 79.5)], "2026-11-15", "2026-11-30", 10,
    [["2026-11-15", 80.5], ["2026-11-30", 79.5]], [79.5 - 80.5, null, "2026-11-15"]);

  const text_cases = [
    { x: 0.05, round: 0.1, text: "+0.1 kg" },
    { x: -0.05, round: -0.1, text: "\u22120.1 kg" },
    { x: 0.25, round: 0.3, text: "+0.3 kg" },
    { x: -0.25, round: -0.3, text: "\u22120.3 kg" },
    { x: -0.04, round: 0, text: "0.0 kg" },
    { x: 0.0, round: 0, text: "0.0 kg" },
    { x: 1.25, round: 1.3, text: "+1.3 kg" },
    { x: 72.45 - 72.4, round: 0, text: "0.0 kg" },
    { x: 78.6 - 80.0, round: -1.4, text: "\u22121.4 kg" },
    { x: null, round: null, text: "\u2014" },
  ];

  return {
    _comment:
      "OI-538 Landing 4e-ii-a2-i: the ONE weight-change rule. Read by supabase/functions/_shared/weight_change_test.ts and test/contracts/weight_change_rule_parity_test.dart (the app's own weighIns / weightChangeOver / weightChangeText / roundChange, rows fed through weightEntriesOf). Change values come from the same IEEE subtraction (compare within 1e-9); texts compare exactly. Written by capture_weight_change_fixture.ts (weight_change_test.ts checks the two agree): never edit by hand.",
    cases,
    text_cases,
  };
}

export function fixtureText(): string {
  return JSON.stringify(buildFixture(), null, 1) + "\n";
}

if (import.meta.main) {
  const out = new URL("./weight_change_fixture.json", import.meta.url);
  await Deno.writeTextFile(out, fixtureText());
  console.log(`wrote ${out.pathname}`);
}
