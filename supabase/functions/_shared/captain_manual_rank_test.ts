// OI-538 Landing 4b-ii-b: the manual's rank text is written from the app's own tables (LADDER, GATES, the ceremony
// formatter), so it cannot drift from the rule the app and the cron use (founder ruling (c)).
import { assert, assertEquals, assertStringIncludes, assertThrows } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { captainManual, PARITY_MANUAL_NEW, PARITY_MANUAL_PAIRS, rankLadderManual } from "./captain_manual.ts";
import { GATES, LADDER } from "./rank_engine.ts";
import { rankDisplayFor } from "./ceremony_text.ts";
import { getPromotionStatusTool } from "./tools/progress/getPromotionStatus.ts";

const ladder = () => rankLadderManual(LADDER, GATES, rankDisplayFor);

Deno.test("the ladder passage words each rung's gates as the app does", () => {
  const p = ladder();
  for (const line of [
    "One ladder, earned in order. Every gate of a rung must hold, and weeks of service always count. No rung is skipped and a rank is never taken back.",
    "1. Seaman 2nd Class (SD2) — earned at induction",
    "2. Seaman 1st Class (SD1) — a 7-workout streak + 1 week of service",
    "4. Petty Officer (PO) — a 30-workout streak + 12 weeks of service + 2 deployments completed",
    "6. Master Chief Petty Officer (MCPO) — 52 weeks of service + the last workout no more than 14 days ago + 80% completion over the last 12 weeks",
    "7. Sub Lieutenant (SubLt) — 2 years of service + 80% completion over the last 26 weeks",
    "8. Lieutenant (Lt) — 2.5 years of service + 80% completion over the last 26 weeks",
    "11. Captain (Capt) — 5 years of service + 85% completion over the last 2 years",
    "A gap of more than 14 IST days since the last workout blocks MCPO and every rung above it while it lasts (the ladder is earned in order, so MCPO is re-checked before any higher rung); training again clears that gate, but 80% completion over the last 12 weeks must also hold, so a long break can take weeks to recover from. Nothing is lost; no rank is ever taken back.",
  ]) assertStringIncludes(p, line);
  assertEquals(p.split("\n").filter((l) => /^\d+\. /.test(l)).length, LADDER.length);
});

Deno.test("a mutated clone of GATES changes the passage and the MCPO lines", () => {
  const clone = structuredClone(GATES);
  clone.LS.streakAtLeast = 21;
  clone.MCPO.maxGapDays = 10;
  clone.MCPO.completionRateMinimum = 0.75;
  clone.SD1.totalWorkoutsAtLeast = 5;
  const p = rankLadderManual(LADDER, clone, rankDisplayFor);
  assertStringIncludes(p, "3. Leading Seaman (LS) — a 21-workout streak + 4 weeks of service");
  assertStringIncludes(p, "2. Seaman 1st Class (SD1) — a 7-workout streak + 5 total workouts + 1 week of service");
  assertStringIncludes(p, "A gap of more than 10 IST days since the last workout blocks MCPO");
  assertStringIncludes(p, "but 75% completion over the last 12 weeks must also hold");
  assert(p !== ladder());
});

Deno.test("an unknown RankGate key throws", () => {
  const clone = structuredClone(GATES) as Record<string, Record<string, number>>;
  clone.PO.streakAtMost = 5;
  // deno-lint-ignore no-explicit-any
  assertThrows(() => rankLadderManual(LADDER, clone as any, rankDisplayFor), Error, "unknown RankGate key streakAtMost");
});

Deno.test("the address block groups codes by the ceremony's own address", () => {
  assertEquals(
    PARITY_MANUAL_NEW.rankAddress,
    [
      "RANK-AWARE ADDRESS (use snapshot.current_rank.code):",
      '- SD2 → "Recruit"',
      '- SD1 / LS → "Sailor"',
      '- PO → "Petty Officer" or rank',
      '- CPO → "Chief" or rank',
      '- MCPO → "Master Chief" or rank',
      '- SubLt / Lt → "Lieutenant" or rank',
      '- LtCdr → "Lieutenant Commander" or rank',
      '- Cdr → "Commander" or rank',
      '- Capt → "Captain" or rank',
      "",
    ].join("\n"),
  );
});

