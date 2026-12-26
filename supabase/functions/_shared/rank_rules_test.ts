// OI-538 Landing 4b-i: the rank inputs the server ports from the app, over the fixtures the Dart test
// (test/contracts/server_rank_rules_parity_test.dart) runs through the app's own code.
// Run: deno test --no-check --allow-all --node-modules-dir=none supabase/functions/_shared/rank_rules_test.ts
import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  daysSinceLastWorkoutIst,
  kRankGates,
  kRankLadder,
  type EvalState,
  parseStampMs,
  qualifies,
  rankDisplayName,
  rankServiceDaysOf,
  rankServiceWeeksOf,
} from "./rank_engine.ts";

const gap = JSON.parse(await Deno.readTextFile(new URL("./testdata/rank_gap_fixture.json", import.meta.url)));
const weeks = JSON.parse(await Deno.readTextFile(new URL("./testdata/rank_weeks_fixture.json", import.meta.url)));

Deno.test("rank_gap_fixture: daysSinceLastWorkoutIst", () => {
  assert(gap.cases.length >= 10);
  for (const c of gap.cases) assertEquals(daysSinceLastWorkoutIst(c.last, c.today), c.days, c.name);
});

Deno.test("rank_weeks_fixture: rankServiceDaysOf (server column)", () => {
  assert(weeks.cases.length >= 10);
  for (const c of weeks.cases) {
    const now = Date.parse(c.now);
    assertEquals(rankServiceDaysOf(c.onboarding_completed_at, c.created_at, now), c.server_days ?? null, c.name);
    const w = c.server_days === null || c.server_days === undefined ? null : Math.floor(c.server_days / 7);
    assertEquals(rankServiceWeeksOf(c.onboarding_completed_at, c.created_at, now), w, c.name);
  }
});

Deno.test("parseStampMs: impossible times and zoneless strings are refused", () => {
  assertEquals(parseStampMs("2031-02-30T00:00:00Z"), null);
  assertEquals(parseStampMs("2031-06-08T24:00:00Z"), null);
  assertEquals(parseStampMs("2031-06-08T12:00:00"), null);
  assertEquals(parseStampMs("2031-06-08T12:00:00+05:75"), null);
  assertEquals(parseStampMs("2031-06-08T12:00Z"), Date.parse("2031-06-08T12:00:00Z"));
});

const base: EvalState = {
  streak: 999,
  totalWorkouts: 999,
  weeksSinceSignup: 52,
  deploymentsComplete: 9,
  lastWorkoutDaysAgo: null,
  completionRateProvider: () => 1,
};

Deno.test("qualifies: a non-finite weeks value passes no rung (NaN < x is false)", async () => {
  assertEquals(await qualifies("SD1", { ...base, weeksSinceSignup: Number.NaN }), false);
  assertEquals(await qualifies("SD1", { ...base, weeksSinceSignup: Number.POSITIVE_INFINITY }), false);
  assertEquals(await qualifies("SD1", { ...base, weeksSinceSignup: 1 }), true);
});

Deno.test("qualifies: MCPO gap 15 blocks, 14 and null pass; a failed completion read (-1) blocks", async () => {
  assertEquals(await qualifies("MCPO", { ...base, lastWorkoutDaysAgo: 15 }), false);
  assertEquals(await qualifies("MCPO", { ...base, lastWorkoutDaysAgo: 14 }), true);
  assertEquals(await qualifies("MCPO", { ...base, lastWorkoutDaysAgo: null }), true);
  assertEquals(await qualifies("MCPO", { ...base, completionRateProvider: () => -1 }), false);
});

// OI-538 Landing 4b-ii-a: the ladder and every gate field against the fixture the Dart test reads
// against kRankLadder / kRankGates (replaces the hand mirror test/rank_service/server_client_parity_test.dart).
const ladder = JSON.parse(await Deno.readTextFile(new URL("./testdata/rank_ladder_fixture.json", import.meta.url)));

Deno.test("rank_ladder_fixture: kRankLadder and kRankGates, every field", () => {
  const fields = [
    "streakAtLeast",
    "totalWorkoutsAtLeast",
    "deploymentsCompleteAtLeast",
    "minWeeksSinceSignup",
    "maxGapDays",
    "completionRateMinimum",
    "completionRateWindowWeeks",
  ];
  assertEquals(kRankLadder.map((e) => e.code), ladder.rungs.map((r: { code: string }) => r.code));
  assertEquals(Object.keys(kRankGates).sort(), ladder.rungs.map((r: { code: string }) => r.code).sort());
  for (const r of ladder.rungs) {
    const e = kRankLadder.find((x) => x.code === r.code)!;
    assertEquals([e.ordinal, e.minWeeks, e.isTerminal], [r.ordinal, r.min_weeks, r.is_terminal], r.code);
    // OI-615: the one server reader of a rank's name, against the fixture the Dart test reads.
    assertEquals(rankDisplayName(r.code), r.display_name, `${r.code} display name`);
    const g = kRankGates[r.code] as Record<string, number | undefined>;
    for (const f of fields) assertEquals(g[f] ?? null, r.gate[f], `${r.code}.${f}`);
    assertEquals(Object.keys(g).filter((k) => !fields.includes(k)), [], `${r.code}: a gate field the fixture does not know`);
  }
});