Deno.test("the ceremony examples are the formatter's own text (9 transitions, each branch)", () => {
  const t = PARITY_MANUAL_NEW.rankQuestionsCeremony;
  for (const ex of [
    '"Recruit, you\'ve completed 7 sessions and held the line 2 weeks. Promotion: Seaman 1st Class. Address change: Sailor. Carry on."',
    '"Sailor, you\'ve completed 18 sessions and held the line 4 weeks. Promotion: Leading Seaman. Address change: Sailor. Carry on."',
    '"Petty Officer, you\'ve completed 70 sessions and held the line 26 weeks. Promotion: Chief Petty Officer. Address change: Chief. Carry on."',
    '"Chief, you\'ve completed 150 sessions and held the line 52 weeks. Promotion: Master Chief Petty Officer. Address change: Master Chief. Carry on."',
    '"Master Chief, 104 weeks on the line, 300 sessions logged straight. You\'ve crossed onto the officer track. Promotion: Sub Lieutenant. Carry on."',
    '"Lieutenant, you\'ve completed 380 sessions and held the line 130 weeks. Promotion: Lieutenant. Carry on."',
    '"Lieutenant, 156 weeks on the line, 460 sessions logged honest. The contract is met. Promotion: Lieutenant Commander. Address change: Lieutenant Commander. Carry on."',
    '"Lieutenant Commander, you\'ve completed 610 sessions and held the line 208 weeks. Promotion: Commander. Address change: Commander. Carry on."',
    '"Commander, you\'ve completed 760 sessions and held the line 260 weeks. Promotion: Captain. Address change: Captain. Carry on."',
  ]) assertStringIncludes(t, ex);
  assertStringIncludes(t, "Rank codes in snapshot: SD2, SD1, LS, PO, CPO, MCPO, SubLt, Lt, LtCdr, Cdr, Capt.");
  assertStringIncludes(t, "PROMOTION CEREMONY FORMAT:");
});

Deno.test("the reading order and the beyond-the-next-rank rule are pinned", () => {
  const t = PARITY_MANUAL_NEW.rankQuestionsCeremony;
  assertStringIncludes(
    t,
    "(0) No snapshot to read (a report, a trimmed context), or either key absent: the next rank is unknown here. Say nothing about it and never call it the top rank",
  );
  assertStringIncludes(t, "(1) Both keys present and null, with snapshot.current_rank.code Capt: the user holds the top rank");
  // B-pass seat B F2: both null with a non-Capt code is unknown, never the top rank.
  assertStringIncludes(t, "Both null with any other current_rank.code (or none): read it as (0), the next rank is unknown here.");
  // B-pass seat B F1 / seat C F1: an empty other_gates_open does not promise a promotion; the app's walk re-checks
  // every held rung (streak, deployments, completion, gap) and other_gates_open shows only the next rung.
  assertStringIncludes(t, "The app's check also re-runs, from the bottom, every rung the user already holds on today's values (a held rung's streak, deployments, completion or gap), and other_gates_open does not show those; so say the app promotes at its next check only if they still hold, and name the lapsed one when the snapshot shows it.");
  assert(!t.includes("every gate holds and the app promotes at its next check"));
  assertStringIncludes(t, "ignore its at_current_cadence and at_plan_cadence");
  assertStringIncludes(
    t,
    "For a rank beyond the next: give each gate's requirement, the user's current value and the gap in the gate's own unit (weeks of service, deployments, workouts), and say plainly that the app gives a time only for the next rank. Never turn gates into a date, a number of days or a pace.",
  );
  assertStringIncludes(t, "- stamp_readable false: weeks_since_signup and every weeks gate are provisional");
  assertStringIncludes(PARITY_MANUAL_NEW.contractNotRank, "never say reaching 200 workouts promotes the user");
});

// Every served ON variant (the three older manual switches on and off).
const SWITCHES = ["DISABLE_FOOD_TYPE_MANUAL_RULES", "DISABLE_DIET_STRATEGY_MANUAL_RULES", "DISABLE_DIET_SUPPLEMENTS_MANUAL_RULES"];
function onVariants(): string[] {
  const out: string[] = [];
  for (let mask = 0; mask < 8; mask++) {
    SWITCHES.forEach((k, i) => (mask & (1 << i)) ? Deno.env.set(k, "true") : Deno.env.delete(k));
    Deno.env.delete("DISABLE_COACH_PARITY_TEXT_RULES");
    out.push(captainManual());
  }
  for (const k of SWITCHES) Deno.env.delete(k);
  return out;
}

Deno.test("no served ON variant or the tool description holds the old rank claims", () => {
  const banned = [
    "ETA scenarios",
    "10-RUNG",
    "EITHER track",
    "PO / CPO / MCPO",
    "eta_at_",
    "approx_date",
    "Provide ETA",
    "snapshot.cadence.",
  ];
  const texts = [...onVariants(), getPromotionStatusTool.description];
  for (const text of texts) for (const b of banned) assert(!text.includes(b), `banned: ${b}`);
});

Deno.test("no new rank text says SECTION 4 or a phase/week range the bans forbid", () => {
  for (const k of ["rankLadder", "rankQuestionsCeremony", "rankAddress", "promotionRouting", "phaseExample", "contractNotRank"] as const) {
    const t = PARITY_MANUAL_NEW[k];
    assert(!t.includes("SECTION 4"), k);
    assert(!/\b2\s*[-–]\s*12\b/.test(t) && !/\bII\s*[-–]\s*XII\b/.test(t) && !/48[- ]week/i.test(t), k);
  }
});

Deno.test("pair containment: no pair's text contains another pair's text", () => {
  for (const p of PARITY_MANUAL_PAIRS) {
    for (const q of PARITY_MANUAL_PAIRS) {
      if (p === q) continue;
      for (const s of [q.new, q.old]) {
        if (s.length === 0) continue;
        assert(!p.new.includes(s) && !p.old.includes(s), `${p.key} contains ${q.key}`);
      }
    }
  }
});
